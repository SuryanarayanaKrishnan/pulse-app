import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../qa/harness.dart';

/// "Cover it" on an over-budget line is a real button: at least 44 x 44 so a
/// thumb can hit it (Apple HIG; Material asks for 48dp).
void main() {
  testWidgets('every Cover it button has a 44pt tap target', (tester) async {
    final app = await launchApp(tester, data: QaData.demo, location: '/budget');
    await qaGuard(app, () async {
      final covers = find.byWidgetPredicate(
        (w) => w.key != null && '${w.key}'.contains('cover_line_'),
      );
      expect(covers, findsWidgets);
      for (final e in covers.evaluate()) {
        final size = (e.renderObject! as RenderBox).size;
        expect(
          size.height,
          greaterThanOrEqualTo(44),
          reason: '${e.widget.key}',
        );
        expect(size.width, greaterThanOrEqualTo(44), reason: '${e.widget.key}');
      }
    });
  });
}
