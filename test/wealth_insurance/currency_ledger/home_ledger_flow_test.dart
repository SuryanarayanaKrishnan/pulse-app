import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/round_ups.dart';
import 'package:pulse/data/salary_sorter.dart';
import 'package:pulse/data/setup_prefill.dart';
import 'package:pulse/data/spreadsheet_export.dart';
import 'package:pulse/data/why_number.dart';

import '../../flows/flow_harness.dart';

/// #579: the ledger and budgets follow the home currency. An AED card
/// payment and a rupee payment both count in the budget in rupees at the
/// rate; switching back to AED gives the old figures exactly.
void main() {
  late Flow f;
  late MemoryKvStore kv;
  late String cardId;

  final now = dubai(2026, 12, 10, 9);
  final paid = dubai(2026, 12, 9, 12);

  Future<void> setHome(HomeCurrency h) async {
    await f.c.read(homeCurrencyProvider.notifier).set(h);
    f.refresh();
  }

  Future<int> aedToInrMinor(int aedMinor) async {
    final book = await (f.repo as LocalPulseRepository).fxBook();
    return (aedMinor * book.fxTo('AED', 'INR')!).round();
  }

  setUp(() async {
    kv = MemoryKvStore();
    f = await Flow.open(
      now: now,
      overrides: [kvStoreProvider.overrideWithValue(kv)],
    );
    final card = await f.repo.addCard(
      catalogId: 'adcb-365-cashback',
      last4: '4321',
    );
    cardId = card.id;
    await f.repo.setBudget(await f.category('groceries'), 1000);
    // An AED card payment, as a card alert files it.
    await f.repo.addManualTransaction(
      merchant: 'Carrefour',
      amount: 200,
      category: await f.category('groceries'),
      date: paid,
      accountId: cardId,
    );
    // A rupee payment (₹1,000) and one in a currency with no rate.
    for (final (id, ccy, minor, shop) in [
      ('inr-1', 'INR', 100000, 'BigBasket'),
      ('xyz-1', 'XYZ', 5000, 'Odd shop'),
    ]) {
      await f.db
          .into(f.db.transactions)
          .insert(
            TransactionsCompanion.insert(
              id: id,
              accountId: cardId,
              amountMinor: minor,
              currency: Value(ccy),
              direction: 'debit',
              categoryId: const Value('groceries'),
              merchantRaw: Value(shop),
              merchantNormalized: Value(shop),
              postedAt: paid,
              source: 'manual',
            ),
          );
    }
    f.refresh();
  });

  test(
    'AED home: unchanged figures (INR converted to AED, XYZ left out)',
    () async {
      final o = await f.c.read(budgetProvider.future);
      // AED 200 + ₹1,000 at 0.0425 = AED 42.50.
      expect(o.spent, closeTo(242.50, 0.001));
      final txs = await f.c.read(transactionsProvider.future);
      final inr = txs.firstWhere((t) => t.id == 'inr-1');
      expect(inr.homeCurrency, 'AED');
      expect(inr.spendAmount, closeTo(42.50, 0.001));
      expect(txs.firstWhere((t) => t.id == 'xyz-1').spendAmount, 0);
    },
  );

  test(
    'INR home: every budget surface counts both payments in rupees',
    () async {
      await setHome(HomeCurrency.inr);
      final aedInInr = await aedToInrMinor(20000);
      final spentMinor = aedInInr + 100000;

      final o = await f.c.read(budgetProvider.future);
      expect((o.spent * 100).round(), spentMinor);
      // The AED 1,000 limit the person typed is read as ₹1,000 now: limits are
      // numbers in the home currency.
      expect(o.planned, 1000);
      final groceries = o.lines.firstWhere((l) => l.category.id == 'groceries');
      expect((groceries.spent * 100).round(), spentMinor);
      expect(o.byCard[cardId]! * 100, closeTo(spentMinor, 0.5));

      final tab = await f.c.read(budgetPlanProvider.future);
      expect(tab.spentMinor, spentMinor);
      final home = await f.c.read(currentFlexPlanProvider.future);
      expect(home.spentMinor, spentMinor);

      final cash = await f.c.read(cashflowProvider.future);
      expect((cash.months.last.spend * 100).round(), spentMinor);

      final trends = await f.repo.categoryTrends();
      final g = trends.series.firstWhere((s) => s.category.id == 'groceries');
      expect((g.values.last * 100).round(), spentMinor);

      // The domain payments: AED stays AED, with its rupee figure beside it.
      final txs = await f.c.read(transactionsProvider.future);
      final aed = txs.firstWhere((t) => t.merchant == 'Carrefour');
      expect(aed.currency, 'AED');
      expect(aed.amount, 200);
      expect(aed.homeCurrency, 'INR');
      expect((aed.homeAmount! * 100).round(), aedInInr);
      final inr = txs.firstWhere((t) => t.id == 'inr-1');
      expect(
        inr.homeAmount,
        1000,
        reason: 'the rupees as paid, not re-crossed',
      );
      expect(txs.firstWhere((t) => t.id == 'xyz-1').inHome, isFalse);

      // "Why this number" adds up to the figure on screen.
      final why = whySpent(txs, today: f.today, total: o.spent);
      expect(why.unit, 'INR');
      expect(why.lines, hasLength(2));
      expect(why.hasGap, isFalse);

      // Export headings name the home currency, amounts are in it.
      final table = transactionsTable(txs, currency: 'INR');
      expect(table.rows.first, contains('Amount (INR)'));
      final inrRow = table.rows.firstWhere((r) => r.contains('BigBasket'));
      expect(inrRow, contains(1000.0));
      final budgetSheet = budgetTable(tab, const [], currency: 'INR');
      expect(budgetSheet.rows.first, contains('Monthly budget (INR)'));

      // Round-ups read the rupee figures too.
      final lines = roundUpLines(txs, {cardId});
      expect(
        lines.map((l) => l.amountMinor).toSet(),
        containsAll({aedInInr, 100000}),
      );
    },
  );

  test(
    'switching INR then back to AED gives the old figures exactly',
    () async {
      final before = await f.snapshot();
      final beforeTrends = await f.repo.categoryTrends();
      await setHome(HomeCurrency.inr);
      final inr = await f.snapshot();
      expect(inr['overviewSpent'], isNot(before['overviewSpent']));
      await setHome(HomeCurrency.aed);
      final after = await f.snapshot();
      expect(after, equals(before));
      final afterTrends = await f.repo.categoryTrends();
      expect(
        [for (final s in afterTrends.series) s.values],
        [for (final s in beforeTrends.series) s.values],
      );
      expect(kv.data[HomeCurrencyController.storageKey], 'AED');
    },
  );

  test('a split payment counts your share in rupees', () async {
    await setHome(HomeCurrency.inr);
    final txs = await f.c.read(transactionsProvider.future);
    final aed = txs.firstWhere((t) => t.merchant == 'Carrefour');
    // Built the way the repository builds it, with AED 50 owed by others.
    final split = Transaction(
      id: aed.id,
      merchant: aed.merchant,
      amount: aed.amount,
      category: aed.category,
      date: aed.date,
      source: aed.source,
      cardId: aed.cardId,
      accountLabel: aed.accountLabel,
      othersShare: 50,
      homeCurrency: 'INR',
      homeValue: aed.homeAmount,
    );
    expect(split.spendAmount, closeTo(aed.homeAmount! * 0.75, 1e-9));
  });

  test('salary: detected and sorted in rupees for an INR home', () async {
    await f.db
        .into(f.db.transactions)
        .insert(
          TransactionsCompanion.insert(
            id: 'pay-1',
            accountId: cardId,
            amountMinor: 15000000,
            currency: const Value('INR'),
            direction: 'credit',
            categoryId: const Value('salary'),
            merchantRaw: const Value('Acme Pvt Ltd'),
            merchantNormalized: const Value('Acme Pvt Ltd'),
            postedAt: dubai(2026, 12, 1, 10),
            source: 'manual',
          ),
        );
    await setHome(HomeCurrency.inr);
    final txs = await f.c.read(transactionsProvider.future);
    final s = detectedSalaryOf(txs, f.today);
    expect(s, isNotNull);
    expect(s!.amountMinor, 15000000);
    final cycle = await f.c.read(payCycleProvider.future);
    final landing = latestLanding(txs, cycle, f.today);
    expect(landing?.amountMinor, 15000000);
  });
}
