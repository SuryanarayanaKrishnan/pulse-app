import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/pay_cycle.dart';
import 'package:pulse/core/engine/spend_pace.dart';
import 'package:pulse/core/engine/split_settle.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/card_ranking.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/splits_store.dart' show NewGroupMember;
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/recurring_service.dart';
import 'package:pulse/data/splits_util.dart';
import 'package:pulse/data/why_number.dart';
import 'package:pulse/features/splits/auto_settle.dart';
import 'package:pulse/features/splits/quick_split.dart';

import 'flow_harness.dart';

/// surya's sheet workflow: pay AED 120 for dinner on a card, mark it "split
/// with Ali", and only AED 60 is his spending. Every screen that says
/// "spent" must agree on 60 (Home, Budget tab, overview, why-this-number,
/// pace chart, cash flow, reports), while the card still counts the full 120
/// toward its cashback. When Ali pays the 60 back, it is not income, and when
/// I pay a friend back it is not spending a second time.
void main() {
  const aliPhone = '+971501234567';

  Future<Flow> withCard(DateTime now, int payday) => Flow.open(
    now: now,
    payday: payday,
    seed: (f) async {
      await f.repo.addCard(
        catalogId: 'enbd-skywards-infinite',
        last4: '1234',
        limit: 20000,
        statementDay: 12,
        dueDay: 5,
        owed: 0,
      );
    },
  );

  AutoSettleService settler(Flow f) => AutoSettleService(
    repo: f.repo,
    analytics: f.c.read(analyticsProvider),
    kv: MemoryKvStore(),
    messenger: () => null,
  );

  Future<Map<String, double>> spentEverywhere(Flow f, int payday) async {
    f.refresh();
    final tab = await f.c.read(budgetPlanProvider.future);
    final home = await f.c.read(currentFlexPlanProvider.future);
    final overview = await f.c.read(budgetProvider.future);
    final txs = await f.c.read(transactionsProvider.future);
    final cash = await f.c.read(cashflowProvider.future);
    final why = whySpent(
      txs,
      today: f.today,
      total: overview.spent,
      payday: payday,
    );
    final pace = spendPace(
      [
        for (final t in txs)
          if (countsAsSpend(t)) (date: t.date, amount: t.spendAmount),
      ],
      f.now,
      payday: payday,
    );
    final cycle = payCycleOn(toDubaiDate(f.now), payday);
    final reports = spendRowsFrom(txs)
        .where((r) => cycle.contains(r.date))
        .fold<int>(0, (a, r) => a + r.amountMinor);
    return {
      'overview': overview.spent,
      'Budget tab': tab.spentMinor / 100,
      'Home': home.spentMinor / 100,
      'why this number': why.lines.fold<double>(0, (a, l) => a + l.amount),
      'pace chart': pace.spentSoFar,
      'cash flow': cash.months.last.spend,
      'reports': reports / 100,
    };
  }

  for (final payday in [1, 25]) {
    group('payday $payday', () {
      test('split with Ali: 60 of 120 is mine on every screen; the card '
          'still counts 120; Ali paying back is not income', () async {
        final f = await withCard(dubai(2026, 12, 2, 9), payday);
        await f.c
            .read(ingestPipelineProvider)!
            .ingest(
              IngestInput(
                channel: TxnSource.sms,
                sender: 'ENBD',
                rawText:
                    'Purchase of AED 120.00 with Credit Card ending 1234 at '
                    'ZUMA, DUBAI.',
                receivedAt: dubai(2026, 12, 2, 8),
              ),
            );
        f.refresh();
        var txs = await f.c.read(transactionsProvider.future);
        final dinner = txs.single;
        expect(dinner.amount, 120.0);

        // One tap: "Split half with" > Ali (new person the first time).
        final ali = await f.repo.createSplitGroup(
          name: 'Ali',
          members: const [NewGroupMember(name: 'Ali', phone: aliPhone)],
        );
        final person = splitPeople([ali]).single;
        expect(person.name, 'Ali');
        await splitHalfWith(f.repo, dinner, person);

        final spent = await spentEverywhere(f, payday);
        for (final e in spent.entries) {
          expect(e.value, closeTo(60, 0.001), reason: e.key);
        }

        // The payment itself still shows what was charged, with the share.
        txs = await f.c.read(transactionsProvider.future);
        expect(txs.single.amount, 120.0);
        expect(txs.single.othersShare, 60.0);
        expect(
          shareLine(txs.single.amount, 60, 'Ali'),
          'Your share AED 60.00 · Ali owes you AED 60.00',
        );

        // Cashback works on what went through the card: the full 120.
        f.c.invalidate(myCardsProvider);
        final cards = await f.c.read(myCardsProvider.future);
        final standing = cardStandings(
          cards,
          txs,
          now: f.now,
          payday: payday,
        ).single;
        expect(standing.spend, closeTo(120, 0.001), reason: 'card cycle');

        var groups = await f.repo.splitGroups();
        expect(peopleBalances(groups).single.$2, 60.0, reason: 'Ali owes 60');

        // Ali sends 60 back by bank transfer; the capture is matched by
        // phone and settles the split by itself.
        final income0 = (await f.c.read(cashflowProvider.future))
            .months
            .last
            .income;
        final acct = (await f.db.select(f.db.accounts).get()).first.id;
        await f.db
            .into(f.db.transactions)
            .insert(
              TransactionsCompanion.insert(
                id: 'payback-1',
                accountId: acct,
                amountMinor: 6000,
                direction: 'credit',
                merchantRaw: const Value('ALI'),
                merchantNormalized: const Value('Ali'),
                postedAt: dubai(2026, 12, 2, 8, 30),
                source: 'sms',
                sources: const Value('["sms"]'),
                reviewed: const Value(true),
              ),
            );
        await settler(f).handle(
          const Counterparty(
            name: 'Ali',
            direction: Direction.credit,
            phone: aliPhone,
          ),
          6000,
          txId: 'payback-1',
        );
        groups = await f.repo.splitGroups();
        expect(peopleBalances(groups), isEmpty, reason: 'settled');
        f.refresh();
        txs = await f.c.read(transactionsProvider.future);
        expect(txs.firstWhere((t) => t.id == 'payback-1').excluded, isTrue);
        expect(
          (await f.c.read(cashflowProvider.future)).months.last.income,
          income0,
          reason: 'being paid back is not income',
        );
        final after = await spentEverywhere(f, payday);
        for (final e in after.entries) {
          expect(e.value, closeTo(60, 0.001), reason: '${e.key} after payback');
        }
      });

      test('a friend paid; my share counts once, and paying them back is '
          'not spending again', () async {
        final f = await Flow.open(now: dubai(2026, 12, 2, 9), payday: payday);
        final g = await f.repo.createSplitGroup(
          name: 'Sara',
          members: const [NewGroupMember(name: 'Sara', phone: '+971509999999')],
        );
        final sara = g.members.firstWhere((m) => m.id != 'me').id;
        await f.repo.addSplitExpense(
          g.id,
          SplitExpense(
            id: 'e-sara',
            title: 'Groceries',
            paidBy: sara,
            amount: 100,
            participants: ['me', sara],
            date: dubai(2026, 12, 2, 8),
          ),
        );
        var spent = await spentEverywhere(f, payday);
        for (final e in spent.entries) {
          expect(e.value, closeTo(50, 0.001), reason: e.key);
        }

        // I send Sara 50 from my bank; it is captured as a debit.
        final transfer = await f.spend(
          'Transfer to Sara',
          50,
          'other',
          at: dubai(2026, 12, 2, 8, 30),
        );
        await settler(f).handle(
          const Counterparty(
            name: 'Sara',
            direction: Direction.debit,
            phone: '+971509999999',
          ),
          5000,
          txId: transfer.id,
        );
        expect(peopleBalances(await f.repo.splitGroups()), isEmpty);
        spent = await spentEverywhere(f, payday);
        for (final e in spent.entries) {
          expect(e.value, closeTo(50, 0.001), reason: '${e.key}: not 100');
        }
      });

      test('one tap "Paid back" settles a person across groups', () async {
        final f = await Flow.open(now: dubai(2026, 12, 2, 9), payday: payday);
        final dinner = await f.spend(
          'Dinner',
          120,
          'dining',
          at: dubai(2026, 12, 2, 8),
        );
        final taxi = await f.spend(
          'Taxi',
          40,
          'transport',
          at: dubai(2026, 12, 2, 8),
        );
        final pair = await f.repo.createSplitGroup(
          name: 'Ali',
          members: const [NewGroupMember(name: 'Ali')],
        );
        final trip = await f.repo.createSplitGroup(
          name: 'Trip',
          members: const [
            NewGroupMember(name: 'Ali'),
            NewGroupMember(name: 'Sara'),
          ],
        );
        await splitHalfWith(f.repo, dinner, splitPeople([pair]).single);
        final aliInTrip = trip.members.firstWhere((m) => m.name == 'Ali');
        await splitHalfWith(
          f.repo,
          taxi,
          SplitPerson(groupId: trip.id, memberId: aliInTrip.id, name: 'Ali'),
        );
        var groups = await f.repo.splitGroups();
        expect(peopleBalances(groups).single.$2, 80.0);
        // The one-tap button records exactly these and confirms them.
        for (final (gid, s) in settleUpWith(groups, 'Ali')) {
          final rec = await f.repo.markSettlementPaid(
            gid,
            from: s.from,
            to: s.to,
            amount: s.amount,
          );
          await f.repo.confirmSettlement(gid, rec.id);
        }
        groups = await f.repo.splitGroups();
        expect(peopleBalances(groups), isEmpty);
        final spent = await spentEverywhere(f, payday);
        expect(spent['Budget tab'], closeTo(80, 0.001));
        expect(spent['overview'], closeTo(80, 0.001));
      });
    });
  }
}
