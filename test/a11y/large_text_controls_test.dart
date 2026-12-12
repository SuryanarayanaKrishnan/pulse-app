// Large system text on shared controls: pills, segments, buttons and chart
// labels grow as far as they still fit, and never cut a label in half.
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/inspect_charts.dart';
import 'package:pulse/core/widgets/pill.dart';
import 'package:pulse/core/widgets/primary_button.dart';

import '../qa/harness.dart' show loadRealFonts;

Future<void> _pump(WidgetTester tester, double scale, Widget child) {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(
    MaterialApp(
      theme: PulseTheme.light,
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(393, 852),
          textScaler: TextScaler.linear(scale),
        ),
        child: Scaffold(
          body: Padding(padding: const EdgeInsets.all(20), child: child),
        ),
      ),
    ),
  );
}

RenderParagraph _p(WidgetTester tester, String text) =>
    tester.renderObject<RenderParagraph>(find.text(text));

void main() {
  // The app's own fonts, so widths match the phone, not the square test font.
  setUpAll(() async {
    PulseTheme.useGoogleFonts = false;
    await loadRealFonts();
    PulseTheme.testFontFamily = 'PulseInter';
  });

  testWidgets('a pill label grows to 2x at most', (tester) async {
    for (final scale in [1.0, 2.0, 3.1]) {
      await _pump(
        tester,
        scale,
        Align(
          alignment: Alignment.topLeft,
          child: Pill('By category', onTap: () {}),
        ),
      );
      expect(
        _p(tester, 'By category').textScaler.scale(1),
        scale > 2 ? 2 : scale,
      );
    }
  });

  testWidgets('segment names grow to 1.3x, like the tab bar', (tester) async {
    await _pump(
      tester,
      3.1,
      Align(
        alignment: Alignment.topCenter,
        child: Segmented<int>(
          segments: const {0: 'Wallet', 1: 'Combos', 2: 'Offers', 3: 'Credit'},
          value: 0,
          onChanged: (_) {},
        ),
      ),
    );
    expect(_p(tester, 'Combos').textScaler.scale(1), 1.3);
    expect(_p(tester, 'Combos').didExceedMaxLines, isFalse);
  });

  testWidgets('a button grows taller instead of cutting its label', (
    tester,
  ) async {
    await _pump(
      tester,
      3.1,
      Align(
        alignment: Alignment.topCenter,
        child: PrimaryButton(label: 'Create group', onPressed: () {}),
      ),
    );
    final label = tester.getRect(find.text('Create group'));
    final button = tester.getRect(find.byType(PrimaryButton));
    expect(button.height, greaterThan(50));
    expect(label.top, greaterThanOrEqualTo(button.top));
    expect(label.bottom, lessThanOrEqualTo(button.bottom));
    expect(_p(tester, 'Create group').didExceedMaxLines, isFalse);
  });

  testWidgets('at the default size a button stays 50pt', (tester) async {
    await _pump(
      tester,
      1.0,
      Align(
        alignment: Alignment.topCenter,
        child: PrimaryButton(label: 'Create group', onPressed: () {}),
      ),
    );
    expect(tester.getSize(find.byType(PrimaryButton)).height, 50);
  });

  testWidgets('chart axis labels grow to 1.5x and stay on the chart', (
    tester,
  ) async {
    await _pump(
      tester,
      3.1,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 353,
          child: InspectLineChart(
            labels: const ["May '26", '', "Jul '26", '', "Sep '26", "Nov '26"],
            series: const [
              ChartSeries('Worth', [1, 2, 1.5, 3, 2.5, 4], Colors.teal),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LineChart), findsOneWidget);
    for (final t in ["May '26", "Nov '26"]) {
      // The last match is the axis label (the first is the readout above).
      final label = find.text(t).last;
      expect(
        tester.renderObject<RenderParagraph>(label).textScaler.scale(1),
        1.5,
      );
      final r = tester.getRect(label);
      expect(r.left, greaterThanOrEqualTo(19.5), reason: t);
      expect(r.right, lessThanOrEqualTo(373.5), reason: t);
    }
  });
}
