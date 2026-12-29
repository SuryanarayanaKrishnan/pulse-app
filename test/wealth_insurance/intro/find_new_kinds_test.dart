import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/core/vault/vault_models.dart';
import 'package:pulse/data/demo_wealth.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/local/insurance_store.dart';
import 'package:pulse/data/local/vault_store.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/coach/coach_progress.dart';
import 'package:pulse/features/discover/feature_catalog.dart';
import 'package:pulse/features/discover/feature_news.dart';
import 'package:pulse/features/insurance/claims_screen.dart';
import 'package:pulse/features/insurance/insurance_screen.dart';
import 'package:pulse/features/tour/tour_progress.dart';
import 'package:pulse/features/wealth/bond_screens.dart';
import 'package:pulse/features/wealth/deposit_screens.dart';
import 'package:pulse/features/wealth/gratuity_screens.dart';
import 'package:pulse/features/wealth/retirement_screens.dart';
import 'package:pulse/features/wealth/vehicle_screens.dart';

MemoryKvStore _seenAll() {
  final kv = MemoryKvStore()
    ..data['tour.seen'] = '1'
    // Updated from the tester build: what came after it is New.
    ..data[FeatureNewsKeys.newSince] = '$testerBuildRelease'
    ..data[FeatureNewsKeys.lastReleaseSeen] = '$currentFeatureRelease';
  for (final t in TipTab.values) {
    kv.data['tips.seen.${t.key}'] = '1';
  }
  for (final s in CoachScreen.values) {
    kv.data['coach.seen.${s.key}'] = '1';
  }
  return kv;
}

final _now = DateTime.utc(2026, 12, 22, 6);

Future<void> _pump(
  WidgetTester tester,
  String location, {
  InsuranceStore? insurance,
  MemoryVaultStore? vault,
  double textScale = 1,
  bool dark = false,
  Size size = const Size(390, 844),
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  tester.platformDispatcher.platformBrightnessTestValue = dark
      ? Brightness.dark
      : Brightness.light;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tourKvProvider.overrideWithValue(_seenAll()),
        repositoryProvider.overrideWithValue(
          MockPulseRepository(latency: Duration.zero),
        ),
        analyticsProvider.overrideWithValue(NoopAnalytics()),
        insuranceStoreProvider.overrideWithValue(
          insurance ?? MemoryInsuranceStore(),
        ),
        vaultStoreProvider.overrideWithValue(vault ?? MemoryVaultStore()),
        sessionProvider.overrideWith(
          (ref) => SessionController(
            onboarded: true,
            signedIn: true,
            connected: true,
          ),
        ),
      ],
      child: PulseApp(initialLocation: location),
    ),
  );
  await _settle(tester, 20);
}

Future<void> _settle(WidgetTester tester, [int n = 10]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

/// Opens Search from Home, types [query] and taps the feature [id].
Future<void> _openFeature(WidgetTester tester, String id, String query) async {
  await tester.tap(find.byKey(const Key('open_search')));
  await _settle(tester);
  await tester.enterText(find.byKey(const Key('features-search')), query);
  await tester.pump(const Duration(milliseconds: 100));
  final row = find.byKey(Key('feature-$id'));
  expect(row, findsOneWidget, reason: '"$query" finds $id');
  expect(
    find.byKey(Key('new-$id')),
    findsOneWidget,
    reason: '$id is marked New',
  );
  await tester.ensureVisible(row);
  await tester.tap(row);
  await _settle(tester);
  expect(find.byKey(const Key('features-search')), findsNothing);
}

void main() {
  final prevClock = AppClock.source;
  setUp(() => AppClock.source = () => _now);
  tearDown(() => AppClock.source = prevClock);

  test('Search lists every new kind under Wealth, in plain words', () {
    const ids = [
      'cars',
      'deposits',
      'bonds',
      'retirement',
      'gratuity',
      'insurance',
      'claims',
    ];
    for (final id in ids) {
      final f = featureById(id);
      expect(f.group, 'Wealth', reason: id);
      expect(f.addedIn, greaterThan(testerBuildRelease), reason: id);
      for (final s in [f.title, f.subtitle]) {
        expect(s.contains(RegExp('[-–—]')), isFalse, reason: s);
      }
    }
    PulseFeature? first(String q) =>
        pulseFeatures.where((f) => f.matches(q)).firstOrNull;
    expect(first('ppf')?.id, 'retirement');
    expect(first('fd')?.id, 'deposits');
    expect(first('sukuk')?.id, 'bonds');
    expect(first('end of service')?.id, 'gratuity');
    expect(first('depreciation')?.id, 'cars');
    expect(first('claim')?.id, 'claims');
    expect(
      pulseFeatures.map((f) => f.id).toSet(),
      hasLength(pulseFeatures.length),
    );
  });

  final screens = <(String, String, Finder)>[
    ('cars', 'cars and vehicles', find.byType(VehicleSection)),
    ('deposits', 'fixed deposits', find.byType(DepositSection)),
    ('bonds', 'sukuk', find.byType(BondSection)),
    ('retirement', 'ppf', find.byType(RetirementSection)),
    ('gratuity', 'gratuity', find.byType(GratuityCard)),
    ('insurance', 'renewal reminders', find.byType(InsuranceScreen)),
  ];
  for (final (id, query, screen) in screens) {
    testWidgets('Search > $id opens its own screen', (tester) async {
      await _pump(tester, '/home');
      await _openFeature(tester, id, query);
      expect(screen, findsOneWidget, reason: '$id opened');
      expect(tester.takeException(), isNull);
    });
  }

  group('Search > Insurance claims', () {
    testWidgets('no policy yet: Insurance, to add one first', (tester) async {
      await _pump(tester, '/home');
      await _openFeature(tester, 'claims', 'claim');
      expect(find.byType(InsuranceScreen), findsOneWidget);
      expect(find.byType(ClaimsScreen), findsNothing);
    });

    testWidgets('one policy: straight to its claims', (tester) async {
      final store = MemoryInsuranceStore();
      await store.savePolicy(
        const InsurancePolicy(
          id: 'only',
          kind: PolicyKind.health,
          insurer: 'Test Health',
        ),
      );
      await _pump(tester, '/home', insurance: store);
      await _openFeature(tester, 'claims', 'claim');
      final shown = tester.widget<ClaimsScreen>(find.byType(ClaimsScreen));
      expect(shown.policyId, 'only');
    });

    for (final dark in [false, true]) {
      testWidgets('two policies: pick one, health first, at 2x text '
          '(${dark ? 'dark' : 'light'})', (tester) async {
        final today = toDubaiDate(_now);
        await _pump(
          tester,
          '/home',
          insurance: demoInsuranceStore(today),
          textScale: 2,
          dark: dark,
          size: const Size(320, 640),
        );
        await _openFeature(tester, 'claims', 'claim');
        expect(find.text('Which policy is the claim for?'), findsOneWidget);
        final health = find.byKey(
          const Key('claims-pick-${DemoWealthIds.health}'),
        );
        final motor = find.byKey(
          const Key('claims-pick-${DemoWealthIds.motor}'),
        );
        expect(health, findsOneWidget);
        expect(motor, findsOneWidget);
        expect(
          tester.getTopLeft(health).dy,
          lessThan(tester.getTopLeft(motor).dy),
          reason: 'health first',
        );
        expect(tester.takeException(), isNull);
        await tester.tap(health);
        await _settle(tester);
        final shown = tester.widget<ClaimsScreen>(find.byType(ClaimsScreen));
        expect(shown.policyId, DemoWealthIds.health);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Family vault > Insurance links to the policies', () {
    VaultEntry entry(String id, VaultType type) => VaultEntry(
      id: id,
      type: type,
      institution: 'Test insurer',
      title: 'Term life',
      whereToFind: 'Top drawer',
      createdAt: _now,
      updatedAt: _now,
    );

    for (final dark in [false, true]) {
      testWidgets('the link opens Insurance (2x text, '
          '${dark ? 'dark' : 'light'})', (tester) async {
        await _pump(
          tester,
          '/legacy',
          vault: MemoryVaultStore(
            entries: [
              entry('v1', VaultType.insurance),
              entry('v2', VaultType.bank),
            ],
          ),
          // Someone with insurance in the vault usually has a policy in the
          // tracker too; the empty tracker at 2x is its own test below.
          insurance: demoInsuranceStore(toDubaiDate(_now)),
          textScale: 2,
          dark: dark,
          size: const Size(320, 640),
        );
        final link = find.byKey(const Key('vault_insurance_tracker'));
        await tester.scrollUntilVisible(
          link,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(link, findsOneWidget);
        expect(find.text('Your policies'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(link);
        await tester.pump();
        await tester.tap(
          find.descendant(of: link, matching: find.text('Your policies')),
        );
        await _settle(tester);
        expect(find.byType(InsuranceScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
      'the empty insurance tracker fits at 2x text on a small phone',
      (tester) async {
        await _pump(
          tester,
          '/insurance',
          textScale: 2,
          size: const Size(320, 640),
        );
        expect(find.byType(InsuranceScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('no insurance in the vault: no link', (tester) async {
      await _pump(
        tester,
        '/legacy',
        vault: MemoryVaultStore(entries: [entry('v2', VaultType.bank)]),
      );
      expect(find.byKey(const Key('vault_insurance_tracker')), findsNothing);
    });
  });
}
