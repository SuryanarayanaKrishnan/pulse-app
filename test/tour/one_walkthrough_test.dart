import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/router/router.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/coach/coach.dart';
import 'package:pulse/features/statements/locked_prompt.dart';
import 'package:pulse/features/tour/intro/intro_legacy.dart';
import 'package:pulse/features/tour/intro/intro_registry.dart';
import 'package:pulse/features/tour/intro/intro_scheduler.dart';
import 'package:pulse/features/tour/tab_tip.dart';
import 'package:pulse/features/tour/tour_progress.dart';

import '../qa/harness.dart';
import '../support/intro_env.dart';

/// #664: one walkthrough per session. A first visit starts a walkthrough
/// only when the scheduler grants the blocking slot; otherwise the tab tip
/// shows with "Show me around". Tips count as seen after 3 s on screen.
/// Capture and Plus walkthroughs run on request only, and no statement
/// sheet opens over a walkthrough.

/// Every intro event the scheduler sends.
class _Sink implements Analytics {
  final events = <AnalyticsEvent>[];
  @override
  Future<void> init() async {}
  @override
  void track(AnalyticsEvent e) => events.add(e);
  @override
  void screen(String name) {}
  @override
  void identify(String userId) {}
  @override
  void reset() {}

  /// `intro_shown` surfaces, in order.
  List<String> get shown => [
    for (final e in events)
      if (e.name == 'intro_shown')
        '${e.properties['surface']}:${e.properties['intro']}',
  ];
}

const _tabs = {
  TipTab.home: 'Home',
  TipTab.budget: 'Budget',
  TipTab.cards: 'Cards',
  TipTab.splits: 'Splits',
  TipTab.wealth: 'Wealth',
};

/// The app on the mock data, set up, intros allowed.
Future<ProviderContainer> _pumpApp(
  WidgetTester tester,
  MemoryKvStore kv, {
  Analytics? analytics,
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(390, 844) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tourKvProvider.overrideWithValue(kv),
        introLegacyPrefsProvider.overrideWithValue(MemoryLegacyPrefs()),
        repositoryProvider.overrideWithValue(
          MockPulseRepository(latency: Duration.zero),
        ),
        analyticsProvider.overrideWithValue(analytics ?? NoopAnalytics()),
        ownLedgerIntros,
        sessionProvider.overrideWith(
          (ref) => SessionController(
            onboarded: true,
            signedIn: true,
            connected: true,
          ),
        ),
      ],
      child: const PulseApp(),
    ),
  );
  await _settle(tester);
  return ProviderScope.containerOf(tester.element(find.byType(PulseApp)));
}

Future<void> _settle(WidgetTester tester, [int n = 30]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

final _coach = find.byKey(const Key('coach_card'));
final _tip = find.byKey(const Key('tab_tip'));
final _showAround = find.byKey(const Key('tab_tip_show_around'));

Future<void> _skipWalkthrough(WidgetTester tester) async {
  for (var i = 0; i < 8 && _coach.evaluate().isNotEmpty; i++) {
    final skip = find.byKey(const Key('coach_skip'));
    await tester.tap(
      skip.evaluate().isNotEmpty ? skip : find.byKey(const Key('coach_next')),
    );
    await _settle(tester, 8);
  }
  expect(_coach, findsNothing);
}

/// Opens [t] and watches it for [seconds], counting what appeared.
Future<({bool walkthrough, bool tip, bool showAround})> _visit(
  WidgetTester tester,
  TipTab t, {
  int seconds = 5,
}) async {
  if (t != TipTab.home) await tester.tap(find.text(_tabs[t]!).last);
  var walkthrough = false, tip = false, around = false;
  for (var i = 0; i < seconds * 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    walkthrough |= _coach.evaluate().isNotEmpty;
    tip |= find.text(tabTipCopy[t]!).evaluate().isNotEmpty;
    around |= _showAround.evaluate().isNotEmpty;
    // Never both at once.
    expect(
      _coach.evaluate().isNotEmpty && _tip.evaluate().isNotEmpty,
      isFalse,
      reason: 'a tip and a walkthrough stacked on ${t.key}',
    );
  }
  return (walkthrough: walkthrough, tip: tip, showAround: around);
}

void main() {
  group('registry', () {
    test('every walkthrough and tab tip is registered on its screen', () {
      for (final s in CoachScreen.values) {
        final i = introById(s.introId);
        expect(i, isNotNull, reason: s.introId);
        expect(i!.surface, IntroSurface.walkthrough);
        expect(i.screen, s.path);
        expect(i.label, isNotEmpty);
        // Never re-run by itself: the tab tip is its re-introduction.
        expect(i.maxReintros, 0, reason: s.introId);
        expect(IntroLegacy.sources[s.introId], isNotNull);
      }
      for (final t in TipTab.values) {
        final i = introById(t.introId);
        expect(i, isNotNull, reason: t.introId);
        expect(i!.surface, IntroSurface.tip);
        expect(i.screen, t.path);
        expect(i.light, isTrue);
        expect(i.firstVisit, isTrue);
        expect(i.maxReintros, greaterThan(0));
        expect(IntroLegacy.sources[t.introId], isNotNull);
      }
    });

    test('the screens are the app routes', () {
      expect(CoachScreen.home.path, Routes.home);
      expect(CoachScreen.budget.path, Routes.budget);
      expect(CoachScreen.cards.path, Routes.cards);
      expect(CoachScreen.splits.path, Routes.splits);
      expect(CoachScreen.wealth.path, Routes.wealth);
      expect(CoachScreen.categories.path, Routes.categories);
      expect(CoachScreen.vault.path, Routes.legacy);
      expect(CoachScreen.capture.path, Routes.applePaySetup);
      expect(CoachScreen.plus.path, Routes.plus);
    });

    test('Capture and Plus walkthroughs are on request only', () {
      for (final s in [CoachScreen.capture, CoachScreen.plus]) {
        final i = introById(s.introId)!;
        expect(i.firstVisit, isFalse);
        expect(i.contextOnly, isTrue);
      }
      for (final s in CoachScreen.values) {
        if (s == CoachScreen.capture || s == CoachScreen.plus) continue;
        expect(introById(s.introId)!.firstVisit, isTrue, reason: s.key);
      }
    });
  });

  group('day one', () {
    testWidgets('visiting the 5 tabs gives 1 walkthrough and 4 tips', (
      tester,
    ) async {
      final kv = MemoryKvStore()..data['tour.seen'] = '1';
      final sink = _Sink();
      final c = await _pumpApp(tester, kv, analytics: sink);
      final intros = c.read(introProvider.notifier);

      // Home: its walkthrough, and no tip (the walkthrough covers it).
      final home = await _visit(tester, TipTab.home, seconds: 2);
      expect(home.walkthrough, isTrue);
      await _skipWalkthrough(tester);
      await _settle(tester, 40);
      expect(_tip, findsNothing, reason: 'covered by the walkthrough');

      // The other four: a tip with "Show me around", never a walkthrough.
      for (final t in TipTab.values.skip(1)) {
        final v = await _visit(tester, t);
        expect(v.walkthrough, isFalse, reason: t.key);
        expect(v.tip, isTrue, reason: t.key);
        expect(v.showAround, isTrue, reason: t.key);
        expect(intros.record(t.introId).shows, 1, reason: t.key);
      }

      expect(intros.record(CoachScreen.home.introId).shows, 1);
      for (final t in TipTab.values.skip(1)) {
        expect(
          intros.record(CoachScreen.byKey(t.key)!.introId).shows,
          0,
          reason: '${t.key} walkthrough still to come, one per session',
        );
      }
      // What was really on screen: one walkthrough, four tips. Home's tip
      // counts as seen without being sent as shown.
      expect(intros.record(TipTab.home.introId).seen, isTrue);
      expect(sink.shown, [
        'walkthrough:walkthrough_home',
        'tip:tip_budget',
        'tip:tip_cards',
        'tip:tip_splits',
        'tip:tip_wealth',
      ]);
      // Back on Home nothing more shows this session.
      final again = await _visit(tester, TipTab.home, seconds: 3);
      expect(again.walkthrough || again.tip, isFalse);
      await tester.pump(const Duration(seconds: 12));
    });

    testWidgets('"Show me around" on a tip starts that tab\'s walkthrough', (
      tester,
    ) async {
      // Home's walkthrough already ran this session's slot.
      final kv = MemoryKvStore()
        ..data['tour.seen'] = '1'
        ..data['coach.seen.home'] = '1'
        ..data['tips.seen.home'] = '1';
      final c = await _pumpApp(tester, kv);
      final intros = c.read(introProvider.notifier);
      // Spend the session's walkthrough the way a first visit would.
      intros.markShown(CoachScreen.categories.introId);
      await tester.tap(find.text('Budget').last);
      await _settle(tester, 20);
      expect(_coach, findsNothing);
      expect(_showAround, findsOneWidget);
      expect(_showAround.hitTestable(), findsOneWidget);
      expect(tester.getSize(_showAround).height, greaterThanOrEqualTo(48));
      await tester.tap(_showAround);
      await _settle(tester, 15);
      expect(_coach, findsOneWidget);
      expect(_tip, findsNothing);
      expect(intros.record(TipTab.budget.introId).tapped, isTrue);
      expect(intros.record(CoachScreen.budget.introId).seen, isTrue);
      expect(kv.data['coach.seen.budget'], '1');
      await _skipWalkthrough(tester);
      await tester.pump(const Duration(seconds: 12));
    });
  });

  group('upgrade', () {
    testWidgets('over build 4c9b43d, nothing already seen is replayed', (
      tester,
    ) async {
      // What the tester build wrote for someone who had seen everything.
      final kv = MemoryKvStore()..data['tour.seen'] = '1';
      for (final s in CoachScreen.values) {
        kv.data['coach.seen.${s.key}'] = '1';
      }
      for (final t in TipTab.values) {
        kv.data['tips.seen.${t.key}'] = '1';
      }
      final sink = _Sink();
      await _pumpApp(tester, kv, analytics: sink);
      for (final t in TipTab.values) {
        final v = await _visit(tester, t, seconds: 3);
        expect(v.walkthrough || v.tip, isFalse, reason: t.key);
      }
      // Cars, deposits, bonds and insurance came after that build: their one
      // card is new to this person, not a replay.
      expect(sink.shown, everyElement('screen_card:wealth_kinds'));
      expect(sink.shown.length, lessThanOrEqualTo(1));
    });

    testWidgets('a walkthrough seen before is offered again only as its tip, '
        '21 days on', (tester) async {
      final longAgo = DateTime.now()
          .subtract(const Duration(days: 30))
          .millisecondsSinceEpoch;
      final kv = MemoryKvStore()
        ..data['tour.seen'] = '1'
        ..data['coach.seen.home'] = '1'
        ..data['tips.seen.home'] = '1'
        ..data['coach.seen.budget'] = '1'
        ..data['intro.rec.tip_budget'] = IntroRecord(
          shows: 1,
          lastShownMs: longAgo,
        ).encode()
        ..data['intro.rec.walkthrough_budget'] = IntroRecord(
          shows: 1,
          lastShownMs: longAgo,
        ).encode();
      await _pumpApp(tester, kv);
      final v = await _visit(tester, TipTab.budget);
      expect(v.walkthrough, isFalse, reason: 'never re-run by itself');
      expect(v.tip, isTrue, reason: 'its re-introduction');
      expect(v.showAround, isTrue);
      await tester.pump(const Duration(seconds: 12));
    });
  });

  group('on request only', () {
    for (final (screen, route) in [
      (CoachScreen.plus, '/plus'),
      (CoachScreen.capture, '/apple-pay-setup'),
    ]) {
      testWidgets('the ${screen.key} walkthrough never starts by itself', (
        tester,
      ) async {
        final app = await launchApp(
          tester,
          data: QaData.empty,
          location: route,
          tourKv: MemoryKvStore()..data['tour.seen'] = '1',
        );
        await qaGuard(app, () async {
          for (var i = 0; i < 30; i++) {
            await tester.pump(const Duration(milliseconds: 100));
            expect(_coach, findsNothing);
          }
          // Asked for, it runs.
          final host = find.byType(CoachHost);
          expect(host, findsWidgets);
          final ctx = tester.element(
            find.descendant(of: host.first, matching: find.byType(Scaffold)),
          );
          expect(CoachHost.replay(ctx), isTrue);
          await app.settle(6);
          expect(_coach, findsOneWidget);
          await _skipWalkthrough(tester);
        });
        await shutDown(tester);
      });
    }
  });

  group('statement sheets', () {
    testWidgets('never open over a walkthrough; asked once it closes', (
      tester,
    ) async {
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/home',
        tourKv: MemoryKvStore()..data['tour.seen'] = '1',
      );
      await qaGuard(app, () async {
        expect(_coach, findsOneWidget, reason: 'Home walkthrough');
        await app.real(
          () => app.db!
              .into(app.db!.statements)
              .insert(
                StatementsCompanion.insert(
                  id: 'locked-1',
                  institution: const Value('mashreq'),
                  originalFilename: const Value('card.pdf'),
                  fileSha256: const Value('abc'),
                  source: const Value('gmail'),
                  parseStatus: const Value('needs_password'),
                ),
              ),
        );
        app.container.invalidate(statementsProvider);
        await app.settle(10);
        expect(_coach, findsOneWidget);
        expect(find.text('Mashreq password'), findsNothing);
        expect(
          find.byKey(const Key('locked_statements_card')),
          findsOneWidget,
          reason: 'the card on Home is there meanwhile',
        );
        await _skipWalkthrough(tester);
        await app.settle(10);
        expect(find.text('Mashreq password'), findsOneWidget);
        // And no walkthrough or tip starts over the sheet.
        expect(_coach, findsNothing);
        Navigator.of(tester.element(find.text('Mashreq password'))).pop();
        await app.settle(6);
      });
      await shutDown(tester);
    });

    testWidgets('canAutoAsk follows the scheduler lock and open walkthroughs', (
      tester,
    ) async {
      final db = PulseDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      late WidgetRef ref;
      late BuildContext ctx;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tourKvProvider.overrideWithValue(MemoryKvStore()),
            introLegacyPrefsProvider.overrideWithValue(MemoryLegacyPrefs()),
            localDatabaseProvider.overrideWithValue(db),
            ownLedgerIntros,
            sessionProvider.overrideWith(
              (r) => SessionController(
                onboarded: true,
                signedIn: true,
                connected: true,
              ),
            ),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (c, r, _) {
                ref = r;
                ctx = c;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      final intros = ref.read(introProvider.notifier);
      await tester.runAsync(() => intros.ready);
      await tester.pump();
      expect(canAutoAsk(ctx, ref), isTrue);

      // A walkthrough granted (waiting its short delay) holds the screen.
      final pick = intros.requestSlot(
        IntroRequest.forIntro(CoachScreen.budget.introId, screen: '/budget'),
      );
      expect(pick, isNotNull);
      await tester.pump();
      expect(canAutoAsk(ctx, ref), isFalse);
      intros.release(pick!.id);
      await tester.pump();
      expect(canAutoAsk(ctx, ref), isTrue);

      // One on screen (by any route).
      coachOpen.value++;
      expect(canAutoAsk(ctx, ref), isFalse);
      coachOpen.value--;
      expect(canAutoAsk(ctx, ref), isTrue);

      // Another important prompt holds the screen.
      final hold = intros.holdPrompt('test');
      await tester.pump();
      expect(canAutoAsk(ctx, ref), isFalse);
      hold.release();
      await tester.pump();
      expect(canAutoAsk(ctx, ref), isTrue);

      // A light tab tip does not hold an important prompt back.
      final tip = intros.requestSlot(
        IntroRequest.forIntro(TipTab.home.introId, screen: '/home'),
      );
      expect(tip, isNotNull);
      await tester.pump();
      expect(canAutoAsk(ctx, ref), isTrue);
      intros.release(tip!.id);
    });
  });
}
