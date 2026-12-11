import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/data/local/goal_store.dart';
import 'package:pulse/features/home/dashboard/dashboard_layout.dart';
import 'package:pulse/features/home/dashboard/dashboard_tiles.dart';

import '../goals/goal_path_widget_test.dart' show monthsAhead;
import '../goals/goals_widget_test.dart' show Rig, pump, goal, contrib;

Widget _tile() => const Scaffold(
  body: SingleChildScrollView(child: DashTile(DashWidget(DashKind.goals))),
);

void main() {
  testWidgets('Home offers the catch-up for the goal furthest behind', (
    tester,
  ) async {
    final rig = Rig(
      MemoryGoalStore(
        goals: [goal(target: 6000000, date: monthsAhead(6))],
        contributions: [contrib('c1', 100000, 10)],
      ),
    );
    await pump(tester, rig, _tile());

    final row = find.byKey(const Key('home_goal_catch_up'));
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.textContaining('to catch up')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.text('on Trip to Japan')),
      findsOneWidget,
    );

    await tester.tap(row);
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(
      find.byKey(const Key('contribution_amount')),
    );
    expect(int.parse(field.controller!.text), greaterThan(20000));
    expect(tester.takeException(), isNull);
  });

  testWidgets('no catch-up row when every goal is on plan', (tester) async {
    final rig = Rig(
      MemoryGoalStore(
        goals: [goal(target: 1200000, date: monthsAhead(12))],
        contributions: [contrib('c1', 600000, 2)],
      ),
    );
    await pump(tester, rig, _tile());
    expect(find.byKey(const Key('home_goal_catch_up')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
