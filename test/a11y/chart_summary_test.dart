// Screen readers: a chart is heard as one short summary of its shape, not as
// a row of axis labels, and bare rings and share bars say their numbers.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/charts.dart';
import 'package:pulse/core/widgets/inspect_charts.dart';
import 'package:pulse/core/widgets/progress_ring.dart';

Future<void> _pump(WidgetTester tester, Widget child) {
  return tester.pumpWidget(
    MaterialApp(
      theme: PulseTheme.light,
      home: Scaffold(
        body: Padding(padding: const EdgeInsets.all(20), child: child),
      ),
    ),
  );
}

const _labels = ['Jan', 'Feb', 'Mar', 'Apr'];
const _series = [
  ChartSeries('Spent', [1200, 900, 1500, 1100], Colors.teal),
];
String _fmt(double v) => 'AED ${v.round()}';

void main() {
  test('summary names first, last, highest and lowest point', () {
    expect(
      chartSummary(_labels, _series, _fmt, null),
      'Chart. Spent: AED 1200 in Jan, AED 1100 in Apr. '
      'Highest AED 1500 in Mar, lowest AED 900 in Feb.',
    );
  });

  test('a blank label is read as its position', () {
    final s = chartSummary(
      const ['', 'Feb'],
      const [
        ChartSeries('Net', [5, 3], Colors.teal),
      ],
      _fmt,
      null,
    );
    expect(s, contains('AED 5 in point 1'));
  });

  testWidgets('line chart is one node with the summary, no axis labels', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      InspectLineChart(labels: _labels, series: _series, format: _fmt),
    );
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(RegExp(r'^Chart\. Spent: AED 1200 in Jan')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Feb'), findsNothing);
    handle.dispose();
  });

  testWidgets('bar chart is one node with the summary', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      GroupedBarChart(labels: _labels, series: _series, format: _fmt),
    );
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(RegExp(r'Highest AED 1500 in Mar')),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('bare ring says its share; share bar says each slice', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      const Column(
        children: [
          ProgressRing(progress: 0.4),
          SizedBox(height: 20),
          StackedBar(
            slices: [
              ChartSlice('Fixed', 3, Colors.teal),
              ChartSlice('Flexible', 1, Colors.orange),
            ],
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.byType(ProgressRing)),
      matchesSemantics(value: '40%'),
    );
    expect(
      tester.getSemantics(find.byType(StackedBar)),
      matchesSemantics(value: 'Fixed 75%, Flexible 25%'),
    );
    handle.dispose();
  });
}
