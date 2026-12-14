import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/features/home/dashboard/dashboard_tiles.dart'
    show todayPace;

import '../../qa/harness.dart';
import '../../qa/seed.dart';

void main() {
  group('todayPace', () {
    test('nothing spent is an empty meter', () {
      expect(todayPace(spentToday: 0, remainingToday: 500), 0);
    });
    test('spent and remaining share the day allowance', () {
      expect(todayPace(spentToday: 100, remainingToday: 300), 0.25);
    });
    test('overspent or nothing left reads full, never past it', () {
      expect(todayPace(spentToday: 900, remainingToday: -200), 1);
      expect(todayPace(spentToday: 50, remainingToday: 0), 1);
      expect(todayPace(spentToday: 0, remainingToday: 0), 0);
    });
  });

  testWidgets('Home leads with one hero, then the daily habit group', (
    tester,
  ) async {
    AppClock.source = () => DateTime(2026, 12, 11, 10);
    addTearDown(() => AppClock.source = DateTime.now);
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/home',
      size: const Size(786, 1704),
      dpr: 2,
    );
    await seedTypical(app);
    await app.settle(6);
    await qaGuard(app, () async {
      expect(app.errors.drain(), isEmpty);
      // One dominant number, with today's pace inside it.
      expect(find.byKey(const Key('safe_hero')), findsOneWidget);
      expect(find.text('Safe to spend today'), findsOneWidget);
      expect(find.byKey(const Key('hero_today_pace')), findsOneWidget);
      expect(find.textContaining('% used'), findsOneWidget);
      expect(find.text('How is this worked out'), findsOneWidget);
      // The review row sits directly under the hero.
      expect(find.byKey(const ValueKey('review-card-home')), findsOneWidget);
    });
    await shutDown(tester);
  });
}
