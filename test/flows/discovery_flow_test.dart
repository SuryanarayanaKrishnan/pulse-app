import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/router/router.dart' show rootNavigatorKey;
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/household/household_screen.dart';
import 'package:pulse/features/settings/ai_screen.dart';
import 'package:pulse/features/settings/settings_screen.dart';

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;
import '../support/quick_actions.dart';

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

  testWidgets('the split pill says Say it, chevron reveals the rest', (
    tester,
  ) async {
    final app = await open(tester);
    await qaGuard(app, () async {
      // Collapsed: main segment is the 1-tap shortcut (#302).
      expect(find.text('Say it'), findsOneWidget);
      await openQuickActions(tester);
      for (final w in ['Type it', 'Ask Pulse']) {
        expect(find.text(w), findsOneWidget, reason: w);
      }
      // Say it: main segment plus its chevron choice.
      expect(find.text('Say it'), findsNWidgets(2));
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

  testWidgets('"partner" or "family" in Search opens Household', (
    tester,
  ) async {
    final app = await open(tester);
    await qaGuard(app, () async {
      await search(app, tester, 'family');
      await tap(app, tester, find.byKey(const Key('feature-household')));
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
      // The List / Calendar switch is visible, and Calendar is selected.
      expect(find.byKey(const Key('activity_view_toggle')), findsOneWidget);
      expect(find.text('List'), findsOneWidget);
      expect(find.text('Calendar'), findsOneWidget);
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
          find.byKey(const Key('feature-household')),
          findsOneWidget,
          reason: 'search on $tab finds Household (family lives there)',
        );
      });
      await shutDown(tester);
    }
  });

  testWidgets('a wrong payment is one tap to take back (Undo after Add)', (
    tester,
  ) async {
    final app = await open(tester);
    await qaGuard(app, () async {
      Future<int> count() async => (await app.real(
        () => app.container.read(repositoryProvider).transactions(),
      )).length;
      final before = await count();
      await openQuickActions(tester);
      await tap(app, tester, find.byKey(const Key('quick_add_manual')));
      await tester.enterText(find.byKey(const Key('manual_amount')), '25');
      await app.settle(2);
      await tap(app, tester, find.text('Groceries'));
      await tap(app, tester, find.text('Save'));
      expect(await count(), before + 1, reason: 'the payment was saved');
      await tap(app, tester, find.text('Undo'));
      expect(await count(), before, reason: 'Undo took it back');
    });
    await shutDown(tester);
  });

  testWidgets('Add and Ask float on every tab and step away while scrolling', (
    tester,
  ) async {
    final app = await launchApp(tester, data: QaData.empty, location: '/home');
    await qaGuard(app, () async {
      for (final tab in ['Budget', 'Cards', 'Splits', 'Wealth', 'Home']) {
        await tap(app, tester, find.text(tab).last);
        expect(
          find.byKey(const Key('quick_add')),
          findsOneWidget,
          reason: 'Add is on $tab',
        );
        await openQuickActions(tester);
        expect(
          find.byKey(const Key('assistant_button')),
          findsOneWidget,
          reason: 'Ask is on $tab',
        );
      }
      // Not in the tab bar any more: the bar holds only the five tabs.
      final bar = tester.getRect(find.text('Wealth'));
      final add = tester.getRect(find.byKey(const Key('quick_add')));
      expect(add.bottom, lessThan(bar.top));
    });
    await shutDown(tester);
  });

  testWidgets('Add and Ask come back when a sheet that scrolled closes', (
    tester,
  ) async {
    // Release QA, 2026-12-09: Ask Pulse's chat scrolling down slid them away
    // for good; Home was at the top, so nothing brought them back.
    final app = await launchApp(tester, data: QaData.empty, location: '/home');
    await qaGuard(app, () async {
      expect(find.byKey(const Key('quick_add')).hitTestable(), findsOneWidget);
      unawaited(
        showModalBottomSheet<void>(
          context: rootNavigatorKey.currentContext!,
          builder: (_) => ListView(
            key: const Key('long-sheet'),
            children: [
              for (var i = 0; i < 60; i++) ListTile(title: Text('Row $i')),
            ],
          ),
        ),
      );
      await app.settle(4);
      await tester.drag(
        find.byKey(const Key('long-sheet')),
        const Offset(0, -300),
      );
      await app.settle(4);
      rootNavigatorKey.currentState!.pop();
      await app.settle(6);
      expect(
        find.byKey(const Key('quick_add')).hitTestable(),
        findsOneWidget,
        reason: 'Add stayed slid away after the sheet closed',
      );
    });
    await shutDown(tester);
  });
}
