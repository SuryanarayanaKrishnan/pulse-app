import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/widgets.dart';

/// iOS can report a negative keyboard inset for a frame while the keyboard
/// slides (seen in the iPhone journeys on Ask Pulse). The sheet must treat
/// it as no keyboard instead of failing on a padding below zero.
void main() {
  for (final inset in [-24.0, 0.0, 300.0]) {
    testWidgets('a keyboard inset of $inset lays out the sheet', (t) async {
      await t.pumpWidget(
        MaterialApp(
          theme: PulseTheme.light,
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(375, 667),
              viewInsets: EdgeInsets.only(bottom: inset),
            ),
            child: const Material(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: PulseSheetFrame(child: Text('Ask Pulse')),
              ),
            ),
          ),
        ),
      );
      expect(t.takeException(), isNull);
      expect(find.text('Ask Pulse'), findsOneWidget);
    });
  }
}
