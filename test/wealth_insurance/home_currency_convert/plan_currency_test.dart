import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/goals.dart' show GoalKind;
import 'package:pulse/core/engine/plan_currency.dart';

/// Synthetic only. The conversion behind a home currency switch (#631).
void main() {
  // The bundled rate: AED 0.0425 per rupee.
  const toInr = 1 / 0.0425;
  const toAed = 0.0425;

  group('rounding', () {
    test('plans round to whole units, real money to fils or paise', () {
      expect(convertWhole(1170000, toInr), 27529400); // AED 11,700 -> ₹2,75,294
      expect(convertWhole(160000, toInr), 3764700); // AED 1,600 -> ₹37,647
      expect(convertMinor(160000, toInr), 3764706); // ₹37,647.06
      expect(convertWhole(0, toInr), 0);
      expect(convertWhole(-5000, toInr), -117600);
    });

    test('a budget comes back to the same dirhams at the inverse rate', () {
      for (final aed in [100, 1600, 6250, 11700, 99999]) {
        final inr = convertWhole(aed * 100, toInr);
        expect(convertWhole(inr, toAed), aed * 100, reason: 'AED $aed');
      }
    });

    test('isInverseRate is exact to the rate, not the day', () {
      expect(isInverseRate(toAed, toInr), isTrue);
      expect(isInverseRate(0.0426, toInr), isFalse);
    });
  });

  group('convertPlans', () {
    const figures = PlanFigures(
      limits: [
        PlanLimit('groceries', '2026-11-01', 150000),
        PlanLimit('groceries', '2026-12-01', 160000),
        PlanLimit('rent', '2026-12-01', 625000),
      ],
      categories: [
        PlanCategoryMoney('travel', cycleCostMinor: 3000000, openMinor: 12345),
      ],
      moves: [PlanMove('mv1', '2026-12-01', 20000)],
      goals: [
        PlanGoal(
          id: 'g1',
          name: 'Car',
          kind: GoalKind.save,
          targetMinor: 6000000,
          startMinor: 1200000,
          monthlyMinor: 300000,
          contributions: [
            PlanContribution('c1', 33333),
            PlanContribution('c2', 33333),
            PlanContribution('c3', 33334),
          ],
        ),
      ],
      salaryMinor: 1500000,
      salaryPlans: [
        PlanSalaryPlan('2026-12-01', 1500000, [
          PlanSalaryLine('bill:rent', 625000, 600000),
        ]),
      ],
    );

    test('every figure converts, each by its own rule', () {
      final c = convertPlans(figures, toInr);
      final a = c.after;
      expect([for (final l in a.limits) l.minor], [3529400, 3764700, 14705900]);
      expect(a.categories.single.cycleCostMinor, 70588200);
      expect(a.categories.single.openMinor, 290471); // ₹2,904.71
      expect(a.moves.single.minor, 470600);
      final g = a.goals.single;
      expect(g.targetMinor, 141176500);
      expect(g.monthlyMinor, 7058800);
      expect(g.startMinor, 28235294);
      expect(a.salaryMinor, 35294100);
      expect(a.salaryPlans.single.salaryMinor, 35294118);
      expect(a.salaryPlans.single.lines.single.minor, 14705882);
      expect(a.salaryPlans.single.lines.single.suggestedMinor, 14117647);
      expect(c.pairs['limit|rent|2026-12-01'], [625000, 14705900]);
      expect(c.pairs['salary'], [1500000, 35294100]);
    });

    test('contributions convert as a running total: the parts add up', () {
      final g = convertPlans(figures, toInr).after.goals.single;
      final saved = figures.goals.single.currentMinor; // 1,300,000 fils
      expect(g.currentMinor, convertMinor(saved, toInr));
      expect(
        g.startMinor + g.contributions.fold(0, (s, c) => s + c.minor),
        g.currentMinor,
      );
    });

    test('a goal just reached stays reached, one just short stays short', () {
      PlanGoal save(int target, int saved) => PlanGoal(
        id: 'g',
        name: 'G',
        kind: GoalKind.save,
        targetMinor: target,
        startMinor: saved,
      );
      // AED 1,000.02 target -> ₹23,530 whole; saved converts to 23,529.88.
      for (final rate in [toInr, toAed, 3.6725, 0.2723]) {
        for (final (t, s) in [
          (100002, 100002),
          (100000, 99999),
          (100000, 100000),
          (2353000, 2352988),
        ]) {
          final before = save(t, s);
          final after = convertPlans(
            PlanFigures(goals: [before]),
            rate,
          ).after.goals.single;
          expect(
            after.reached,
            before.reached,
            reason: 'target $t saved $s at $rate',
          );
        }
      }
    });

    test('paying down: done stays done, not done stays not done', () {
      final rnd = Random(631);
      for (var i = 0; i < 400; i++) {
        final start = 1 + rnd.nextInt(5000000);
        final paid = [
          for (var k = 0; k < 1 + rnd.nextInt(4); k++) rnd.nextInt(start),
        ];
        final g = PlanGoal(
          id: 'p$i',
          name: 'Card',
          kind: GoalKind.paydown,
          targetMinor: 0,
          startMinor: start,
          contributions: [
            for (var k = 0; k < paid.length; k++)
              PlanContribution('c$i-$k', paid[k]),
          ],
        );
        for (final rate in [toInr, toAed]) {
          final a = convertPlans(
            PlanFigures(goals: [g]),
            rate,
          ).after.goals.single;
          expect(a.reached, g.reached, reason: 'goal $i at $rate');
        }
      }
    });

    test('straight back at the inverse rate restores every untouched '
        'figure exactly, even ones rounding would move', () {
      // Rupee figures that do not survive a plain round trip.
      const inr = PlanFigures(
        limits: [PlanLimit('dining', '2026-12-01', 1234500)],
        goals: [
          PlanGoal(
            id: 'g',
            name: 'Trip',
            kind: GoalKind.save,
            targetMinor: 12345600,
            startMinor: 12345,
            monthlyMinor: 987600,
            contributions: [PlanContribution('c', 501)],
          ),
        ],
        salaryMinor: 15432100,
      );
      final there = convertPlans(inr, toAed);
      final plainBack = convertPlans(there.after, toInr);
      expect(
        plainBack.after.limits.single.minor,
        isNot(1234500),
        reason: 'proves the restore below does real work',
      );
      final back = convertPlans(there.after, toInr, restore: there.pairs);
      expect(back.after.limits.single.minor, 1234500);
      expect(back.after.salaryMinor, 15432100);
      final g = back.after.goals.single;
      expect(g.targetMinor, 12345600);
      expect(g.startMinor, 12345);
      expect(g.monthlyMinor, 987600);
      expect(g.contributions.single.minor, 501);
    });

    test('a figure edited since the last switch converts afresh', () {
      const aed = PlanFigures(
        limits: [
          PlanLimit('dining', '2026-12-01', 90000),
          PlanLimit('rent', '2026-12-01', 625000),
        ],
      );
      final there = convertPlans(aed, toInr);
      // The person raised dining in rupees after switching.
      final edited = PlanFigures(
        limits: [
          const PlanLimit('dining', '2026-12-01', 2500000),
          there.after.limits[1],
        ],
      );
      final back = convertPlans(edited, toAed, restore: there.pairs);
      expect(back.after.limits[0].minor, convertWhole(2500000, toAed));
      expect(back.after.limits[1].minor, 625000);
    });

    test(
      'a goal with one edited number converts whole, never half restored',
      () {
        const g0 = PlanGoal(
          id: 'g',
          name: 'Trip',
          kind: GoalKind.save,
          targetMinor: 1000000,
          startMinor: 50000,
          contributions: [PlanContribution('c', 25000)],
        );
        final there = convertPlans(const PlanFigures(goals: [g0]), toInr);
        final edited = there.after.goals.single.copyWith(targetMinor: 30000000);
        final back = convertPlans(
          PlanFigures(goals: [edited]),
          toAed,
          restore: there.pairs,
        ).after.goals.single;
        expect(back.targetMinor, convertWhole(30000000, toAed));
        expect(back.currentMinor, convertMinor(edited.currentMinor, toAed));
      },
    );

    test('nothing to convert is empty', () {
      expect(const PlanFigures().isEmpty, isTrue);
      expect(
        const PlanFigures(limits: [PlanLimit('x', '2026-12-01', 0)]).isEmpty,
        isTrue,
      );
      expect(figures.isEmpty, isFalse);
    });
  });

  group('planChanges', () {
    test('lists this month: limit in force, yearly cost, goal parts, salary '
        'and this month\'s salary plan', () {
      const before = PlanFigures(
        limits: [
          PlanLimit('groceries', '2026-11-01', 150000),
          PlanLimit('groceries', '2027-01-01', 170000),
          PlanLimit('rent', '2026-12-01', 625000),
        ],
        categories: [
          PlanCategoryMoney('travel', cycleCostMinor: 3000000),
          PlanCategoryMoney('gifts', openMinor: 500),
        ],
        goals: [
          PlanGoal(
            id: 'g',
            name: 'Car',
            kind: GoalKind.save,
            targetMinor: 6000000,
            startMinor: 1200000,
            monthlyMinor: 300000,
          ),
          PlanGoal(
            id: 'p',
            name: 'Card',
            kind: GoalKind.paydown,
            targetMinor: 0,
            startMinor: 900000,
          ),
        ],
        salaryMinor: 1500000,
        salaryPlans: [
          PlanSalaryPlan('2026-11-01', 1400000, []),
          PlanSalaryPlan('2026-12-01', 1500000, []),
        ],
      );
      final after = convertPlans(before, toInr).after;
      final ch = planChanges(
        before,
        after,
        month: '2026-12-01',
        categoryLabel: (id) =>
            {'groceries': 'Groceries', 'rent': 'Rent'}[id] ?? id,
      );
      expect(
        [for (final c in ch) c.key],
        [
          'limit|groceries',
          'limit|rent',
          'cycle|travel',
          'goal|g|target',
          'goal|g|current',
          'goal|g|monthly',
          'goal|p|current',
          'salary',
          'splan|2026-12-01',
        ],
      );
      final groceries = ch.first;
      expect(groceries.label, 'Groceries');
      expect(groceries.beforeMinor, 150000, reason: 'November limit in force');
      expect(groceries.afterMinor, 3529400);
      expect(ch[2].label, 'travel, yearly cost');
      expect(ch[6].label, 'Card, still owed');
      expect(ch[6].exact, isTrue);
    });
  });
}
