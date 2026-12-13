import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/features/assistant/assistant_sheet.dart'
    show quickMenuOpen;

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;

/// With the "+" open, its three choices sat straight on the page and read
/// poorly at large text (Muse's accessibility notes on #254). A veil now dims
/// the page behind them, and a tap on it closes the choices.
void main() {
  setUp(() {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 12, 9);
    addTearDown(() => AppClock.source = prev);
  });

  for (final (name, scale) in [('normal text', 1.0), ('large text', 2.0)]) {
    testWidgets('the open menu has a veil that closes it ($name)', (
      tester,
    ) async {
      final app = await launchApp(
        tester,
        data: QaData.demo,
        location: '/home',
        size: const Size(1170, 2532),
        dpr: 3,
        textScale: scale,
      );
      await qaGuard(app, () async {
        final tip = find.byKey(const Key('tab_tip'));
        if (tip.evaluate().isNotEmpty) {
          await tester.tap(tip.first);
          await app.settle(8);
        }
        final veil = find.byKey(const Key('quick_scrim'));
        expect(veil, findsNothing);

        await tester.tap(find.byKey(const Key('quick_add')));
        await app.settle(8);
        expect(veil, findsOneWidget);
        expect(quickMenuOpen.value, isTrue);
        // The choices sit above the veil and still take a tap.
        for (final k in [
          'assistant_button',
          'quick_voice',
          'quick_add_manual',
        ]) {
          expect(find.byKey(Key(k)).hitTestable(), findsOneWidget, reason: k);
        }

        // A tap on the page behind closes the menu.
        await tester.tapAt(const Offset(40, 400));
        await app.settle(8);
        expect(veil, findsNothing);
        expect(quickMenuOpen.value, isFalse);
        expect(find.byKey(const Key('quick_voice')), findsNothing);

        // The "+" closes it too.
        await tester.tap(find.byKey(const Key('quick_add')));
        await app.settle(8);
        expect(veil, findsOneWidget);
        await tester.tap(find.byKey(const Key('quick_add')));
        await app.settle(8);
        expect(veil, findsNothing);
      });
    });
  }
}
