// Large system text (Android 200%, iOS accessibility sizes): side-by-side
// layouts stack, titles stay whole words, amounts are not squeezed.
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/core/widgets/screen_header.dart';

import '../qa/harness.dart';

void main() {
  setUp(() => AppClock.source = () => DateTime(2026, 11, 20, 10));
  tearDown(() => AppClock.source = DateTime.now);

  testWidgets('a screen title grows to 1.6x at most', (tester) async {
    for (final scale in [1.0, 1.4, 3.1]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: PulseTheme.light,
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: const Scaffold(body: ScreenHeader('Budget')),
          ),
        ),
      );
      final p = tester.renderObject<RenderParagraph>(find.text('Budget'));
      expect(p.textScaler.scale(1), scale > 1.6 ? 1.6 : scale);
    }
  });

  for (final scale in [2.0, 3.1]) {
    testWidgets('Home at x$scale stacks its figures and card picks', (
      tester,
    ) async {
      final app = await launchApp(
        tester,
        data: QaData.demo,
        location: '/home',
        size: const Size(393, 2400),
        dpr: 1,
        textScale: scale,
      );
      await app.settle(10);
      await qaGuard(app, () async {
        expect(find.byKey(const Key('hero_figures_stacked')), findsOneWidget);
        expect(
          find.byKey(const Key('pick_line_stacked_Groceries')),
          findsWidgets,
        );
        // Label and amount share one line: "Card dues ... AED 14,950". The
        // demo's figures follow today's date, so the amount is the one in
        // the label's own row, whatever it is today.
        final dues = find.text('Card dues').first;
        final row = find.ancestor(of: dues, matching: find.byType(Row)).first;
        final amountText = find.descendant(
          of: row,
          matching: find.textContaining('AED'),
        );
        expect(amountText, findsOneWidget);
        final label = tester.getRect(dues);
        final amount = tester.getRect(amountText);
        expect(amount.left, greaterThan(label.right));
      });
      await shutDown(tester);
    });

    testWidgets('Activity at x$scale puts the amount under the name', (
      tester,
    ) async {
      final app = await launchApp(
        tester,
        data: QaData.demo,
        location: '/activity',
        size: const Size(393, 1600),
        dpr: 1,
        textScale: scale,
      );
      await app.settle(10);
      await qaGuard(app, () async {
        final name = tester.getRect(find.text('Talabat').first);
        final amount = tester.getRect(find.text('-AED 86.00').first);
        expect(amount.top, greaterThan(name.bottom));
        // Full size, not shrunk to fit a 150pt slot.
        expect(amount.width, greaterThan(150));
      });
      await shutDown(tester);
    });
  }

  testWidgets('at the default size Home keeps its three figures in a row', (
    tester,
  ) async {
    final app = await launchApp(
      tester,
      data: QaData.demo,
      location: '/home',
      size: const Size(393, 2400),
      dpr: 1,
    );
    await app.settle(10);
    await qaGuard(app, () async {
      expect(find.byKey(const Key('hero_figures_stacked')), findsNothing);
      final bills = tester.getRect(find.text('Bills').first);
      final goals = tester.getRect(find.text('Goals').first);
      expect((bills.top - goals.top).abs(), lessThan(1));
    });
    await shutDown(tester);
  });
}
