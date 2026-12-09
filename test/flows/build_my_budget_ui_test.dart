import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/providers.dart';

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;

/// The journey that broke on 2 Dec: no budget yet -> tap "Build my budget" ->
/// type income -> "Use this budget" -> the Budget tab must show the budget.
/// Driven through the real screens on the real on-device repository, with a
/// payday after the 1st, because that is when "this month" is last month's.
void main() {
  for (final (payday, label) in [(25, 'payday 25'), (1, 'calendar month')]) {
    testWidgets('Build my budget on 2 Dec, $label: the Budget tab shows it', (
      tester,
    ) async {
      final prev = AppClock.source;
      AppClock.source = () => dubai(2026, 12, 2, 9);
      addTearDown(() => AppClock.source = prev);
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/budget',
        seed: (db) async {
          await db.putSetting('paycycle.day', '$payday');
        },
      );
      await qaGuard(app, () async {
        expect(
          find.byKey(const Key('budget_build')),
          findsOneWidget,
          reason: 'a fresh budget offers to build one',
        );
        await tester.tap(find.byKey(const Key('budget_build')));
        await app.settle(6);
        await tester.enterText(find.byKey(const Key('setup_income')), '12000');
        await app.settle(4);
        final apply = find.byKey(const Key('setup_apply'));
        await tester.ensureVisible(apply);
        await app.settle(2);
        await tester.tap(apply);
        await app.settle(8);

        // Back on the Budget tab: the empty state is gone and it shows plans.
        expect(
          find.byKey(const Key('budget_build')),
          findsNothing,
          reason: 'the budget was saved but the Budget tab still looks empty',
        );
        final overview = await app.real(
          () => app.container.read(repositoryProvider).budgetOverview(),
        );
        expect(overview.planned, greaterThan(0));
        final tab = await app.container.read(budgetPlanProvider.future);
        expect(tab.plannedMinor, greaterThan(0));
        expect(tab.plannedMinor, (overview.planned * 100).round());
        final home = await app.container.read(currentFlexPlanProvider.future);
        expect(home.plannedMinor, tab.plannedMinor, reason: 'Home agrees');
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });
  }
}
