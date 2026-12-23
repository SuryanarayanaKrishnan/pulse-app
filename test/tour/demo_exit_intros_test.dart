import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/demo/demo_gate.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/round_ups.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/cap_providers.dart';
import 'package:pulse/data/cap_snapshot.dart';
import 'package:pulse/data/demo_seed.dart';
import 'package:pulse/data/household_service.dart' show JointData;
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/round_ups.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/coach/coach_copy.dart';
import 'package:pulse/features/coach/coach_progress.dart';
import 'package:pulse/features/tour/intro/intro_legacy.dart';
import 'package:pulse/features/tour/intro/intro_scheduler.dart';
import 'package:pulse/features/tour/intro/intro_signals.dart';
import 'package:pulse/features/tour/nudges.dart';
import 'package:pulse/features/tour/tour_progress.dart';
import 'package:pulse/household/household_providers.dart';

import '../flows/flow_harness.dart' show dubai;
import '../qa/harness.dart';

/// #660: a new install opens on the demo, and "Start with my money" makes
/// the person onboarded without the onboarding screen, the only place that
/// marked the first-run tour seen. Walkthroughs and Home cards wait for that
/// mark, so people who started from the demo never got either.

Future<PulseDatabase> _demo() async {
  final db = await openDemoHousehold(
    open: () => PulseDatabase(NativeDatabase.memory()),
    bundledCatalog: () async =>
        File('assets/catalog/cards.json').readAsStringSync(),
  );
  DemoGate.db = db;
  return db;
}

class _Round extends RoundUpPrefsController {
  @override
  Future<RoundUpPrefs> build() async => const RoundUpPrefs();
}

/// The tour and Home-card controllers over [kv], with an empty ledger.
Future<ProviderContainer> _controllers(
  MemoryKvStore kv, {
  SessionController? session,
}) async {
  final c = ProviderContainer(
    overrides: [
      tourKvProvider.overrideWithValue(kv),
      introLegacyPrefsProvider.overrideWithValue(MemoryLegacyPrefs()),
      if (session != null) sessionProvider.overrideWithValue(session),
      // The person's own (empty) ledger: Home cards are on the intro
      // scheduler (#663), which shows nothing on sample data.
      introEnvironmentProvider.overrideWith(_OwnLedger.new),
      introOwnLedgerProvider.overrideWith(
        (ref) => !ref.watch(sessionProvider).demo,
      ),
      manualSalaryProvider.overrideWith((ref) async => null),
      myCardsProvider.overrideWith((ref) async => []),
      statementsProvider.overrideWith((ref) async => []),
      goalsProvider.overrideWith((ref) async => []),
      transactionsProvider.overrideWith((ref) async => []),
      jointDataProvider.overrideWith((ref) async => null as JointData?),
      roundUpPrefsProvider.overrideWith(_Round.new),
      capWatchProvider.overrideWith((ref) async => []),
      capSnapshotProvider.overrideWith(
        (ref) async =>
            const CapSnapshot(today: CalDate(2026, 12, 5), cards: []),
      ),
    ],
  );
  addTearDown(c.dispose);
  c.read(nudgeProvider);
  c.read(tourProgressProvider);
  c.listen(nudgeSignalsProvider, (_, _) {});
  await c.read(tourProgressProvider.notifier).ready;
  await c.read(introProvider.notifier).ready;
  await Future<void>.delayed(const Duration(milliseconds: 50));
  return c;
}

/// The app's own intro environment (demo and setup from the session), on
/// the person's ledger rather than the sample data a test without a
/// database reads as. No screen here: the app-wide sheet count an earlier
/// widget test left behind (its consent sheet was open) is not this one's.
class _OwnLedger extends LiveIntroEnvironment {
  _OwnLedger(super.ref);
  @override
  bool get sampleData => false;
  @override
  bool get sheetOpen => false;
  @override
  bool get keyboardOpen => false;
  @override
  bool get walkthroughOpen => false;
}

/// What an install that left the demo on the tester build (4c9b43d) has
/// stored: onboarded, out of the demo, tab tips seen, no tour mark.
MemoryKvStore _leftDemoOnTesterBuild() => MemoryKvStore()
  ..data[SessionController.onboardedKey] = '1'
  ..data[SessionController.demoKey] = '0'
  ..data['session.welcomed'] = '1'
  ..data['tips.seen.home'] = '1'
  ..data['tips.seen.budget'] = '1';

void main() {
  setUp(() {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 5, 9);
    addTearDown(() {
      AppClock.source = prev;
      DemoGate.db = null;
    });
  });

  testWidgets(
    'demo, Start with my money, then the first Home visit runs the Home '
    'walkthrough and a Home card can come after it',
    (tester) async {
      // One store, as on a phone: the session and the intros both keep
      // their flags in the same local settings.
      final kv = MemoryKvStore();
      final session = SessionController(
        demo: true,
        requireSignIn: false,
        store: kv,
      );
      final app = await launchApp(
        tester,
        data: QaData.empty,
        session: session,
        demo: _demo,
        tourKv: kv,
      );
      await qaGuard(app, () async {
        expect(
          find.byKey(const Key('coach_card')),
          findsNothing,
          reason: 'no walkthrough on sample money',
        );
        expect(kv.data['tour.seen'], isNull);

        await tester.tap(find.byKey(const Key('demo_start')));
        await app.settle(10);
        expect(session.demo, isFalse);
        expect(kv.data['tour.seen'], '1');
        expect(find.text('Set up Pulse'), findsOneWidget);
        expect(
          find.byKey(const Key('coach_card')),
          findsNothing,
          reason: 'setup has no walkthrough over it',
        );

        await tester.tap(find.byKey(const Key('setup-later')));
        await app.settle(20);
        expect(
          find.byKey(const Key('coach_card')),
          findsOneWidget,
          reason: 'the first Home visit starts the Home walkthrough',
        );
        expect(
          coachSteps[CoachScreen.home]!.any(
            (s) => find.text(s.title).evaluate().isNotEmpty,
          ),
          isTrue,
          reason: 'it is the Home walkthrough',
        );
        expect(
          find.byKey(const Key('tab_tip')),
          findsNothing,
          reason: 'one teaching card at a time: no tab tip on top',
        );

        // Through the walkthrough.
        for (var i = 0; i < 6; i++) {
          final next = find.byKey(const Key('coach_next'));
          if (next.evaluate().isEmpty) break;
          await tester.tap(next);
          await app.settle(8);
        }
        expect(find.byKey(const Key('coach_card')), findsNothing);
        expect(kv.data['coach.seen.home'], '1');
        expect(
          find.byKey(const Key('tab_tip')),
          findsNothing,
          reason: 'the walkthrough used up the Home tab tip',
        );

        final c = ProviderScope.containerOf(
          tester.element(find.byType(PulseApp)),
        );
        // Home cards wait for this mark. When one is due is the intro
        // scheduler's (#663; not on the day a walkthrough ran), covered
        // with the person's own ledger in the test below and nudges_test.
        expect(
          c.read(tourProgressProvider).tourSeen,
          isTrue,
          reason: 'Home cards are no longer held back',
        );
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    },
  );

  test('an install that left the demo before this fix gets the tour mark '
      'on next open, and a Home card can become due', () async {
    final kv = _leftDemoOnTesterBuild();
    // What that install's session reads from its store: onboarded, out of
    // the demo.
    final c = await _controllers(
      kv,
      session: SessionController(
        onboarded: true,
        requireSignIn: false,
        store: kv,
      ),
    );
    expect(c.read(tourProgressProvider).tourSeen, isTrue);
    expect(c.read(tourProgressProvider).shouldShowTour, isFalse);
    expect(kv.data['tour.seen'], '1', reason: 'written so it holds');
    expect(c.read(nudgeProvider.notifier).peek(), isNotNull);
  });

  test('upgrade over the tester build replays nothing already seen', () async {
    final kv = _leftDemoOnTesterBuild();
    final c = await _controllers(kv);
    // Tab tips are the scheduler's now (#664); it reads the old flags.
    final intros = c.read(introProvider.notifier);
    await intros.ready;
    expect(intros.record(TipTab.home.introId).seen, isTrue);
    expect(intros.record(TipTab.budget.introId).seen, isTrue);
    expect(intros.record(TipTab.cards.introId).seen, isFalse);
    expect(kv.data['tips.seen.home'], '1');
    expect(kv.data['tips.seen.budget'], '1');
  });

  test('an install that already has the tour mark behaves the same', () async {
    final kv = MemoryKvStore()
      ..data['tour.seen'] = '1'
      ..data['tips.seen.home'] = '1';
    final before = Map.of(kv.data);
    final c = await _controllers(kv);
    final p = c.read(tourProgressProvider);
    expect(p.tourSeen, isTrue);
    final intros = c.read(introProvider.notifier);
    await intros.ready;
    expect(intros.record(TipTab.home.introId).seen, isTrue);
    // The scheduler copies what it read into its own records; the old keys
    // themselves are left exactly as they were.
    expect(
      {
        for (final e in kv.data.entries)
          if (!e.key.startsWith('intro.')) e.key: e.value,
      },
      before,
      reason: 'no old key written on open',
    );
  });

  test(
    'a brand-new install still gets the first-run tour (not onboarded)',
    () async {
      final kv = MemoryKvStore();
      final c = await _controllers(kv);
      expect(c.read(tourProgressProvider).shouldShowTour, isTrue);
      expect(kv.data['tour.seen'], isNull);
    },
  );

  test('still in the demo: no tour mark and no Home card', () async {
    final kv = MemoryKvStore()
      ..data[SessionController.onboardedKey] = '0'
      ..data[SessionController.demoKey] = '1';
    final c = await _controllers(
      kv,
      session: SessionController(demo: true, store: kv),
    );
    expect(c.read(tourProgressProvider).tourSeen, isFalse);
    expect(kv.data['tour.seen'], isNull);
    expect(c.read(nudgeProvider.notifier).peek(), isNull);
  });

  test('back in the demo from sign-in: the tour stays marked, but Home cards '
      'wait for the person\'s own money', () async {
    final kv = MemoryKvStore()..data['tour.seen'] = '1';
    final c = await _controllers(
      kv,
      session: SessionController(demo: true, store: kv),
    );
    expect(c.read(tourProgressProvider).tourSeen, isTrue);
    expect(c.read(nudgeProvider.notifier).peek(), isNull);
  });

  testWidgets(
    'nothing replays for an install that already saw the walkthrough and tips',
    (tester) async {
      final kv = MemoryKvStore()
        ..data['tour.seen'] = '1'
        ..data['coach.seen.home'] = '1'
        ..data['tips.seen.home'] = '1';
      final app = await launchApp(tester, data: QaData.empty, tourKv: kv);
      await qaGuard(app, () async {
        await app.settle(20);
        expect(find.byKey(const Key('coach_card')), findsNothing);
        expect(find.byKey(const Key('tab_tip')), findsNothing);
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    },
  );

  testWidgets('back in the demo, no walkthrough runs on sample money', (
    tester,
  ) async {
    final kv = MemoryKvStore()..data['tour.seen'] = '1';
    final session = SessionController(
      demo: true,
      requireSignIn: false,
      store: kv,
    );
    final app = await launchApp(
      tester,
      data: QaData.empty,
      session: session,
      demo: _demo,
      tourKv: kv,
    );
    await qaGuard(app, () async {
      await app.settle(20);
      expect(find.byKey(const Key('coach_card')), findsNothing);
      expect(kv.data['coach.seen.home'], isNull, reason: 'not used up');
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });
}
