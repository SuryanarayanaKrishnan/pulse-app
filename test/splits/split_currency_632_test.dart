import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/painting.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/data/api/api_exception.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/split_settle.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/core/splitshare/split_share.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/local/split_share_store.dart';
import 'package:pulse/data/local/splits_store.dart' show NewGroupMember;
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/splits_util.dart';
import 'package:pulse/features/splits/auto_settle.dart';
import 'package:pulse/features/splits/quick_split.dart';
import 'package:pulse/features/splits/split_currency.dart';

import '../flows/flow_harness.dart';

/// #632: each split group is kept in its own currency (AED or INR). Its
/// balances, settle-up and totals are in it; a payment in another currency
/// added to it converts at its rate and keeps what was paid. Synthetic data.
void main() {
  final now = dubai(2026, 12, 10, 9);
  final paid = dubai(2026, 12, 9, 12);

  Future<(Flow, MemoryKvStore)> open() async {
    final kv = MemoryKvStore();
    final f = await Flow.open(
      now: now,
      payday: 1,
      overrides: [kvStoreProvider.overrideWithValue(kv)],
    );
    return (f, kv);
  }

  Future<double> aedToInr(Flow f) async =>
      (await (f.repo as LocalPulseRepository).fxBook()).fxTo('AED', 'INR')!;

  group('pure helpers', () {
    test('inGroupCurrency converts the amount and exact shares, to the '
        'paisa, and keeps what was paid', () {
      final e = SplitExpense(
        id: 'e',
        title: 'Dinner',
        paidBy: 'me',
        amount: 100,
        participants: const ['me', 'a', 'b'],
        date: paid,
        shares: const {'me': 33.33, 'a': 33.33, 'b': 33.34},
      );
      final out = inGroupCurrency(e, from: 'AED', to: 'INR', rate: 23.5294);
      expect(out.amount, 2352.94);
      expect(out.originalAmount, 100);
      expect(out.originalCurrency, 'AED');
      expect(out.converted, isTrue);
      final sum = out.shares!.values.fold<double>(0, (a, v) => a + v);
      expect((sum * 100).round(), 235294, reason: 'shares add up exactly');
      expect(expenseRate(out), closeTo(23.5294, 0.0001));

      final same = inGroupCurrency(e, from: 'INR', to: 'INR', rate: 1);
      expect(same.amount, 100);
      expect(same.converted, isFalse);
      expect(same.originalAmount, isNull);
    });

    test('scaleMinorShares always adds up to the total', () {
      for (final total in [1, 99, 100, 101, 235294, 999999]) {
        final s = scaleMinorShares({'a': 1, 'b': 1, 'c': 1}, total);
        expect(s.values.fold<int>(0, (a, v) => a + v), total);
      }
      expect(scaleMinorShares({'a': 0, 'b': 0}, 500), {'a': 0, 'b': 0});
    });

    test('paymentRate uses what the payment itself was charged and billed, '
        'else the cached rate', () {
      final tx = Transaction(
        id: 't',
        merchant: 'Hotel',
        amount: 425,
        category: SpendCategory.travel,
        date: paid,
        source: TxSource.manual,
        cardId: 'c',
        accountLabel: 'Card',
        foreign: const ForeignAmount('INR', 10000, approximate: false),
      );
      expect(
        paymentRate(tx, 'INR', 'AED', (_, _) => 99),
        closeTo(0.0425, 1e-9),
      );
      expect(
        paymentRate(tx, 'AED', 'INR', (_, _) => 99),
        closeTo(23.5294, 1e-4),
      );
      expect(paymentRate(null, 'AED', 'INR', (_, _) => 20), 20);
      expect(paymentRate(null, 'AED', 'AED', (_, _) => null), 1);
      expect(paymentRate(null, 'AED', 'INR', (_, _) => null), isNull);
    });

    test('totals across groups convert each to the home currency; one with '
        'no rate is left out, never added as if it were another currency', () {
      SplitGroup g(String id, String ccy, double amount) => SplitGroup(
        id: id,
        name: id,
        emoji: '👥',
        currency: ccy,
        members: const [
          Member('me', 'You', Color(0xFF5BC2A8)),
          Member('a', 'Asha', Color(0xFF5BC2A8)),
        ],
        expenses: [
          SplitExpense(
            id: 'x$id',
            title: 't',
            paidBy: 'me',
            amount: amount,
            participants: const ['me', 'a'],
            date: paid,
          ),
        ],
      );
      final groups = [g('aed', 'AED', 100), g('inr', 'INR', 2000)];
      double? toAed(double v, String c) => switch (c) {
        'AED' => v,
        'INR' => v * 0.0425,
        _ => null,
      };
      final (owed, owe) = myTotals(groups, toHome: toAed);
      expect(owed, closeTo(50 + 1000 * 0.0425, 1e-9));
      expect(owe, 0);
      final (o2, _) = myTotals([...groups, g('usd', 'USD', 10)], toHome: toAed);
      expect(o2, closeTo(owed, 1e-9), reason: 'no USD rate: left out');

      // Asha is in both: what she owes reads in each currency.
      final p = peopleSummary(groups, toHome: toAed).single;
      expect(p.mixed, isTrue);
      expect(p.byCurrency, {'AED': 50.0, 'INR': 1000.0});
      expect(owesText(p), 'Owes you ₹1,000.00 and AED 50.00');
      final one = peopleSummary([groups.last]).single;
      expect(one.mixed, isFalse);
      expect(owesText(one), 'Owes you ₹1,000.00');
    });
  });

  group('on the ledger', () {
    test('a new group starts in the home currency; existing groups and the '
        'one picked keep theirs', () async {
      final (f, _) = await open();
      final aed = await f.repo.createSplitGroup(name: 'Flat');
      expect(aed.currency, 'AED');
      await f.c.read(homeCurrencyProvider.notifier).set(HomeCurrency.inr);
      final inr = await f.repo.createSplitGroup(name: 'Goa trip');
      expect(inr.currency, 'INR');
      final picked = await f.repo.createSplitGroup(
        name: 'Office',
        currency: 'AED',
      );
      expect(picked.currency, 'AED');
      final all = {
        for (final g in await f.repo.splitGroups()) g.name: g.currency,
      };
      expect(all, {'Flat': 'AED', 'Goa trip': 'INR', 'Office': 'AED'});
    });

    test('splitting an AED payment into a rupee group: the group counts '
        'rupees at the rate and keeps the AED paid; my budget counts only my '
        'share, in AED', () async {
      final (f, _) = await open();
      final rate = await aedToInr(f);
      final dinner = await f.spend('Dinner', 120, 'dining', at: paid);
      final g = await f.repo.createSplitGroup(
        name: 'Goa trip',
        currency: 'INR',
        members: const [NewGroupMember(name: 'Asha')],
      );
      final asha = SplitPerson(
        groupId: g.id,
        memberId: g.members.last.id,
        name: 'Asha',
      );
      final book = await (f.repo as LocalPulseRepository).fxBook();
      await splitHalfWith(f.repo, dinner, asha, bookRate: book.fxTo);

      final group = (await f.repo.splitGroups()).single;
      final e = group.expenses.single;
      final inrMinor = (12000 * rate).round();
      expect((e.amount * 100).round(), inrMinor);
      expect(e.originalAmount, 120);
      expect(e.originalCurrency, 'AED');
      expect(e.transactionId, dinner.id);
      // Asha owes half, in rupees.
      expect(
        groupBalances(group)[asha.memberId],
        closeTo(-inrMinor / 200, 0.006),
      );
      f.refresh();
      expect((await f.c.read(budgetProvider.future)).spent, 60.0);
      expect((await f.c.read(budgetPlanProvider.future)).spentMinor, 6000);
      // The payment still shows the AED 120 charged; others owe AED 60.
      final tx = (await f.c.read(transactionsProvider.future)).single;
      expect(tx.amount, 120.0);
      expect(tx.othersShare, closeTo(60, 0.006));
    });

    test('a payment typed in rupees (#633) in an AED home: into a rupee '
        'group it goes in as paid, no conversion; into an AED group it '
        'converts at the payment\'s own rate and keeps the rupees', () async {
      final (f, _) = await open();
      final typed = await f.repo.addManualTransaction(
        merchant: 'Chai stall',
        amount: 1000,
        category: await f.category('dining'),
        date: paid,
        currency: 'INR',
      );
      f.refresh();
      final tx = (await f.c.read(transactionsProvider.future)).single;
      expect(tx.id, typed.id);
      expect(tx.chargedCurrency, 'INR');
      expect(tx.chargedAmount, 1000.0);
      final aedOfIt = tx.amount;
      expect(tx.currency, 'AED');

      final rupee = await f.repo.createSplitGroup(
        name: 'Goa trip',
        currency: 'INR',
        members: const [NewGroupMember(name: 'Asha')],
      );
      final dirham = await f.repo.createSplitGroup(
        name: 'Flat',
        currency: 'AED',
        members: const [NewGroupMember(name: 'Omar')],
      );
      final book = await (f.repo as LocalPulseRepository).fxBook();
      await splitHalfWith(
        f.repo,
        tx,
        SplitPerson(
          groupId: rupee.id,
          memberId: rupee.members.last.id,
          name: 'Asha',
        ),
        bookRate: book.fxTo,
      );
      final inRupees = (await f.repo.splitGroups())
          .firstWhere((g) => g.id == rupee.id)
          .expenses
          .single;
      expect(inRupees.amount, 1000.0);
      expect(inRupees.converted, isFalse);
      expect(inRupees.transactionId, tx.id);

      await splitHalfWith(
        f.repo,
        tx,
        SplitPerson(
          groupId: dirham.id,
          memberId: dirham.members.last.id,
          name: 'Omar',
        ),
        bookRate: book.fxTo,
      );
      final inDirhams = (await f.repo.splitGroups())
          .firstWhere((g) => g.id == dirham.id)
          .expenses
          .single;
      // At the payment's own rate: exactly the AED the row counts.
      expect(inDirhams.amount, closeTo(aedOfIt, 0.006));
      expect(inDirhams.originalAmount, 1000.0);
      expect(inDirhams.originalCurrency, 'INR');
    });

    test(
      'a rupee split someone else paid: my share is a rupee payment',
      () async {
        final (f, _) = await open();
        final g = await f.repo.createSplitGroup(
          name: 'Goa trip',
          currency: 'INR',
          members: const [NewGroupMember(name: 'Asha')],
        );
        final asha = g.members.last.id;
        await f.repo.addSplitExpense(
          g.id,
          SplitExpense(
            id: 'e1',
            title: 'Houseboat',
            paidBy: asha,
            amount: 6000,
            participants: ['me', asha],
            date: paid,
          ),
        );
        await f.repo.splitGroups();
        f.refresh();
        final mine = (await f.c.read(transactionsProvider.future)).single;
        expect(mine.merchant, 'Houseboat');
        expect(mine.chargedCurrency, 'INR');
        expect(mine.chargedAmount, 3000.0);
        final rate = await aedToInr(f);
        expect(
          (await f.c.read(budgetProvider.future)).spent,
          closeTo(3000 / rate, 0.01),
          reason: 'the budget (AED home) counts it converted, once',
        );
      },
    );

    test('changing a group with amounts: convert at today\'s rate keeps '
        'what each was paid in, undo puts every number back; a label fix '
        'moves no number', () async {
      final (f, _) = await open();
      final rate = await aedToInr(f);
      final g = await f.repo.createSplitGroup(
        name: 'Flat',
        members: const [NewGroupMember(name: 'Omar')],
      );
      final omar = g.members.last.id;
      await f.repo.addSplitExpense(
        g.id,
        SplitExpense(
          id: 'e1',
          title: 'Rent',
          paidBy: 'me',
          amount: 300,
          participants: ['me', omar],
          date: paid,
          shares: {'me': 100, omar: 200},
        ),
      );
      final rec = await f.repo.markSettlementPaid(
        g.id,
        from: omar,
        to: 'me',
        amount: 50,
      );
      await f.repo.confirmSettlement(g.id, rec.id);
      final repo = f.repo as LocalPulseRepository;

      final undo = await repo.setSplitGroupCurrency(g.id, 'INR', convert: true);
      var after = (await f.repo.splitGroups()).single;
      expect(after.currency, 'INR');
      final e = after.expenses.single;
      expect((e.amount * 100).round(), (30000 * rate).round());
      expect(e.originalAmount, 300);
      expect(e.originalCurrency, 'AED');
      final shares = e.shares!.values.fold<double>(0, (a, v) => a + v);
      expect((shares * 100).round(), (30000 * rate).round());
      expect(
        (after.settlements.single.amount * 100).round(),
        (5000 * rate).round(),
      );
      expect(
        groupBalances(after)[omar],
        closeTo(-150 * rate, 0.02),
        reason: 'Omar still owes the same, now in rupees',
      );

      // Back to dirhams: the expense returns to exactly what was paid.
      await repo.setSplitGroupCurrency(g.id, 'AED', convert: true);
      after = (await f.repo.splitGroups()).single;
      expect(after.expenses.single.amount, 300);
      expect(after.expenses.single.converted, isFalse);
      expect(after.expenses.single.shares, {'me': 100.0, omar: 200.0});

      // Undo of the first change puts every stored number back.
      await repo.restoreSplitGroupAmounts(undo);
      after = (await f.repo.splitGroups()).single;
      expect(after.currency, 'AED');
      expect(after.expenses.single.amount, 300);
      expect(after.expenses.single.originalAmount, isNull);
      expect(after.settlements.single.amount, 50);

      // A label fix: same numbers, new currency.
      await repo.setSplitGroupCurrency(g.id, 'INR');
      after = (await f.repo.splitGroups()).single;
      expect(after.currency, 'INR');
      expect(after.expenses.single.amount, 300);
      expect(after.expenses.single.converted, isFalse);
      expect(after.settlements.single.amount, 50);
    });

    test('with no rate the conversion is refused and nothing moves', () async {
      final (f, _) = await open();
      final g = await f.repo.createSplitGroup(name: 'Odd');
      await f.db
          .into(f.db.transactions)
          .insert(
            TransactionsCompanion.insert(
              id: 'xyz',
              accountId: (await f.db.select(f.db.accounts).get()).isEmpty
                  ? await _cashAccount(f)
                  : (await f.db.select(f.db.accounts).get()).first.id,
              amountMinor: 5000,
              currency: const Value('XYZ'),
              direction: 'debit',
              merchantRaw: const Value('Odd shop'),
              postedAt: paid,
              source: 'manual',
            ),
          );
      await expectLater(
        f.repo.addSplitExpense(
          g.id,
          SplitExpense(
            id: 'e',
            title: 'Odd shop',
            paidBy: 'me',
            amount: 50,
            participants: const ['me'],
            date: paid,
            transactionId: 'xyz',
          ),
        ),
        throwsA(isA<ApiException>()),
      );
      expect((await f.repo.splitGroups()).single.expenses, isEmpty);
    });

    test('a bank transfer settles only a group kept in its currency', () async {
      final (f, _) = await open();
      final g = await f.repo.createSplitGroup(
        name: 'Goa trip',
        currency: 'INR',
        members: const [NewGroupMember(name: 'Asha', phone: '+971500000009')],
      );
      final asha = g.members.last.id;
      await f.repo.addSplitExpense(
        g.id,
        SplitExpense(
          id: 'e1',
          title: 'Houseboat',
          paidBy: 'me',
          amount: 2000,
          participants: ['me', asha],
          date: paid,
        ),
      );
      final svc = AutoSettleService(
        repo: f.repo,
        analytics: NoopAnalytics(),
        kv: MemoryKvStore(),
        messenger: () => null,
      );
      const from = Counterparty(
        name: 'Asha',
        direction: Direction.credit,
        phone: '+971500000009',
      );
      // AED 1,000 is not ₹1,000.
      await svc.handle(from, 100000, currency: 'AED');
      var group = (await f.repo.splitGroups()).single;
      expect(group.settlements, isEmpty);
      await svc.handle(from, 100000, currency: 'INR');
      group = (await f.repo.splitGroups()).single;
      expect(group.settlements.single.amount, 1000);
      expect(groupBalances(group)[asha]!.abs(), lessThan(0.01));
    });

    test('a shared group carries its currency and every converted amount to '
        'the other phone, and an older phone\'s row keeps its own', () async {
      final (f, _) = await open();
      final g = await f.repo.createSplitGroup(
        name: 'Goa trip',
        currency: 'INR',
        members: const [NewGroupMember(name: 'Asha')],
      );
      await f.repo.addSplitExpense(
        g.id,
        inGroupCurrency(
          SplitExpense(
            id: 'e1',
            title: 'Ferry',
            paidBy: 'me',
            amount: 40,
            participants: ['me', g.members.last.id],
            date: paid,
          ),
          from: 'AED',
          to: 'INR',
          rate: 23.5,
        ),
      );
      SplitShareConfig cfg(String me) => SplitShareConfig(
        groupId: g.id,
        channel: '0123456789abcdef0123456789abcdef',
        key: Uint8List(32),
        me: me,
        myName: me,
      );
      final mine = DriftSplitShareSource(f.db, cfg('phone-a'));
      final rows = await mine.localRows();

      final other = await Flow.open(now: now);
      final theirs = DriftSplitShareSource(other.db, cfg('phone-b'));
      for (final t in rows.entries) {
        for (final r in t.value.entries) {
          await theirs.apply(t.key, r.key, r.value);
        }
      }
      final there = (await other.repo.splitGroups()).single;
      expect(there.currency, 'INR');
      final e = there.expenses.single;
      expect(e.amount, 940);
      expect(e.originalAmount, 40);
      expect(e.originalCurrency, 'AED');

      // An older phone sends the group with no currency: it stays INR.
      final groupRow = rows.entries
          .firstWhere((t) => t.value.containsKey(g.id))
          .value[g.id]!;
      final old = {...groupRow}..remove('currency');
      final table = rows.entries
          .firstWhere((t) => t.value.containsKey(g.id))
          .key;
      await theirs.apply(table, g.id, old);
      expect((await other.repo.splitGroups()).single.currency, 'INR');
    });
  });
}

Future<String> _cashAccount(Flow f) async {
  final a = await f.repo.addBankAccount(
    bank: '',
    name: 'Cash',
    kind: BankAccountKind.cash,
  );
  return a.id;
}
