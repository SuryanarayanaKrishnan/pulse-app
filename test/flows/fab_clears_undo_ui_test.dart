import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/features/splits/auto_settle.dart' show AutoSettleHost;

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;

/// The floating "+" sat on top of a snackbar's Undo on the five tabs, so
/// "Removed. Undo" could not be tapped (onboarding check, 2026-12-12). The
/// Undo must sit clear of the "+" and take the tap, at normal and large text,
/// on a small and a large phone.
void main() {
  setUp(() {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 12, 9);
    addTearDown(() => AppClock.source = prev);
  });

  for (final (name, size, scale) in [
    ('large phone', const Size(1170, 2532), 1.0),
    ('small phone', const Size(750, 1334), 1.0),
    ('large text', const Size(1170, 2532), 1.3),
  ]) {
    for (final tab in ['/home', '/budget', '/splits']) {
      testWidgets('Undo is clear of the + on $tab ($name)', (tester) async {
        final app = await launchApp(
          tester,
          data: QaData.demo,
          location: tab,
          size: size,
          dpr: size.width > 1000 ? 3 : 2,
          textScale: scale,
        );
        await qaGuard(app, () async {
          // A first-visit tip lifts the "+" out of the way; on every later
          // visit there is none, so close it first.
          final tip = find.byKey(const Key('tab_tip'));
          if (tip.evaluate().isNotEmpty) {
            await tester.tap(tip.first);
            await app.settle(8);
          }
          expect(tip, findsNothing);
          final add = find.byKey(const Key('quick_add'));
          expect(add.hitTestable(), findsOneWidget);
          var undone = 0;
          AutoSettleHost.messengerKey.currentState!.showSnackBar(
            SnackBar(
              content: const Text('Removed from the split.'),
              action: SnackBarAction(label: 'Undo', onPressed: () => undone++),
            ),
          );
          await app.settle(8);
          final undo = find.widgetWithText(SnackBarAction, 'Undo').last;
          final undoRect = tester.getRect(undo);
          final addRect = tester.getRect(add);
          expect(
            undoRect.overlaps(addRect),
            isFalse,
            reason: 'Undo $undoRect, + $addRect',
          );
          await tester.tap(undo);
          await app.settle();
          expect(undone, 1);
          expect(add.hitTestable(), findsOneWidget);
          expect(app.errors.drain(), isEmpty);
        });
        await shutDown(tester);
      });
    }
  }
}
