import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/budget_suggest.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/pay_cycle.dart';
import 'package:pulse/data/providers.dart';

import 'flow_harness.dart';

/// Journey: "Build my budget" then look at every place the budget shows.
/// Pay cycles are named by the month they start in, so a limit set today must
/// be found by the Budget tab, the overview, Home's safe-to-spend and the
/// month-end report on every day of the cycle, whatever the payday.
const _plan = SuggestedBudget(
  lines: [
    SuggestedLine('rent', 400000, SuggestBasis.known, fixed: true),
    SuggestedLine('groceries', 150000, SuggestBasis.known, fixed: false),
    SuggestedLine('dining', 50000, SuggestBasis.known, fixed: false),
  ],
  savingsMinor: 100000,
  incomeMinor: 800000,
);

void main() {
  // (payday, today) across month, year and February edges.
  final cases = <(int, CalDate)>[
    for (final p in [1, 15, 25, 28, 29, 30, 31])
      for (final d in const [
        CalDate(2026, 12, 2),
        CalDate(2026, 12, 25),
        CalDate(2026, 12, 31),
        CalDate(2027, 1, 1),
        CalDate(2027, 1, 24),
        CalDate(2027, 2, 28),
        CalDate(2027, 3, 1),
        CalDate(2028, 2, 29),
      ])
        (p, d),
  ];

  for (final (payday, day) in cases) {
    test('Build my budget, payday $payday, on ${day.toIso()}', () async {
      final f = await Flow.open(
        now: dubai(day.year, day.month, day.day, 9),
        payday: payday,
      );
      final cycle = payCycleOn(day, payday);

      await f.c.read(budgetImportServiceProvider).applySuggestion(_plan);
      // Spend inside this cycle (today), and before it (must not count).
      await f.spend(
        'Carrefour',
        300,
        'groceries',
        at: dubai(day.year, day.month, day.day, 10),
      );
      final before = cycle.start.addDays(-1);
      await f.spend(
        'Old shop',
        77,
        'groceries',
        at: dubai(before.year, before.month, before.day, 10),
      );

      final tab = await f.c.read(budgetPlanProvider.future);
      final now = await f.c.read(currentFlexPlanProvider.future);
      final overview = await f.c.read(budgetProvider.future);

      expect(tab.month, cycle.key, reason: 'Budget tab opens on this cycle');
      expect(tab.row('groceries')?.plannedMinor, 150000);
      expect(tab.row('groceries')?.spentMinor, 30000);
      expect(tab.plannedMinor, 600000);

      expect(now.month, cycle.key, reason: 'Home reads the same cycle');
      expect(now.plannedMinor, tab.plannedMinor);
      expect(now.spentMinor, tab.spentMinor);

      expect(overview.planned, 6000.0);
      expect(overview.spent, 300.0);

      final safe = await f.c.read(safeToSpendProvider.future);
      expect(safe.budgetLeft, now.flex.remainingMinor / 100);
    });
  }
}
