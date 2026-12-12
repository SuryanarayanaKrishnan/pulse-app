import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/theme/tokens.dart';
import 'package:pulse/core/widgets/charts.dart';

void main() {
  testWidgets('every StackedBar segment fills the bar height', (t) async {
    PulseTheme.useGoogleFonts = false;
    await t.pumpWidget(
      MaterialApp(
        theme: PulseTheme.build(PulseColors.sageLight),
        home: const Scaffold(
          body: SizedBox(
            width: 300,
            child: StackedBar(
              height: 12,
              slices: [
                ChartSlice('A', 3, Color(0xFF3260A3)),
                ChartSlice('B', 1, Color(0xFFC16E2D)),
              ],
            ),
          ),
        ),
      ),
    );
    final boxes = find.descendant(
      of: find.byType(StackedBar),
      matching: find.byType(ColoredBox),
    );
    expect(boxes, findsNWidgets(3)); // two segments and the gap
    for (final e in boxes.evaluate()) {
      expect(t.getSize(find.byWidget(e.widget)).height, 12);
    }
  });
}
