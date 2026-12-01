import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/charts.dart';

void main() {
  const slices = [
    ChartSlice('A', 60, Color(0xFF111111)),
    ChartSlice('B', 40, Color(0xFF222222)),
  ];

  test(
    'sliceAt maps a tap on the ring to its slice, clockwise from the top',
    () {
      // Right of centre is a quarter turn: inside the first (60%) slice.
      expect(DonutChart.sliceAt(const Offset(95, 50), 100, 10, slices), 0);
      // Left of centre is three quarters: the second slice.
      expect(DonutChart.sliceAt(const Offset(5, 50), 100, 10, slices), 1);
      // Just right of the top is the very start of the first slice.
      expect(DonutChart.sliceAt(const Offset(55, 5), 100, 10, slices), 0);
      // Just left of the top is the very end of the second.
      expect(DonutChart.sliceAt(const Offset(45, 5), 100, 10, slices), 1);
    },
  );

  test('the middle and far outside are not a slice', () {
    expect(DonutChart.sliceAt(const Offset(50, 50), 100, 10, slices), isNull);
    expect(DonutChart.sliceAt(const Offset(300, 300), 100, 10, slices), isNull);
    expect(DonutChart.sliceAt(const Offset(95, 50), 100, 10, const []), isNull);
  });

  testWidgets('tapping a slice selects it; tapping it again clears', (t) async {
    PulseTheme.useGoogleFonts = false;
    int? picked = -1;
    await t.pumpWidget(
      MaterialApp(
        theme: PulseTheme.light,
        home: Center(
          child: DonutChart(
            slices: slices,
            size: 100,
            thickness: 10,
            selected: null,
            onSelect: (i) => picked = i,
          ),
        ),
      ),
    );
    final box = t.getTopLeft(find.byType(DonutChart));
    await t.tapAt(box + const Offset(95, 50));
    expect(picked, 0);
    await t.tapAt(box + const Offset(50, 50));
    expect(picked, isNull);
  });
}
