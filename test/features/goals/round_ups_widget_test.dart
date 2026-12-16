import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/goals.dart' show GoalKind;
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/goal_models.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/round_ups.dart';

import '../../qa/harness.dart';

/// Synthetic: one card, a few card payments this month and one goal.
Future<void> seedRoundUps(QaApp app, {bool enable = true}) async {
  final repo = app.container.read(repositoryProvider);
  await app.real(() async {
    final card = await repo.addCard(
      catalogId: 'enbd-skywards-infinite',
      last4: '4821',
      limit: 20000,
    );
    final cats = await repo.categories();
    SpendCategory cat(String id) => cats.firstWhere((c) => c.id == id);
    var h = 9;
    for (final (m, a) in [
      ('Carrefour', 23.40),
      ('ENOC', 118.75),
      ('Talabat', 40.00),
    ]) {
      await repo.addManualTransaction(
        merchant: m,
        amount: a,
        category: cat('groceries'),
        date: DateTime(2026, 12, 10, h++),
        accountId: card.id,
      );
    }
    await app.container
        .read(goalServiceProvider)
        .save(
          GoalRecord(
            id: 'g1',
            name: 'Emergency fund',
            kind: GoalKind.save,
            targetMinor: 2000000,
            monthlyMinor: 100000,
            createdAt: DateTime(2026, 10, 1),
          ),
        );
    if (enable) {
      final prefs = app.container.read(roundUpPrefsProvider.notifier);
      await app.container.read(roundUpPrefsProvider.future);
      await prefs.setEnabled(true);
      await prefs.setGoal('g1');
    }
  });
  app.container
    ..invalidate(repositoryProvider)
    ..invalidate(goalsProvider)
    ..invalidate(roundUpViewProvider);
  await app.settle(8);
}

void main() {
  setUp(() => AppClock.source = () => DateTime(2026, 12, 12, 10));
  tearDown(() => AppClock.source = DateTime.now);

  testWidgets('round-ups are off by default', (tester) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/goals',
      size: const Size(1179, 2556),
    );
    await qaGuard(app, () async {
      await seedRoundUps(app, enable: false);
      expect(find.byKey(const Key('roundups_card')), findsNothing);
      expect(find.byKey(const Key('settings_roundups')), findsOneWidget);
      expect(find.textContaining('Off · tally the change'), findsOneWidget);
      expect(app.errors.entries, isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('the month tally shows, and I moved it records it once', (
    tester,
  ) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/goals',
      size: const Size(1179, 2556),
    );
    await qaGuard(app, () async {
      await seedRoundUps(app);
      // 23.40 -> 25 and 118.75 -> 120: AED 2.85. AED 40 adds nothing.
      expect(
        find.text('You could move AED 2.85 to Emergency fund this month'),
        findsOneWidget,
      );
      expect(find.textContaining('2 card payments rounded up'), findsOneWidget);
      // No transfer: the only action is saying it was moved.
      expect(find.textContaining('Pulse does not move money'), findsOneWidget);
      await tester.tap(find.byKey(const Key('roundups_moved')));
      await app.settle(8);
      expect(find.text('Round-ups moved this month'), findsOneWidget);
      final goal = await app.real(
        () => app.container.read(goalServiceProvider).view('g1'),
      );
      expect(goal!.state.currentMinor, 285);
      expect(find.byKey(const Key('roundups_moved')), findsNothing);
      expect(app.errors.entries, isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('turning it on in the sheet picks the goal', (tester) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/goals',
      size: const Size(1179, 2556),
    );
    await qaGuard(app, () async {
      await seedRoundUps(app, enable: false);
      await tester.tap(find.byKey(const Key('settings_roundups')));
      await app.settle(4);
      expect(find.text('Round up card payments'), findsOneWidget);
      await tester.tap(find.byKey(const Key('roundups_switch')));
      await app.settle(6);
      final prefs = await app.real(
        () => app.container.read(roundUpPrefsProvider.future),
      );
      expect(prefs.enabled, isTrue);
      expect(prefs.goalId, 'g1');
      await tester.tap(find.byKey(const Key('roundups_step_1000')));
      await app.settle(4);
      expect(app.container.read(roundUpPrefsProvider).value!.stepMinor, 1000);
      expect(app.errors.entries, isEmpty);
    });
    await shutDown(tester);
  });
}
