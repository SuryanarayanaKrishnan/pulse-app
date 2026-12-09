import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/spend_pace.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/splits_store.dart' show NewGroupMember;
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/why_number.dart';

import 'flow_harness.dart';

/// One ledger, every place that says "spent this month". They are computed by
/// different code (Budget tab, overview, Home, why-sheet, pace chart), so a
/// payment type that one of them handles differently shows up as two numbers
/// for the same thing. Payday 25, on 2 Dec: the cycle began on 25 Nov.
void main() {
  for (final payday in [1, 25]) {
    test('every spent figure agrees (payday $payday)', () async {
      final f = await Flow.open(now: dubai(2026, 12, 2, 9), payday: payday);
      // Inside the cycle for both paydays: 2 Dec is in December's (payday 1)
      // and November's (payday 25) budget month.
      final at = dubai(2026, 12, 2, 8);
      final first = await f.spend('Carrefour', 100, 'groceries', at: at);
      final dinner = await f.spend('Dinner', 120, 'dining', at: at);
      final gym = await f.spend('Gym (excluded)', 30, 'health', at: at);
      await (f.db.update(f.db.transactions)..where((t) => t.id.equals(gym.id)))
          .write(const TransactionsCompanion(excludeFromBudget: Value(true)));
      // 50 USD on the card: counted at the day's rate, not as AED 50.
      await f.db
          .into(f.db.transactions)
          .insert(
            TransactionsCompanion.insert(
              id: 'usd-1',
              accountId: first.cardId,
              amountMinor: 5000,
              currency: const Value('USD'),
              direction: 'debit',
              categoryId: const Value('groceries'),
              merchantRaw: const Value('Amazon US'),
              merchantNormalized: const Value('Amazon US'),
              postedAt: at,
              source: 'manual',
              sources: const Value('["manual"]'),
              reviewed: const Value(true),
            ),
          );
      // Split the dinner two ways: only my 60 is my spending.
      final g = await f.repo.createSplitGroup(
        name: 'Dinner club',
        members: const [NewGroupMember(name: 'Ali')],
      );
      await f.repo.addSplitExpense(
        g.id,
        SplitExpense(
          id: 'e1',
          title: 'Dinner',
          paidBy: 'me',
          amount: 120,
          participants: ['me', g.members.last.id],
          date: at,
          transactionId: dinner.id,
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

      // 100 + my 60 of the split + USD 50 at the 3.6725 peg (AED 183.63).
      expect(overview.spent, closeTo(343.63, 0.001), reason: 'overview');
      expect(tab.spentMinor, 34363, reason: 'Budget tab');
      expect(home.spentMinor, 34363, reason: 'Home');
      expect(
        why.lines.fold<double>(0, (a, l) => a + l.amount),
        overview.spent,
        reason: '"Why this number" lists what the figure counted',
      );
      expect(pace.spentSoFar, overview.spent, reason: 'Pace chart');
    });
  }
}
