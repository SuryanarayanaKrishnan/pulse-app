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
  String location = '/budget',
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
      child: PulseApp(initialLocation: location),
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

/// Taps a chart's chip on the Budget tab.
Future<void> _pick(WidgetTester tester, String key) async {
  final chip = find.byKey(Key('chart-chip-$key'));
  await Scrollable.ensureVisible(tester.element(chip), alignment: 0.4);
  await _pumpMs(tester);
  await tester.tap(chip);
  await _pumpMs(tester, 900);
}

void main() {
  testWidgets(
    'charts sit on the tab under the summary, a named chip per view',
    (tester) async {
      await _pump(tester);
      final summary = tester.getTopLeft(
        find.byKey(const Key('budget_summary')),
      );
      final pager = tester.getTopLeft(find.byKey(const Key('chart_pager')));
      expect(summary.dy, lessThan(pager.dy));
      expect(find.byKey(const Key('chart-chip-flex')), findsNothing);
      expect(_title(tester), 'Spend by category');
      expect(find.byKey(const Key('category_donut')), findsOneWidget);
      for (final c in BudgetChart.values) {
        expect(find.byKey(Key('chart-chip-${c.key}')), findsOneWidget);
      }
      // No swiping and no dots.
      expect(find.byKey(const Key('chart_pages')), findsNothing);
      expect(find.byKey(const Key('more_charts')), findsNothing);
    },
  );

  // #440: the five chips wrapped onto two rows; they now sit in one
  // horizontally scrolling row, like the Reports span pills.
  testWidgets('chart chips sit in one scrolling row, never wrap', (
    tester,
  ) async {
    await _pump(tester, size: const Size(360, 640), dpr: 2, textScale: 1.5);
    final chips = find.byKey(const Key('chart_chips'));
    await Scrollable.ensureVisible(tester.element(chips), alignment: 0.4);
    await _pumpMs(tester);
    final scroll = tester.widget<SingleChildScrollView>(
      find.ancestor(of: chips, matching: find.byType(SingleChildScrollView)),
    );
    expect(scroll.scrollDirection, Axis.horizontal);
    // Every chip shares one row: same centre line, left to right in order.
    final centres = [
      for (final c in BudgetChart.values)
        tester.getCenter(find.byKey(Key('chart-chip-${c.key}'))),
    ];
    for (final centre in centres.skip(1)) {
      expect(centre.dy, closeTo(centres.first.dy, 0.5));
    }
    for (var i = 1; i < centres.length; i++) {
      expect(centres[i].dx, greaterThan(centres[i - 1].dx));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a chip switches the chart in place and is remembered', (
    tester,
  ) async {
    final kv = _kv();
    await _pump(tester, kv: kv);
    await _pick(tester, 'flow');
    expect(_title(tester), 'Where the money flows');
    expect(find.byKey(const Key('sankey_section')), findsOneWidget);
    expect(find.byKey(const Key('category_donut')), findsNothing);
    expect(kv.data[budgetChartPageKey], 'flow');
    await _pick(tester, 'trend');
    expect(_title(tester), 'Month trend');
  });

  testWidgets('reopens on the chart that was picked last', (tester) async {
    await _pump(tester, kv: _kv({budgetChartPageKey: 'forecast'}));
    expect(_title(tester), 'Cash-flow forecast');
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
    await tester.tap(row);
    await _pumpMs(tester);
    expect(tester.widget<Text>(centre).data, 'Spent');
    expect(find.byKey(const Key('donut_see_payments')), findsNothing);
  });

  testWidgets('the pace chart says how this month compares', (tester) async {
    AppClock.source = () => DateTime(2026, 11, 12, 10);
    addTearDown(() => AppClock.source = DateTime.now);
    await _pump(tester, kv: _kv({budgetChartPageKey: 'pace'}));
    expect(_title(tester), 'Pace through the month');
    expect(find.byKey(const Key('pace_headline')), findsOneWidget);
    expect(find.byKey(const Key('pace_chart')), findsOneWidget);
  });

  testWidgets('on the first day of a month the pace chart explains itself', (
    tester,
  ) async {
    AppClock.source = () => DateTime(2026, 12, 1, 10);
    addTearDown(() => AppClock.source = DateTime.now);
    await _pump(tester, kv: _kv({budgetChartPageKey: 'pace'}));
    expect(find.textContaining('from the second day'), findsOneWidget);
    expect(find.byKey(const Key('pace_chart')), findsNothing);
  });

  testWidgets('an old "flex" pick falls back to spend by category', (
    tester,
  ) async {
    await _pump(tester, kv: _kv({budgetChartPageKey: 'flex'}));
    expect(_title(tester), 'Spend by category');
    expect(find.byKey(const Key('flex_vs_fixed')), findsNothing);
  });

  testWidgets('flex vs fixed shows the three groups on Plan details', (
    tester,
  ) async {
    await _pump(tester, location: '/budget-plan');
    await tester.scrollUntilVisible(
      find.byKey(const Key('flex_vs_fixed')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Fixed'), findsWidgets);
    expect(find.text('Flexible'), findsWidgets);
  });

  testWidgets('reduced motion switches straight away', (tester) async {
    await _pump(tester, reduceMotion: true);
    final chip = find.byKey(const Key('chart-chip-forecast'));
    await Scrollable.ensureVisible(tester.element(chip), alignment: 0.4);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(chip);
    await tester.pump();
    await tester.pump();
    expect(_title(tester), 'Cash-flow forecast');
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
        for (final c in BudgetChart.values) {
          await _pick(tester, c.key);
          expect(_title(tester), c.title);
          expect(tester.takeException(), isNull, reason: c.key);
        }
      },
    );
  }
}
