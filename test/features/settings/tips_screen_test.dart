import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/router/router.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/features/coach/coach_progress.dart';
import 'package:pulse/features/settings/tips_screen.dart';
import 'package:pulse/features/tour/intro/intro_registry.dart';
import 'package:pulse/features/tour/intro/intro_scheduler.dart';
import 'package:pulse/features/tour/tour_flow.dart';
import 'package:pulse/features/tour/tab_tip.dart' show tabTipCopy;
import 'package:pulse/features/tour/tour_progress.dart';

import '../../qa/harness.dart';
import '../../qa/seed.dart';
import '../../support/intro_env.dart';

/// #667: Settings > Tips and walkthroughs lists every intro by tab, with
/// New / Seen / Using and "Show me"; its reset keeps what is tapped or used.

final _coach = find.byKey(const Key('coach_card'));
final _tip = find.byKey(const Key('tab_tip'));

Finder _row(String id) => find.byKey(Key('tips_row_$id'));
Finder _status(String id, IntroStatus s) => find.descendant(
  of: _row(id),
  matching: find.byKey(Key('tips_status_${s.name}')),
);

/// What build 4c9b43d and the scheduler leave behind for someone a few days
/// in: Home seen, the Budget walkthrough seen, the Cards tip found (tapped),
/// the Splits tip's feature in use.
MemoryKvStore _kv() {
  final now = DateTime(2026, 11, 20, 10).millisecondsSinceEpoch;
  return MemoryKvStore()
    ..data['tour.seen'] = '1'
    ..data['coach.seen.home'] = '1'
    ..data['tips.seen.home'] = '1'
    ..data['coach.seen.budget'] = '1'
    ..data['intro.rec.tip_cards'] = IntroRecord(
      shows: 1,
      tapped: true,
      lastShownMs: now,
    ).encode()
    ..data['intro.rec.tip_splits'] = IntroRecord(
      shows: 1,
      lastShownMs: now,
      usedMs: now,
    ).encode();
}

Future<QaApp> _open(
  WidgetTester tester, {
  MemoryKvStore? kv,
  bool dark = false,
  double textScale = 1.0,
  bool typical = false,
}) async {
  final app = await launchApp(
    tester,
    data: QaData.empty,
    location: Routes.settingsTips,
    tourKv: kv ?? _kv(),
    overrides: introTestOverrides(),
    dark: dark,
    textScale: textScale,
  );
  if (typical) await seedTypical(app);
  await app.settle(8);
  return app;
}

/// Brings [f] on screen, looking down the list and then back up.
Future<void> _scrollTo(WidgetTester tester, Finder f) async {
  final list = find
      .descendant(
        of: find.byKey(const Key('tips_list')),
        matching: find.byType(Scrollable),
      )
      .first;
  for (final delta in [200.0, -200.0]) {
    if (f.evaluate().isNotEmpty) break;
    try {
      await tester.scrollUntilVisible(f, delta, scrollable: list);
    } on StateError {
      // Not that way: try the other.
    }
  }
  await tester.ensureVisible(f);
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  setUp(() => AppClock.source = () => DateTime(2026, 11, 20, 10));
  tearDown(() => AppClock.source = DateTime.now);

  group('pure', () {
    test('status: Using beats Seen beats New', () {
      const none = IntroSignals();
      expect(introStatus('a', IntroRecord.empty, none), IntroStatus.fresh);
      expect(
        introStatus('a', const IntroRecord(shows: 1), none),
        IntroStatus.seen,
      );
      expect(
        introStatus('a', const IntroRecord(tapped: true), none),
        IntroStatus.seen,
      );
      expect(
        introStatus('a', const IntroRecord(shows: 2, usedMs: 1), none),
        IntroStatus.using,
      );
      // The app's own signal counts as in use, before any mark.
      expect(
        introStatus('a', IntroRecord.empty, const IntroSignals(used: {'a'})),
        IntroStatus.using,
      );
    });

    test('every registered intro has a name and somewhere to show it', () {
      for (final i in introRegistry) {
        expect(i.label, isNotNull, reason: i.id);
        expect(i.label, isNotEmpty, reason: i.id);
        expect(introShowMeRoute(i), isNotNull, reason: i.id);
      }
    });

    test('a Home card opens its feature', () {
      const card = Intro(id: 'card_goals', surface: IntroSurface.homeCard);
      expect(introShowMeRoute(card), Routes.goals);
      const loose = Intro(id: 'nowhere', surface: IntroSurface.homeCard);
      expect(introShowMeRoute(loose), isNull);
    });

    test('the tour row counts its moments', () {
      expect(TourStep.values, hasLength(5));
      expect(tourLengthSummary(), 'Five short moments, about 20 seconds');
      expect(tourLengthSummary(1), 'One short moment, about 4 seconds');
      expect(tourLengthSummary(12), '12 short moments, about 48 seconds');
    });
  });

  testWidgets('lists every intro by tab with its status', (tester) async {
    final app = await _open(tester);
    await qaGuard(app, () async {
      expect(find.text('Tips and walkthroughs'), findsOneWidget);
      for (final key in ['home', 'budget', 'cards', 'splits', 'wealth']) {
        await _scrollTo(tester, find.byKey(Key('tips_group_$key')));
      }
      await _scrollTo(tester, find.byKey(const Key('tips_group_other')));

      // Every registered intro has a row.
      for (final i in introRegistry) {
        await _scrollTo(tester, _row(i.id));
        expect(
          find.descendant(of: _row(i.id), matching: find.text(i.label!)),
          findsOneWidget,
        );
      }

      // Statuses from the records (old keys read too).
      await _scrollTo(tester, _row('walkthrough_home'));
      expect(_status('walkthrough_home', IntroStatus.seen), findsOneWidget);
      expect(_status('tip_home', IntroStatus.seen), findsOneWidget);
      await _scrollTo(tester, _row('tip_budget'));
      expect(_status('walkthrough_budget', IntroStatus.seen), findsOneWidget);
      expect(_status('tip_budget', IntroStatus.fresh), findsOneWidget);
      await _scrollTo(tester, _row('tip_cards'));
      expect(_status('walkthrough_cards', IntroStatus.fresh), findsOneWidget);
      expect(_status('tip_cards', IntroStatus.seen), findsOneWidget);
      await _scrollTo(tester, _row('tip_splits'));
      expect(_status('tip_splits', IntroStatus.using), findsOneWidget);

      // Within a tab the walkthrough comes before its tip.
      final w = tester.getTopLeft(_row('walkthrough_splits')).dy;
      final t = tester.getTopLeft(_row('tip_splits')).dy;
      expect(w, lessThan(t));

      // Screens that are not tabs are listed under Other screens.
      await _scrollTo(tester, _row('walkthrough_plus'));
      expect(
        find.descendant(
          of: find.byKey(const Key('tips_group_other')),
          matching: _row('walkthrough_plus'),
        ),
        findsOneWidget,
      );
    });
    await shutDown(tester);
  });

  testWidgets('"Show me" replays the Budget walkthrough', (tester) async {
    final kv = _kv();
    final app = await _open(tester, kv: kv, typical: true);
    await qaGuard(app, () async {
      final intros = app.container.read(introProvider.notifier);
      // This session's walkthrough is spent: only a replay can run one.
      intros.markShown(CoachScreen.categories.introId);
      final shows = intros.record('walkthrough_budget').shows;
      await _scrollTo(
        tester,
        find.byKey(const Key('tips_show_walkthrough_budget')),
      );
      await tester.tap(find.byKey(const Key('tips_show_walkthrough_budget')));
      await app.settle(10);
      final ctx = tester.element(find.byType(Navigator).first);
      expect(
        GoRouter.of(ctx).routerDelegate.currentConfiguration.uri.path,
        Routes.budget,
      );
      expect(_coach, findsOneWidget);
      expect(_tip, findsNothing);
      // A replay does not count as one more showing, but it is seen.
      expect(intros.record('walkthrough_budget').shows, shows);
      expect(intros.lock.walkthroughUp, isTrue);
      // Skip it: it is not offered by itself again.
      for (var i = 0; i < 8 && _coach.evaluate().isNotEmpty; i++) {
        final skip = find.byKey(const Key('coach_skip'));
        await tester.tap(
          skip.evaluate().isNotEmpty
              ? skip
              : find.byKey(const Key('coach_next')),
        );
        await app.settle(4);
      }
      expect(_coach, findsNothing);
    });
    await shutDown(tester);
  });

  testWidgets('"Show me" on a tab tip shows that tip, seen or not', (
    tester,
  ) async {
    final app = await _open(tester, typical: true);
    await qaGuard(app, () async {
      await _scrollTo(tester, find.byKey(const Key('tips_show_tip_cards')));
      // Found before (tapped): it would never come back by itself.
      expect(_status('tip_cards', IntroStatus.seen), findsOneWidget);
      await tester.tap(find.byKey(const Key('tips_show_tip_cards')));
      await app.settle(8);
      expect(find.text(tabTipCopyFor(TipTab.cards)), findsOneWidget);
      expect(_coach, findsNothing);
    });
    await shutDown(tester);
  });

  testWidgets('a screen that is not a tab opens over the page', (tester) async {
    final app = await _open(tester);
    await qaGuard(app, () async {
      await _scrollTo(
        tester,
        find.byKey(const Key('tips_show_walkthrough_plus')),
      );
      await tester.tap(find.byKey(const Key('tips_show_walkthrough_plus')));
      await app.settle(10);
      expect(_coach, findsOneWidget, reason: 'Plus runs on request only');
      for (var i = 0; i < 8 && _coach.evaluate().isNotEmpty; i++) {
        final skip = find.byKey(const Key('coach_skip'));
        await tester.tap(
          skip.evaluate().isNotEmpty
              ? skip
              : find.byKey(const Key('coach_next')),
        );
        await app.settle(4);
      }
      // Back comes to the list.
      final ctx = tester.element(find.byType(Navigator).first);
      GoRouter.of(ctx).pop();
      await app.settle(6);
      expect(find.byKey(const Key('tips_list')), findsOneWidget);
    });
    await shutDown(tester);
  });

  testWidgets('reset makes seen intros new; tapped and used stay quiet', (
    tester,
  ) async {
    final kv = _kv();
    final app = await _open(tester, kv: kv);
    await qaGuard(app, () async {
      await tester.tap(find.byKey(const Key('tips_reset')));
      await app.settle(6);
      expect(find.text('Tips will show again, one at a time'), findsOneWidget);

      final intros = app.container.read(introProvider.notifier);
      expect(intros.record('walkthrough_home').seen, isFalse);
      expect(intros.record('tip_home').seen, isFalse);
      expect(intros.record('walkthrough_budget').seen, isFalse);
      // Found or in use: never again.
      expect(intros.record('tip_cards').tapped, isTrue);
      expect(intros.record('tip_splits').used, isTrue);
      // The old keys follow, so nothing replays the old state.
      expect(kv.data['coach.seen.home'], isNull);
      expect(kv.data['tips.seen.home'], isNull);

      await _scrollTo(tester, _row('walkthrough_home'));
      expect(_status('walkthrough_home', IntroStatus.fresh), findsOneWidget);
      expect(_status('tip_home', IntroStatus.fresh), findsOneWidget);
      await _scrollTo(tester, _row('tip_cards'));
      expect(_status('tip_cards', IntroStatus.seen), findsOneWidget);
      await _scrollTo(tester, _row('tip_splits'));
      expect(_status('tip_splits', IntroStatus.using), findsOneWidget);

      // And the Splits tip, whose feature is in use, stays away.
      await app.go(Routes.splits);
      await app.settle(8);
      expect(_tip, findsNothing);
    });
    await shutDown(tester);
  });

  for (final dark in [false, true]) {
    testWidgets(
      'at 2x text${dark ? ' in dark mode' : ''}: readable, 48dp Show me',
      (tester) async {
        final app = await _open(tester, dark: dark, textScale: 2.0, kv: _kv());
        await qaGuard(app, () async {
          expect(app.errors.entries, isEmpty);
          for (final i in introRegistry) {
            await _scrollTo(tester, _row(i.id));
            final show = find.byKey(Key('tips_show_${i.id}'));
            expect(show.hitTestable(), findsOneWidget, reason: i.id);
            final size = tester.getSize(show);
            expect(size.height, greaterThanOrEqualTo(48), reason: i.id);
            expect(size.width, greaterThanOrEqualTo(48), reason: i.id);
            // The name is never cut short.
            final name = tester.widget<Text>(
              find.descendant(of: _row(i.id), matching: find.text(i.label!)),
            );
            expect(name.maxLines, isNull);
          }
          // Status tags draw on the page's own surfaces in either theme.
          final tag = tester.widget<Container>(
            find.byKey(const Key('tips_status_fresh')).first,
          );
          final box = tag.decoration! as BoxDecoration;
          expect(box.color, isNotNull);
          expect(app.errors.entries, isEmpty);
          final semantics = tester.ensureSemantics();
          await _scrollTo(
            tester,
            find.byKey(const Key('tips_show_walkthrough_budget')),
          );
          expect(
            tester.getSemantics(
              find.byKey(const Key('tips_show_walkthrough_budget')),
            ),
            isSemantics(
              label: 'Show me: Budget walkthrough',
              isButton: true,
              hasTapAction: true,
            ),
          );
          semantics.dispose();
        });
        await shutDown(tester);
      },
    );
  }
}

/// The tab tip's line for [t].
String tabTipCopyFor(TipTab t) => tabTipCopy[t]!;
