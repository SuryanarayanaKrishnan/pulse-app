import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/demo_wealth.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/local/holding_store.dart';
import 'package:pulse/data/local/insurance_store.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/coach/coach_progress.dart';
import 'package:pulse/features/tour/tour_progress.dart';
import 'package:pulse/features/tour/wealth_intro.dart';
import 'package:pulse/features/wealth/vehicle_providers.dart';

/// Every tip and walkthrough already seen: someone who has used the app and
/// now updates.
MemoryKvStore _upgrader() {
  final kv = MemoryKvStore()..data['tour.seen'] = '1';
  for (final t in TipTab.values) {
    kv.data['tips.seen.${t.key}'] = '1';
  }
  for (final s in CoachScreen.values) {
    kv.data['coach.seen.${s.key}'] = '1';
  }
  return kv;
}

final _t0 = DateTime.utc(2026, 12, 22, 6);

/// One app launch: a fresh provider scope over the same storage, with the
/// card where Wealth puts it. Returns the scope's container.
Future<ProviderContainer> _launch(
  WidgetTester tester, {
  required MemoryKvStore kv,
  required DateTime at,
  HoldingStore? holdings,
  InsuranceStore? insurance,
  bool demo = false,
  bool dark = false,
  double textScale = 1,
  Size size = const Size(390, 844),
}) async {
  PulseTheme.useGoogleFonts = false;
  AppClock.source = () => at;
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  // A new launch: nothing carried over from the last scope.
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        tourKvProvider.overrideWithValue(kv),
        repositoryProvider.overrideWithValue(
          MockPulseRepository(latency: Duration.zero),
        ),
        analyticsProvider.overrideWithValue(NoopAnalytics()),
        holdingStoreProvider.overrideWithValue(
          holdings ?? MemoryHoldingStore(),
        ),
        insuranceStoreProvider.overrideWithValue(
          insurance ?? MemoryInsuranceStore(),
        ),
        sessionProvider.overrideWith(
          (ref) => SessionController(
            onboarded: true,
            signedIn: true,
            connected: true,
            demo: demo,
          ),
        ),
      ],
      child: MaterialApp(
        theme: dark ? PulseTheme.dark : PulseTheme.light,
        home: const Scaffold(body: SafeArea(child: _WealthTop())),
      ),
    ),
  );
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  return ProviderScope.containerOf(tester.element(find.byType(_WealthTop)));
}

/// Stands in for the top of the Wealth tab.
class _WealthTop extends StatelessWidget {
  const _WealthTop();
  @override
  Widget build(BuildContext context) => ListView(
    children: const [
      Text('Wealth'),
      WealthIntroMoment(),
      SizedBox(height: 400),
    ],
  );
}

final _card = find.byKey(const Key('wealth_intro'));

int _shows(MemoryKvStore kv) {
  final raw = kv.data[WealthIntroController.key];
  if (raw == null) return 0;
  return int.parse(RegExp(r'"n":(\d+)').firstMatch(raw)!.group(1)!);
}

ManualHolding _car() => ManualHolding(
  id: 'car1',
  kind: VehicleMeta.kind,
  name: 'Test car',
  valueMinor: 5000000,
  meta: const VehicleMeta(
    purchasePriceMinor: 6000000,
    purchasedOn: CalDate(2025, 1, 10),
  ).toJson(),
);

void main() {
  final prevClock = AppClock.source;
  tearDown(() => AppClock.source = prevClock);

  group('when the card is due (pure rule)', () {
    const day = 24 * 3600 * 1000;
    final now = _t0.millisecondsSinceEpoch;
    test('first time: yes, unless they already have one', () {
      expect(
        wealthIntroDue(
          shows: 0,
          lastShownMs: null,
          hasNewKinds: false,
          nowMs: now,
        ),
        isTrue,
      );
      expect(
        wealthIntroDue(
          shows: 0,
          lastShownMs: null,
          hasNewKinds: true,
          nowMs: now,
        ),
        isFalse,
      );
    });
    test('second time: only 30 days on, and only with none added', () {
      bool due(int days, {bool has = false}) => wealthIntroDue(
        shows: 1,
        lastShownMs: now,
        hasNewKinds: has,
        nowMs: now + days * day,
      );
      expect(due(1), isFalse);
      expect(due(29), isFalse);
      expect(due(30), isTrue);
      expect(due(90), isTrue);
      expect(due(30, has: true), isFalse);
      // A record with no date never brings it back.
      expect(
        wealthIntroDue(
          shows: 1,
          lastShownMs: null,
          hasNewKinds: false,
          nowMs: now,
        ),
        isFalse,
      );
    });
    test('third time: never', () {
      for (final days in [30, 60, 365, 3650]) {
        expect(
          wealthIntroDue(
            shows: 2,
            lastShownMs: now,
            hasNewKinds: false,
            nowMs: now + days * day,
          ),
          isFalse,
        );
      }
    });
  });

  testWidgets(
    'shows once, again once after 30 days with nothing added, then never',
    (tester) async {
      final kv = _upgrader();

      await _launch(tester, kv: kv, at: _t0);
      expect(_card, findsOneWidget, reason: 'first Wealth visit after update');
      expect(find.text(WealthIntroCopy.title), findsOneWidget);
      expect(_shows(kv), 1);

      // The same day and the next: not again.
      await _launch(tester, kv: kv, at: _t0.add(const Duration(hours: 3)));
      expect(_card, findsNothing);
      await _launch(tester, kv: kv, at: _t0.add(const Duration(days: 29)));
      expect(_card, findsNothing, reason: 'not before 30 days');
      expect(_shows(kv), 1);

      // 30 days on, still none of the new kinds: once more.
      await _launch(tester, kv: kv, at: _t0.add(const Duration(days: 31)));
      expect(_card, findsOneWidget, reason: 'the one reminder');
      expect(_shows(kv), 2);

      // Never again, however long it has been.
      for (final days in [32, 62, 400]) {
        await _launch(
          tester,
          kv: kv,
          at: _t0.add(Duration(days: days)),
        );
        expect(_card, findsNothing, reason: 'day $days');
      }
      expect(_shows(kv), 2);
    },
  );

  testWidgets('does not come back after 30 days when something was added', (
    tester,
  ) async {
    final kv = _upgrader();
    final holdings = MemoryHoldingStore();
    await _launch(tester, kv: kv, at: _t0, holdings: holdings);
    expect(_card, findsOneWidget);

    await holdings.saveHolding(_car());
    await _launch(
      tester,
      kv: kv,
      at: _t0.add(const Duration(days: 31)),
      holdings: holdings,
    );
    expect(_card, findsNothing, reason: 'they have a car now');
    expect(_shows(kv), 1, reason: 'not counted as shown');
  });

  testWidgets('a policy alone also counts as having one', (tester) async {
    final kv = _upgrader();
    final insurance = MemoryInsuranceStore();
    await insurance.savePolicy(
      const InsurancePolicy(id: 'p1', kind: PolicyKind.travel, insurer: 'Test'),
    );
    await _launch(tester, kv: kv, at: _t0, insurance: insurance);
    expect(_card, findsNothing);
  });

  testWidgets('goes away once one is added while it shows', (tester) async {
    final kv = _upgrader();
    final holdings = MemoryHoldingStore();
    final c = await _launch(tester, kv: kv, at: _t0, holdings: holdings);
    expect(_card, findsOneWidget);
    await holdings.saveHolding(_car());
    // What the car screen does after a save.
    c.invalidate(vehiclesProvider);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(_card, findsNothing);
  });

  testWidgets('Not now hides it for good this time; it is still counted', (
    tester,
  ) async {
    final kv = _upgrader();
    await _launch(tester, kv: kv, at: _t0);
    await tester.tap(find.byKey(const Key('wealth_intro_dismiss')));
    await tester.pump();
    expect(_card, findsNothing);
    expect(_shows(kv), 1);
    await _launch(tester, kv: kv, at: _t0.add(const Duration(minutes: 5)));
    expect(_card, findsNothing);
  });

  testWidgets('Add opens Add to Wealth with the new kinds in it', (
    tester,
  ) async {
    final kv = _upgrader();
    await _launch(tester, kv: kv, at: _t0);
    await tester.tap(find.byKey(const Key('wealth_intro_add')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(find.text('Add to Wealth'), findsOneWidget);
    for (final k in ['vehicle', 'deposit', 'bond', 'retirement', 'policy']) {
      expect(
        find.byKey(Key('wealth-add-$k'), skipOffstage: false),
        findsOneWidget,
        reason: k,
      );
    }
    expect(_card, findsNothing, reason: 'the card has done its job');
  });

  testWidgets('waits for the Wealth tip and walkthrough; never on demo data', (
    tester,
  ) async {
    // A new install: the Wealth tip has not shown yet. No card this visit,
    // and it is not used up.
    final fresh = _upgrader()..data.remove('tips.seen.wealth');
    await _launch(tester, kv: fresh, at: _t0);
    expect(_card, findsNothing);
    expect(_shows(fresh), 0);
    final noCoach = _upgrader()..data.remove('coach.seen.wealth');
    await _launch(tester, kv: noCoach, at: _t0);
    expect(_card, findsNothing);
    expect(_shows(noCoach), 0);
    // Next visit, with the tip seen: the card.
    fresh.data['tips.seen.wealth'] = '1';
    await _launch(tester, kv: fresh, at: _t0.add(const Duration(days: 1)));
    expect(_card, findsOneWidget);

    final demoKv = _upgrader();
    await _launch(tester, kv: demoKv, at: _t0, demo: true);
    expect(_card, findsNothing);
    expect(_shows(demoKv), 0, reason: 'kept for their own money');
    // Also not in the demo, which has every kind.
    final today = toDubaiDate(_t0);
    await _launch(
      tester,
      kv: _upgrader(),
      at: _t0,
      holdings: demoHoldingStore(today),
      insurance: demoInsuranceStore(today),
    );
    expect(_card, findsNothing);
  });

  testWidgets('storage that cannot be read shows nothing', (tester) async {
    await _launch(tester, kv: _BrokenKv(), at: _t0);
    expect(_card, findsNothing);
  });

  for (final dark in [false, true]) {
    testWidgets(
      'fits at 2x text on a small phone (${dark ? 'dark' : 'light'})',
      (tester) async {
        await _launch(
          tester,
          kv: _upgrader(),
          at: _t0,
          dark: dark,
          textScale: 2,
          size: const Size(320, 640),
        );
        expect(_card, findsOneWidget);
        expect(tester.takeException(), isNull);
        // Title, body and both buttons are all on the card, nothing cut.
        expect(find.text(WealthIntroCopy.title), findsOneWidget);
        expect(find.text(WealthIntroCopy.body), findsOneWidget);
        final add = tester.getRect(find.byKey(const Key('wealth_intro_add')));
        final card = tester.getRect(_card);
        expect(card.contains(add.bottomRight - const Offset(1, 1)), isTrue);
        expect(add.height, greaterThanOrEqualTo(44));
      },
    );
  }

  test('no dashes in the card words', () {
    for (final s in [
      WealthIntroCopy.title,
      WealthIntroCopy.body,
      WealthIntroCopy.add,
      WealthIntroCopy.dismiss,
    ]) {
      expect(s.contains(RegExp('[-–—]')), isFalse, reason: s);
    }
  });
}

class _BrokenKv extends MemoryKvStore {
  @override
  Future<String?> read(String key) async => throw StateError('no storage');
}
