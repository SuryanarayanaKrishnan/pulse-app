import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/budget_suggest.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';

import 'flow_harness.dart';

const _plan = SuggestedBudget(
  lines: [
    SuggestedLine('groceries', 150000, SuggestBasis.known, fixed: false),
    SuggestedLine('dining', 50000, SuggestBasis.known, fixed: false),
  ],
  savingsMinor: 0,
  incomeMinor: 800000,
);

Future<void> _everySurfaceShows(Flow f, int plannedMinor) async {
  f.refresh();
  expect(
    (await f.c.read(budgetPlanProvider.future)).plannedMinor,
    plannedMinor,
    reason: 'Budget tab',
  );
  expect(
    (await f.c.read(currentFlexPlanProvider.future)).plannedMinor,
    plannedMinor,
    reason: 'Home',
  );
  expect(
    (await f.c.read(budgetProvider.future)).planned * 100,
    plannedMinor,
    reason: 'overview',
  );
}

void main() {
  _setBudgetTests();
  test(
    'a budget built before the payday was set still shows after setting it',
    () async {
      // 2 Dec, no payday known: Build my budget files under December.
      final f = await Flow.open(now: dubai(2026, 12, 2, 9));
      await f.c.read(budgetImportServiceProvider).applySuggestion(_plan);
      await _everySurfaceShows(f, 200000);
      // The person then says pay lands on the 25th: the budget month in force
      // is November's, and the budget must come with it.
      await f.repo.setPayCycleDay(25);
      f.c.invalidate(payCycleProvider);
      f.c.invalidate(budgetMonthProvider);
      await _everySurfaceShows(f, 200000);
    },
  );

  test(
    'typing a salary with a payday after building the budget keeps it',
    () async {
      final f = await Flow.open(now: dubai(2026, 12, 2, 9));
      await f.c.read(budgetImportServiceProvider).applySuggestion(_plan);
      await f.repo.setManualSalary(
        const ManualSalary(amountMinor: 1200000, day: 26),
      );
      f.c.invalidate(manualSalaryProvider);
      f.c.invalidate(payCycleProvider);
      f.c.invalidate(budgetMonthProvider);
      await _everySurfaceShows(f, 200000);
    },
  );

  test(
    'limits set by an older build under the calendar month are found',
    () async {
      final f = await Flow.open(now: dubai(2026, 12, 2, 9), payday: 25);
      final plan = f.c.read(budgetPlanServiceProvider);
      // What the pre-fix "Build my budget" wrote on 2 Dec with payday 25.
      await plan.setMonthly('groceries', DateTime(2026, 12), 150000);
      await plan.setMonthly('dining', DateTime(2026, 12), 50000);
      await _everySurfaceShows(f, 200000);
    },
  );

  test('a deliberate later start is not pulled back', () async {
    final f = await Flow.open(now: dubai(2026, 12, 2, 9), payday: 25);
    final plan = f.c.read(budgetPlanServiceProvider);
    // A limit scheduled for January only.
    await plan.setMonthly('groceries', DateTime(2027, 1), 150000);
    await _everySurfaceShows(f, 0);
  });

  test('the budget carries into the next cycle on payday', () async {
    final f = await Flow.open(now: dubai(2026, 12, 20, 9), payday: 25);
    await f.c.read(budgetImportServiceProvider).applySuggestion(_plan);
    await _everySurfaceShows(f, 200000);
    f.setNow(dubai(2026, 12, 25, 9));
    f.c.invalidate(todayProvider);
    await _everySurfaceShows(f, 200000);
    expect((await f.c.read(budgetPlanProvider.future)).month, '2026-12-01');
    expect(f.today, const CalDate(2026, 12, 25));
  });
}

void _setBudgetTests() {
  for (final payday in [1, 25]) {
    test(
      'editing one category budget (payday $payday) shows on every surface',
      () async {
        final f = await Flow.open(now: dubai(2026, 12, 2, 9), payday: payday);
        await f.repo.setBudget(await f.category('groceries'), 1500);
        await _everySurfaceShows(f, 150000);
      },
    );
  }
}
