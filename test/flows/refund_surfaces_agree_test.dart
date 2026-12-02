import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/spend_pace.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/why_number.dart';

import 'flow_harness.dart';

/// A refund gives money back to the category it was spent in. Every place
/// that says "spent" must net it the same way, or Home and the Budget tab
/// show two numbers for one month.
void main() {
  for (final payday in [1, 25]) {
    test('a refund is netted the same everywhere (payday $payday)', () async {
      final f = await Flow.open(now: dubai(2026, 12, 2, 9), payday: payday);
      final at = dubai(2026, 12, 2, 8);
      final shoes = await f.spend('Shoe shop', 300, 'shopping', at: at);
      await f.spend('Carrefour', 100, 'groceries', at: at);
      final acct = (await (f.db.select(
        f.db.transactions,
      )..where((t) => t.id.equals(shoes.id))).getSingle()).accountId;
      await f.db
          .into(f.db.transactions)
          .insert(
            TransactionsCompanion.insert(
              id: 'refund-1',
              accountId: acct,
              amountMinor: 12000,
              direction: 'credit',
              categoryId: const Value('shopping'),
              merchantRaw: const Value('Shoe shop'),
              merchantNormalized: const Value('Shoe shop'),
              tags: const Value('["refund"]'),
              postedAt: at.add(const Duration(minutes: 30)),
              source: 'sms',
              sources: const Value('["sms"]'),
              reviewed: const Value(true),
            ),
          );
      f.refresh();

      final tab = await f.c.read(budgetPlanProvider.future);
      final home = await f.c.read(currentFlexPlanProvider.future);
      final overview = await f.c.read(budgetProvider.future);
      final txs = await f.c.read(transactionsProvider.future);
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

      // 300 - 120 refunded + 100.
      expect(overview.spent, closeTo(280, 0.001), reason: 'overview');
      expect(tab.spentMinor, 28000, reason: 'Budget tab');
      expect(home.spentMinor, 28000, reason: 'Home');
      expect(
        why.lines.fold<double>(0, (a, l) => a + l.amount),
        overview.spent,
        reason: '"Why this number"',
      );
      expect(pace.spentSoFar, overview.spent, reason: 'Pace chart');
    });
  }
}
