import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/goals.dart' show addMonths;
import 'package:pulse/data/local/goal_store.dart';
import 'package:pulse/features/goals/goal_detail_screen.dart';
import 'package:pulse/features/goals/goal_widgets.dart';
import 'package:pulse/features/goals/goals_screen.dart';

import 'goals_widget_test.dart' show Rig, pump, goal, contrib, daysAgo;

CalDate monthsAhead(int n) => addMonths(CalDate.parse(daysAgo(0).toIso()), n);

void main() {
  testWidgets('a goal behind its line shows the path and the catch-up', (
    tester,
  ) async {
    final rig = Rig(
      MemoryGoalStore(
        goals: [goal(target: 6000000, date: monthsAhead(6))],
        contributions: [contrib('c1', 100000, 10)],
      ),
    );
    await pump(tester, rig, const GoalDetailScreen(goalId: 'g1'));

    expect(find.byKey(const Key('goal_path')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('goal_path_summary'))).data,
      contains('behind the plan line'),
    );
    final catchUp = find.byKey(const Key('goal_catch_up'));
    expect(catchUp, findsOneWidget);

    // Catch up opens the sheet with the gap already filled in.
    await tester.ensureVisible(catchUp);
    await tester.tap(catchUp);
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(
      find.byKey(const Key('contribution_amount')),
    );
    expect(field.controller!.text, isNotEmpty);
    final filled = int.parse(field.controller!.text);
    expect(filled, greaterThan(20000));

    await tester.tap(find.byKey(const Key('contribution_save')));
    await tester.pumpAndSettle();
    final put = (await rig.store.contributions())
        .where((c) => c.id != 'c1')
        .single;
    expect(put.amountMinor, filled * 100);
    // Back on the line: the catch-up button goes away.
    expect(find.byKey(const Key('goal_catch_up')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('quick amounts fill the field in one tap', (tester) async {
    final rig = Rig(
      MemoryGoalStore(
        goals: [goal(target: 1200000, monthly: 150000, date: monthsAhead(12))],
      ),
    );
    await pump(tester, rig, const GoalDetailScreen(goalId: 'g1'));
    await tester.tap(find.byKey(const Key('goal_add')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('contribution_quick')), findsOneWidget);

    await tester.tap(find.byKey(const Key('quick_Monthly plan')));
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('contribution_amount')))
          .controller!
          .text,
      '1500',
    );
    await tester.tap(find.byKey(const Key('quick_Finish it')));
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('contribution_amount')))
          .controller!
          .text,
      '12000',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a goal with no date has no path and no catch-up', (
    tester,
  ) async {
    final rig = Rig(MemoryGoalStore(goals: [goal(monthly: 150000)]));
    await pump(tester, rig, const GoalDetailScreen(goalId: 'g1'));
    expect(find.byKey(const Key('goal_path')), findsNothing);
    expect(find.byKey(const Key('goal_catch_up')), findsNothing);
  });

  testWidgets('the goal row says how far behind plan it is', (tester) async {
    final rig = Rig(
      MemoryGoalStore(
        goals: [goal(target: 6000000, date: monthsAhead(6))],
        contributions: [contrib('c1', 100000, 10)],
      ),
    );
    await pump(tester, rig, const GoalsScreen());
    expect(find.byType(GoalRow), findsOneWidget);
    expect(find.textContaining('behind plan'), findsOneWidget);
  });
}
