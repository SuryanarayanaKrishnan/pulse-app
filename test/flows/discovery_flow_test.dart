import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/features/family/family_screen.dart';
import 'package:pulse/features/household/household_screen.dart';
import 'package:pulse/features/settings/ai_screen.dart';
import 'package:pulse/features/settings/settings_screen.dart';

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;

/// Finding things, the way a first-time user does it: from the launch screen,
/// by tapping what is in front of them. Every feature surya named as hard
/// to find must be at most two taps from Home, and the buttons must say what
/// they do in words.
void main() {
  Future<QaApp> open(WidgetTester tester) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 2, 9);
    addTearDown(() => AppClock.source = prev);
    return launchApp(tester, data: QaData.empty, location: '/home');
  }

  Future<void> tap(QaApp app, WidgetTester t, Finder f) async {
    expect(f, findsOneWidget, reason: 'nothing to tap: $f');
    await t.tap(f);
    await app.settle(8);
  }

  Future<void> search(QaApp app, WidgetTester t, String q) async {
    await tap(app, t, find.byKey(const Key('open_search')));
    await t.enterText(find.byKey(const Key('features-search')), q);
    await app.settle(3);
  }

  testWidgets('the bottom buttons say Add and Ask in words', (tester) async {
    final app = await open(tester);
    await qaGuard(app, () async {
      expect(find.text('Add'), findsOneWidget);
      expect(find.text('Ask'), findsOneWidget);
    });
    await shutDown(tester);
  });

  testWidgets('Settings is one tap from Home and shows no made-up person', (
    tester,
  ) async {
    final app = await open(tester);
    await qaGuard(app, () async {
      await tap(app, tester, find.byKey(const Key('open_settings')));
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text('Sara Al Mansoori'), findsNothing);
      expect(find.text('sara@example.ae'), findsNothing);
    });
    await shutDown(tester);
  });

  testWidgets('Family is two taps away: Splits, then Family', (tester) async {
    final app = await open(tester);
    await qaGuard(app, () async {
      await tap(app, tester, find.text('Splits'));
      await tap(app, tester, find.byKey(const Key('shortcut-family')));
      expect(find.byType(FamilyScreen), findsOneWidget);
    });
    await shutDown(tester);
  });

  testWidgets('Household is two taps away: Splits, then Household', (
    tester,
  ) async {
    final app = await open(tester);
    await qaGuard(app, () async {
      await tap(app, tester, find.text('Splits'));
      await tap(app, tester, find.byKey(const Key('shortcut-household')));
      expect(find.byType(HouseholdScreen), findsOneWidget);
    });
    await shutDown(tester);
  });

  testWidgets('"ai" in Search opens the AI settings', (tester) async {
    final app = await open(tester);
    await qaGuard(app, () async {
      await search(app, tester, 'ai');
      await tap(app, tester, find.byKey(const Key('feature-ai')));
      expect(find.byType(AiScreen), findsOneWidget);
    });
    await shutDown(tester);
  });

  testWidgets('"calendar" in Search opens the spending calendar', (
    tester,
  ) async {
    final app = await open(tester);
    await qaGuard(app, () async {
      await search(app, tester, 'calendar');
      await tap(app, tester, find.byKey(const Key('feature-calendar')));
      // On the calendar, the toggle offers the way back to the list.
      expect(find.byTooltip('Show list'), findsOneWidget);
    });
    await shutDown(tester);
  });

  testWidgets('Search works from every tab, not just Home', (tester) async {
    for (final tab in ['budget', 'cards', 'splits', 'wealth']) {
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/$tab',
      );
      await qaGuard(app, () async {
        await search(app, tester, 'family');
        expect(
          find.byKey(const Key('feature-family')),
          findsOneWidget,
          reason: 'search on $tab finds Family',
        );
      });
      await shutDown(tester);
    }
  });
}
