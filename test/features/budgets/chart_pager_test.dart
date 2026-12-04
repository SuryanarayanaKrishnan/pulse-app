import 'package:flutter/widgets.dart';
import 'package:flutter/semantics.dart' show AccessibilityFeatures;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/budgets/budget_chart_pager.dart';
import 'package:pulse/features/coach/coach_progress.dart';
import 'package:pulse/features/tour/tour_progress.dart';

MemoryKvStore _kv([Map<String, String> extra = const {}]) {
  final kv = MemoryKvStore()..data['tour.seen'] = '1';
  for (final s in CoachScreen.values) {
    kv.data['coach.seen.${s.key}'] = '1';
  }
  kv.data.addAll(extra);
  return kv;
}

Future<void> _pump(
  WidgetTester tester, {
  MemoryKvStore? kv,
  Size size = const Size(390, 844),
  double dpr = 3,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  bool reduceMotion = false,
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = size * dpr;
  tester.view.devicePixelRatio = dpr;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  if (reduceMotion) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
  }
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tourKvProvider.overrideWithValue(kv ?? _kv()),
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
      ],
      child: const PulseApp(initialLocation: '/budget'),
    ),
  );
  for (var i = 0; i < 25; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

class FakeAccessibilityFeatures implements AccessibilityFeatures {
  const FakeAccessibilityFeatures({this.disableAnimations = false});
  @override
  final bool disableAnimations;
  @override
  bool get accessibleNavigation => false;
  @override
  bool get boldText => false;
  @override
  bool get highContrast => false;
  @override
  bool get invertColors => false;
  @override
  bool get onOffSwitchLabels => false;
  @override
  bool get reduceMotion => disableAnimations;
  @override
  dynamic noSuchMethod(Invocation i) => false;
}

Future<void> _pumpMs(WidgetTester tester, [int ms = 600]) async {
  for (var t = 0; t < ms + 200; t += 100) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

String _title(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('chart_title'))).data!;

/// Opens Charts from the Budget tab.
Future<void> _openMore(WidgetTester tester) async {
  final more = find.byKey(const Key('more_charts'));
  await Scrollable.ensureVisible(tester.element(more), alignment: 0.4);
  await _pumpMs(tester);
  await tester.tap(more);
  await _pumpMs(tester, 900);
}

/// Scrolls Charts to one chart's section.
Future<void> _section(WidgetTester tester, String key) async {
  final f = find.byKey(Key('chart_section_$key'));
  await tester.scrollUntilVisible(
    f,
    300,
    scrollable: find
        .descendant(
          of: find.byKey(const Key('budget_charts')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await _pumpMs(tester);
}

void main() {
  testWidgets('key numbers sit above one chart, with a labelled way to more', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.byKey(const Key('budget_key_numbers')), findsOneWidget);
    expect(find.byKey(const Key('chart_pager')), findsOneWidget);
    final numbers = tester.getTopLeft(
      find.byKey(const Key('budget_key_numbers')),
    );
    final pager = tester.getTopLeft(find.byKey(const Key('chart_pager')));
    expect(numbers.dy, lessThan(pager.dy));
    expect(_title(tester), 'Spend by category');
    expect(find.byKey(const Key('category_donut')), findsOneWidget);
    // No swiping, no dots: the rest are named on one link.
    expect(find.byKey(const Key('chart_pages')), findsNothing);
    expect(find.text('More charts: trend, flow, forecast'), findsOneWidget);
    expect(find.byKey(const Key('sankey_section')), findsNothing);
  });

  testWidgets('More charts lists every other chart by name', (tester) async {
    await _pump(tester);
    await _openMore(tester);
    expect(find.byKey(const Key('budget_charts')), findsOneWidget);
    expect(find.text('Charts'), findsOneWidget);
    await _section(tester, 'trend');
    expect(find.text('Month trend'), findsOneWidget);
    await _section(tester, 'flow');
    expect(find.byKey(const Key('sankey_section')), findsOneWidget);
    await _section(tester, 'forecast');
    expect(find.textContaining('Projected on'), findsOneWidget);
  });

  testWidgets('tapping a category row picks it out in the centre', (
    tester,
  ) async {
    await _pump(tester);
    final centre = find.byKey(const Key('donut_centre_label'));
    expect(tester.widget<Text>(centre).data, 'Spent');
    final row = find.byKey(const ValueKey('donut_row_0'));
    await Scrollable.ensureVisible(tester.element(row), alignment: 0.4);
    await _pumpMs(tester);
    await tester.tap(row);
    await _pumpMs(tester);
    expect(tester.widget<Text>(centre).data, isNot('Spent'));
    expect(find.byKey(const Key('donut_see_payments')), findsOneWidget);
    // Tapping it again clears the choice.
    await tester.tap(row);
    await _pumpMs(tester);
    expect(tester.widget<Text>(centre).data, 'Spent');
    expect(find.byKey(const Key('donut_see_payments')), findsNothing);
  });

  testWidgets('the pace chart says how this month compares', (tester) async {
    AppClock.source = () => DateTime(2026, 11, 12, 10);
    addTearDown(() => AppClock.source = DateTime.now);
    await _pump(tester);
    await _openMore(tester);
    await _section(tester, 'pace');
    expect(find.byKey(const Key('pace_headline')), findsOneWidget);
    expect(find.byKey(const Key('pace_chart')), findsOneWidget);
  });

  testWidgets('on the first day of a month the pace chart explains itself', (
    tester,
  ) async {
    AppClock.source = () => DateTime(2026, 12, 1, 10);
    addTearDown(() => AppClock.source = DateTime.now);
    await _pump(tester);
    await _openMore(tester);
    await _section(tester, 'pace');
    expect(find.textContaining('from the second day'), findsOneWidget);
    expect(find.byKey(const Key('pace_chart')), findsNothing);
  });

  testWidgets('flex vs fixed shows the three groups', (tester) async {
    await _pump(tester);
    await _openMore(tester);
    await _section(tester, 'flex');
    expect(find.byKey(const Key('flex_vs_fixed')), findsOneWidget);
    expect(find.text('Fixed'), findsWidgets);
    expect(find.text('Flexible'), findsWidgets);
  });

  for (final dark in [false, true]) {
    testWidgets(
      'every chart fits 360px at text scale 1.5 (${dark ? 'dark' : 'light'})',
      (tester) async {
        await _pump(
          tester,
          size: const Size(360, 640),
          dpr: 2,
          textScale: 1.5,
          brightness: dark ? Brightness.dark : Brightness.light,
        );
        expect(tester.takeException(), isNull);
        await _openMore(tester);
        expect(tester.takeException(), isNull);
        for (final c in BudgetChart.values) {
          if (c == BudgetChart.category) continue;
          await _section(tester, c.key);
          expect(tester.takeException(), isNull, reason: c.key);
        }
      },
    );
  }
}
