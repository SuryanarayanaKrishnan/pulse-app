import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/goal_service.dart';
import 'package:pulse/data/local/goal_store.dart';
import 'package:pulse/features/goals/goal_detail_screen.dart';

import 'goals_widget_test.dart' show Rig, contrib, goal, pump;

/// Taking a goal or one of its entries out is undoable.
void main() {
  test('restore puts a deleted goal back with its history', () async {
    final store = MemoryGoalStore(
      goals: [goal()],
      contributions: [contrib('c1', 50000, 10), contrib('c2', 20000, 3)],
    );
    final service = GoalService(store: store, assets: () async => const []);
    final before = (await service.view('g1'))!;
    await service.delete('g1');
    expect(await service.views(), isEmpty);
    await service.restore(before.record, before.contributions);
    final back = (await service.view('g1'))!;
    expect(back.record.name, before.record.name);
    expect(back.contributions.map((c) => c.id), ['c1', 'c2']);
  });

  test('restoreContribution puts one entry back', () async {
    final store = MemoryGoalStore(
      goals: [goal()],
      contributions: [contrib('c1', 50000, 10)],
    );
    final service = GoalService(store: store, assets: () async => const []);
    final entry = (await store.contributions()).single;
    await service.removeContribution('c1');
    expect(await store.contributions(), isEmpty);
    await service.restoreContribution(entry);
    expect((await store.contributions()).single.amountMinor, 50000);
  });

  testWidgets('removing a history entry offers Undo, which puts it back', (
    tester,
  ) async {
    final rig = Rig(
      MemoryGoalStore(
        goals: [goal()],
        contributions: [contrib('c1', 50000, 10)],
      ),
    );
    await pump(tester, rig, const GoalDetailScreen(goalId: 'g1'));
    await tester.pumpAndSettle();
    final remove = find.descendant(
      of: find.byKey(const ValueKey('hist_c1')),
      matching: find.byTooltip('Remove'),
    );
    await tester.scrollUntilVisible(
      remove,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(await rig.store.contributions(), isEmpty);
    expect(find.text('Entry removed'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect((await rig.store.contributions()).single.id, 'c1');
  });

  testWidgets('deleting a goal offers Undo, which brings it back', (
    tester,
  ) async {
    final rig = Rig(
      MemoryGoalStore(
        goals: [goal()],
        contributions: [contrib('c1', 50000, 10)],
      ),
    );
    PulseTheme.useGoogleFonts = false;
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: '/wealth',
      routes: [
        GoRoute(
          path: '/wealth',
          builder: (_, _) => const Scaffold(body: Text('wealth')),
        ),
        GoRoute(
          path: '/goal',
          builder: (_, _) => const GoalDetailScreen(goalId: 'g1'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: rig.overrides,
        child: MaterialApp.router(
          theme: PulseTheme.light,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    router.push('/goal');
    await tester.pumpAndSettle();

    final delete = find.text('Delete goal');
    await tester.scrollUntilVisible(
      delete,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(delete);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(await rig.store.goals(), isEmpty);
    expect(find.text('wealth'), findsOneWidget, reason: 'back where it was');
    expect(find.text('Trip to Japan deleted'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect((await rig.store.goals()).single.id, 'g1');
    expect((await rig.store.contributions()).single.id, 'c1');
  });
}
