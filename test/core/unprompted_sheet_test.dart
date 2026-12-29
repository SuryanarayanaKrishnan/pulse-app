// A sheet that opens by itself ignores a tap meant for what it covered (#731).
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/widgets.dart';

void main() {
  late int hits;
  Future<void> open(
    WidgetTester tester, {
    required bool unprompted,
    bool reader = false,
  }) async {
    hits = 0;
    PulseTheme.useGoogleFonts = false;
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        theme: PulseTheme.light,
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(accessibleNavigation: reader),
          child: child!,
        ),
        home: Builder(
          builder: (c) {
            ctx = c;
            return const Scaffold(body: SizedBox.expand());
          },
        ),
      ),
    );
    showPulseSheet<void>(
      ctx,
      unprompted: unprompted,
      builder: (_) => SheetScaffold(
        title: 'By itself',
        child: PrimaryButton(label: 'Do it', onPressed: () => hits++),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('taps in the first half second do nothing, later ones work', (
    tester,
  ) async {
    await open(tester, unprompted: true);
    await tester.tap(find.text('Do it'), warnIfMissed: false);
    await tester.pump();
    expect(hits, 0);
    await tester.tapAt(const Offset(200, 10)); // the page behind it
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('By itself'), findsOneWidget, reason: 'not closed');
    await tester.tap(find.text('Do it'));
    await tester.pump();
    expect(hits, 1);
    await tester.tapAt(const Offset(200, 10));
    await tester.pumpAndSettle();
    expect(find.text('By itself'), findsNothing);
  });

  testWidgets('a sheet opened by a tap takes taps at once', (tester) async {
    await open(tester, unprompted: false);
    await tester.tap(find.text('Do it'));
    expect(hits, 1);
  });

  testWidgets('with a screen reader on, nothing is held back', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester, unprompted: true, reader: true);
    expect(
      tester.getSemantics(find.text('Do it')),
      isSemantics(hasTapAction: true, isButton: true),
    );
    await tester.tap(find.text('Do it'));
    expect(hits, 1);
    semantics.dispose();
  });
}
