import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/goals.dart' show GoalKind;
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/goal_models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/salary_sorter.dart';

import '../../qa/harness.dart';

/// Synthetic: payday 25, AED 18,500 salary on 25 Nov, a card due 12 Dec and
/// an emergency-fund goal of AED 1,500 a month.
Future<void> seedSalaryDay(QaApp app, {bool salary = true}) async {
  final repo = app.container.read(repositoryProvider);
  await app.real(() async {
    await repo.setPayCycleDay(25);
    await repo.addCard(
      catalogId: 'enbd-skywards-infinite',
      last4: '4421',
      limit: 30000,
      owed: 3120.50,
      statementDay: 18,
      dueDay: 12,
    );
    final cats = await repo.categories();
    if (salary) {
      await repo.addManualTransaction(
        merchant: 'Acme Trading LLC',
        amount: 18500,
        category: cats.firstWhere((c) => c.id == 'salary'),
        date: DateTime(2026, 11, 25, 8),
      );
    }
    await app.container
        .read(goalServiceProvider)
        .save(
          GoalRecord(
            id: 'g1',
            name: 'Emergency fund',
            kind: GoalKind.save,
            targetMinor: 3000000,
            monthlyMinor: 150000,
            createdAt: DateTime(2026, 10, 1),
          ),
        );
  });
  app.container
    ..invalidate(repositoryProvider)
    ..invalidate(goalsProvider)
    ..invalidate(payCycleProvider)
    ..invalidate(salarySorterProvider);
  await app.settle(10);
}

void main() {
  setUp(() => AppClock.source = () => DateTime(2026, 11, 26, 10));
  tearDown(() => AppClock.source = DateTime.now);

  testWidgets('no salary yet: the plan says what will happen', (tester) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/salary-plan',
      size: const Size(1179, 2556),
    );
    await qaGuard(app, () async {
      await seedSalaryDay(app, salary: false);
      expect(find.text('No salary this month yet'), findsOneWidget);
      expect(app.errors.entries, isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('edit a line, save the plan, tick a transfer', (tester) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/salary-plan',
      size: const Size(1179, 3600),
    );
    await qaGuard(app, () async {
      await seedSalaryDay(app);
      // 18,500 - 3,120.50 card - 1,500 goal = 13,879.50 over 29 days.
      expect(find.text('AED 13,880'), findsOneWidget);
      expect(find.textContaining('AED 479 a day for 29 days'), findsOneWidget);
      expect(find.textContaining('Pulse does not move money'), findsOneWidget);

      await tester.tap(find.byKey(const Key('sorter_line_goal:g1')));
      await app.settle(4);
      await tester.enterText(find.byKey(const Key('sorter_amount')), '2500');
      await tester.tap(find.byKey(const Key('sorter_amount_done')));
      await app.settle(4);
      expect(find.text('AED 12,880'), findsOneWidget);
      expect(find.textContaining('You changed it'), findsOneWidget);

      await tester.tap(find.byKey(const Key('sorter_save')));
      await app.settle(6);
      final saved = await app.real(
        () => app.container.read(salaryPlansProvider.future),
      );
      final plan = saved.plans['2026-11-01']!;
      expect(plan.saved, isTrue);
      expect(plan.spendingMinor, 1287950);
      expect(find.byKey(const Key('sorter_save')), findsNothing);

      await tester.tap(find.byKey(const Key('sorter_done_goal:g1')));
      await app.settle(4);
      expect(find.textContaining('1 of 2 done'), findsOneWidget);
      final ticked = await app.real(
        () => app.container.read(salaryPlansProvider.future),
      );
      expect(ticked.plans['2026-11-01']!.doneCount, 1);
      expect(app.errors.entries, isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('Home offers the sort once, and Not now hides it', (
    tester,
  ) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/home',
      size: const Size(1179, 5200),
    );
    await qaGuard(app, () async {
      await seedSalaryDay(app);
      expect(find.text('Salary landed: AED\u00A018,500'), findsOneWidget);
      await tester.tap(find.byKey(const Key('salary_day_dismiss')));
      await app.settle(6);
      expect(find.byKey(const Key('salary_day_card')), findsNothing);
      expect(app.errors.entries, isEmpty);
    });
    await shutDown(tester);
  });
}
