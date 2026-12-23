import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/coach/coach_progress.dart';
import 'package:pulse/features/discover/feature_catalog.dart';
import 'package:pulse/features/discover/widget_how_to_sheet.dart';
import 'package:pulse/features/home/dashboard/dashboard_controller.dart';
import 'package:pulse/features/tour/tour_progress.dart';
import 'package:pulse/features/voice/voice_recognizer.dart';

/// #669: features Search could not find, by the words people would type.
List<String> _found(String q) =>
    pulseFeatures.where((f) => f.matches(q)).map((f) => f.id).toList();

MemoryKvStore _seenAll() {
  final kv = MemoryKvStore()..data['tour.seen'] = '1';
  for (final t in TipTab.values) {
    kv.data['tips.seen.${t.key}'] = '1';
  }
  for (final s in CoachScreen.values) {
    kv.data['coach.seen.${s.key}'] = '1';
  }
  return kv;
}

Future<void> _pump(
  WidgetTester tester, {
  double textScale = 1,
  bool dark = false,
  List<Override> overrides = const [],
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(390, 844) * 3;
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  tester.platformDispatcher.platformBrightnessTestValue = dark
      ? Brightness.dark
      : Brightness.light;
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearAllTestValues();
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tourKvProvider.overrideWithValue(_seenAll()),
        repositoryProvider.overrideWithValue(
          MockPulseRepository(latency: Duration.zero),
        ),
        analyticsProvider.overrideWithValue(NoopAnalytics()),
        sessionProvider.overrideWith(
          (ref) => SessionController(
            onboarded: true,
            signedIn: true,
            connected: true,
          ),
        ),
        ...overrides,
      ],
      child: const PulseApp(initialLocation: '/home'),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester, [int n = 12]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

/// Opens Search, types [q] and taps the entry [id].
Future<void> _searchAndOpen(WidgetTester tester, String q, String id) async {
  await tester.tap(find.byKey(const Key('open_search')));
  await _settle(tester);
  await tester.enterText(find.byKey(const Key('features-search')), q);
  await _settle(tester);
  final row = find.byKey(Key('feature-$id'));
  await tester.ensureVisible(row);
  await tester.pump();
  await tester.tap(row);
  await _settle(tester);
  expect(find.byKey(const Key('features-search')), findsNothing);
}

void main() {
  test('the words in the issue find what they name', () {
    const cases = {
      'voice': 'say-it',
      'say it': 'say-it',
      'speak': 'say-it',
      'receipt': 'scan-receipt',
      'widget': 'home-widget',
      'lock screen': 'home-widget',
      'lock': 'app-lock',
      'face id': 'app-lock',
      'fingerprint': 'app-lock',
      'two phones': 'sync',
      'sync': 'sync',
      'build my budget': 'budget-build',
      'create budget': 'budget-build',
      'import': 'budget-import',
      'excel': 'export',
      'export': 'export',
      'csv': 'export-csv',
      'credit': 'credit',
      'credit score': 'credit',
      'utilisation': 'credit',
      'customise': 'customise-home',
      'customize': 'customise-home',
      'add to home': 'customise-home',
      'cash flow': 'cash-flow',
      'gold': 'wealth-gold',
      'jewellery': 'wealth-gold',
      'mutual funds': 'wealth-funds',
      'sip': 'wealth-funds',
      'property': 'wealth-property',
      'real estate': 'wealth-property',
      'documents': 'wealth-papers',
      'loan': 'wealth-loans',
      'mortgage': 'wealth-loans',
      'stocks': 'wealth-stocks',
      'fixed deposit': 'wealth-deposits',
      'budget month': 'budget-month',
      'pay cycle': 'budget-month',
      'rollover': 'budget-plan',
      'learning': 'learning-preview',
      'what would be shared': 'learning-preview',
      'set up': 'setup',
    };
    for (final e in cases.entries) {
      expect(_found(e.key), contains(e.value), reason: '"${e.key}"');
    }
  });

  test('sheet features name the sheet they open', () {
    expect(featureById('say-it').action, FeatureAction.voice);
    expect(featureById('scan-receipt').action, FeatureAction.scanReceipt);
    expect(featureById('home-widget').action, FeatureAction.homeWidget);
    expect(featureById('customise-home').action, FeatureAction.customiseHome);
    expect(featureById('export').action, FeatureAction.exportExcel);
    expect(featureById('export-csv').action, FeatureAction.exportCsv);
  });

  testWidgets('Say it opens voice logging', (tester) async {
    final mic = FakeVoiceRecognizer();
    await _pump(
      tester,
      overrides: [voiceRecognizerProvider.overrideWithValue(mic)],
    );
    await _searchAndOpen(tester, 'voice', 'say-it');
    expect(mic.listens, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Scan a receipt opens the receipt scanner', (tester) async {
    await _pump(tester);
    await _searchAndOpen(tester, 'receipt', 'scan-receipt');
    expect(find.text('Scan a receipt'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Credit opens Cards on the Credit switch', (tester) async {
    await _pump(tester);
    // Cards already open on Wallet: the link switches it.
    await tester.tap(find.text('Cards').last);
    await _settle(tester);
    expect(find.text('Your cards'), findsOneWidget);
    await _searchAndOpen(tester, 'credit score', 'credit');
    expect(find.text('Minimum'), findsOneWidget);
    expect(find.text('Utilisation'), findsWidgets);
    // The wallet list is on the Wallet switch, not here.
    expect(find.text('Your cards'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Credit from Home opens Cards straight on Credit', (
    tester,
  ) async {
    await _pump(tester);
    await _searchAndOpen(tester, 'credit', 'credit');
    expect(find.text('Minimum'), findsOneWidget);
    expect(find.text('Your cards'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Customise Home goes Home with the editor open', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('Cards').last);
    await _settle(tester);
    await _searchAndOpen(tester, 'customise', 'customise-home');
    final c = ProviderScope.containerOf(tester.element(find.byType(PulseApp)));
    expect(c.read(dashboardProvider).editing, isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final (scale, dark) in [(1.0, false), (2.0, true)]) {
    testWidgets('the widget how-to opens and reads at text ${scale}x '
        '(${dark ? 'dark' : 'light'})', (tester) async {
      await _pump(tester, textScale: scale, dark: dark);
      await _searchAndOpen(tester, 'widget', 'home-widget');
      expect(find.byType(WidgetHowToSheet), findsOneWidget);
      expect(find.text('Add the Pulse widget'), findsOneWidget);
      expect(find.textContaining('Widgets'), findsWidgets);
      expect(tester.takeException(), isNull);
      final done = find.byKey(const Key('widget_how_to_done'));
      await tester.ensureVisible(done);
      await tester.pump();
      expect(tester.getSize(done).height, greaterThanOrEqualTo(48));
      await tester.tap(done);
      await _settle(tester);
      expect(find.byType(WidgetHowToSheet), findsNothing);
    });
  }

  testWidgets('the widget how-to gives iPhone steps on iOS', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await _pump(tester);
    await _searchAndOpen(tester, 'widget', 'home-widget');
    expect(find.textContaining('Add Widget'), findsWidgets);
    expect(find.textContaining('Lock Screen'), findsWidgets);
    debugDefaultTargetPlatformOverride = null;
  });
}
