import 'dart:convert';

import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/engine/budget_moves.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/flex_budget.dart' show BudgetGroup;
import 'package:pulse/core/engine/goals.dart' show GoalKind;
import 'package:pulse/core/engine/salary_sorter.dart';
import 'package:pulse/data/goal_models.dart';
import 'package:pulse/data/local/budget_plan_store.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/goal_store.dart';
import 'package:pulse/data/models.dart' show ManualSalary;
import 'package:pulse/data/plan_currency_service.dart';
import 'package:pulse/data/salary_sorter.dart';

/// Synthetic plans for the #631 tests: a budget this month and last, a yearly
/// bill, a move in each scope, a savings goal and a card to pay down, a typed
/// salary (payday the 1st, so budget months are calendar months) and a saved
/// salary plan for this month. Every figure in AED.
const month = '2026-12-01';

Future<void> seedPlans(PulseDatabase db, {KvStore? kv}) async {
  final b = LocalBudgetPlanStore(db);
  await b.saveLimit('groceries', '2026-11-01', 150000);
  await b.saveLimit('groceries', month, 160000);
  await b.saveLimit('rent', month, 625000);
  await b.saveLimit('dining', month, 90000);
  final cats = {for (final c in await b.categories()) c.id: c};
  await b.saveCategoryPlan(
    cats['travel']!.copyWith(
      group: BudgetGroup.nonMonthly,
      cycleCostMinor: 3000000,
      cycleMonths: 12,
      rolloverStart: month,
    ),
  );
  await b.addMove(
    const BudgetMove(
      id: 'mv_mine',
      month: month,
      fromId: 'dining',
      toId: 'groceries',
      amountMinor: 20000,
      scope: MoveScope.mine,
    ),
  );
  await b.addMove(
    const BudgetMove(
      id: 'mv_joint',
      month: month,
      fromId: 'dining',
      toId: 'groceries',
      amountMinor: 30000,
      scope: MoveScope.joint,
    ),
  );
  final g = LocalGoalStore(db);
  final created = DateTime.utc(2026, 6, 1);
  await g.saveGoal(
    GoalRecord(
      id: 'g_car',
      name: 'Save for a car',
      kind: GoalKind.save,
      targetMinor: 6000000,
      startMinor: 1200000,
      monthlyMinor: 300000,
      targetDate: const CalDate(2028, 2, 1),
      createdAt: created,
    ),
  );
  await g.saveGoal(
    GoalRecord(
      id: 'g_card',
      name: 'Clear the card',
      kind: GoalKind.paydown,
      targetMinor: 0,
      startMinor: 900000,
      createdAt: created,
    ),
  );
  for (final (id, goal, amount, day) in [
    ('c1', 'g_car', 300000, 5),
    ('c2', 'g_car', 300000, 20),
    ('c3', 'g_card', 100000, 10),
  ]) {
    await g.saveContribution(
      GoalContribution(
        id: id,
        goalId: goal,
        amountMinor: amount,
        date: CalDate(2026, 11, day),
      ),
    );
  }
  await db.putSetting(
    manualSalarySettingKey,
    jsonEncode(const ManualSalary(amountMinor: 1500000, day: 1).toJson()),
  );
  if (kv != null) {
    final plan = SalaryPlan(
      key: month,
      salaryMinor: 1500000,
      salaryOn: const CalDate(2026, 12, 1),
      nextPayday: const CalDate(2027, 1, 1),
      savedAt: DateTime.utc(2026, 12, 1, 9),
      lines: const [
        SortLine(
          id: 'bill:rent',
          bucket: SortBucket.bills,
          title: 'Rent',
          amountMinor: 625000,
          suggestedMinor: 600000,
        ),
        SortLine(
          id: 'goal:g_car',
          bucket: SortBucket.goals,
          title: 'Save for a car',
          amountMinor: 300000,
        ),
      ],
    );
    await kv.write(
      salaryPlansKey,
      jsonEncode(SalaryPlans(plans: {month: plan}).toJson()),
    );
  }
}

/// Every plan figure as stored, for exact before and after comparisons.
Future<Map<String, Object?>> storedPlans(
  PulseDatabase db, [
  KvStore? kv,
]) async {
  final b = LocalBudgetPlanStore(db);
  final g = LocalGoalStore(db);
  final limits = await b.limits();
  final cats = await b.categories();
  final moves = await b.moves();
  final goals = await g.goals();
  final contribs = await g.contributions();
  final salary = await db.setting(manualSalarySettingKey);
  return {
    'limits': {
      for (final l in limits) '${l.categoryId}|${l.month}': l.limitMinor,
    },
    'cycle': {
      for (final c in cats)
        if (c.cycleCostMinor != 0) c.id: c.cycleCostMinor,
    },
    'moves': {for (final m in moves) m.id: m.amountMinor},
    'goals': {
      for (final x in goals)
        x.id: [x.targetMinor, x.startMinor, x.monthlyMinor],
    },
    'contribs': {for (final c in contribs) c.id: c.amountMinor},
    'salary': salary == null ? null : jsonDecode(salary),
    'salaryPlans': kv == null ? null : await kv.read(salaryPlansKey),
  };
}
