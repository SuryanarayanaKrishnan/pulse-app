import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/router/app_shell.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/pill.dart';

/// Touch-target and nav-selection guard (issue #280).
///
/// Interactive chips and segmented controls must meet the 44pt HIG
/// minimum, and bottom-nav selection must never be colour-only:
/// every tab's selected and unselected icons differ in shape.
void main() {
  setUp(() => PulseTheme.useGoogleFonts = false);

  Widget host(Widget child) => MaterialApp(
    theme: PulseTheme.light,
    home: Scaffold(body: Center(child: child)),
  );

  testWidgets('Pill touch target is at least 44 high', (tester) async {
    await tester.pumpWidget(host(Pill('Dining', onTap: () {})));
    expect(tester.getSize(find.byType(Pill)).height, greaterThanOrEqualTo(44));
  });

  testWidgets('Segmented touch target is at least 44 high', (tester) async {
    await tester.pumpWidget(
      host(
        Segmented<int>(
          segments: const {0: 'Month', 1: 'Year'},
          value: 0,
          onChanged: (_) {},
        ),
      ),
    );
    expect(
      tester.getSize(find.byType(Segmented<int>)).height,
      greaterThanOrEqualTo(44),
    );
  });

  test('nav selection is never colour-only: icons differ by shape', () {
    for (final (selected, unselected, label) in AppShellItems.items) {
      expect(selected, isNot(unselected), reason: label);
    }
  });
}
