import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/widgets.dart';

/// #437 remainder: trust copy (Privacy, what Plus adds) is the explanation
/// itself, so it must never end in "…" — not even past main's old 5-line cap
/// at large text. Ordinary rows keep their two-line limit.
void main() {
  setUp(() => PulseTheme.useGoogleFonts = false);

  Widget host(Widget child) => MaterialApp(
    theme: PulseTheme.light,
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );

  const long =
      'Everything stays on this phone, in a database only this app can '
      'read, and nothing is sent anywhere unless you turn sharing on '
      'yourself and confirm exactly what would be sent first.';

  testWidgets('null subtitleMaxLines shows the whole explanation', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        const ListRow(
          title: 'Stays on this phone',
          subtitle: long,
          subtitleMaxLines: null,
        ),
      ),
    );
    final text = tester.widget<Text>(find.text(long));
    expect(text.maxLines, isNull);
    expect(text.overflow, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('default rows still cap the subtitle at two lines', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(const ListRow(title: 'Ordinary', subtitle: long)),
    );
    final text = tester.widget<Text>(find.text(long));
    expect(text.maxLines, 2);
    expect(text.overflow, TextOverflow.ellipsis);
  });
}
