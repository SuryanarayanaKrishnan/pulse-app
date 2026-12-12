import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/core/widgets/pulse_messenger.dart';

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;

/// The floating "+" sat on top of a snackbar's Undo on the main tabs, so the
/// one way back from a delete could not be tapped. While a snackbar is up the
/// "+" steps aside; once it is gone the "+" comes back.
void main() {
  setUp(() {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 9, 9);
    addTearDown(() => AppClock.source = prev);
  });

  testWidgets('the "+" steps aside while a snackbar with Undo is up', (
    tester,
  ) async {
    final app = await launchApp(tester, data: QaData.demo);
    await qaGuard(app, () async {
      final add = find.byKey(const Key('quick_add'));
      expect(add.hitTestable(), findsOneWidget);

      var undone = false;
      final ctx = tester.element(find.byType(Scaffold).first);
      ScaffoldMessenger.of(ctx).showSnackBar(
        SnackBar(
          content: const Text('Payment deleted'),
          duration: const Duration(seconds: 4),
          persist: false,
          action: SnackBarAction(label: 'Undo', onPressed: () => undone = true),
        ),
      );
      await app.settle(4);

      expect(PulseMessenger.showing.value, isTrue);
      expect(add.hitTestable(), findsNothing);
      await tester.tap(find.text('Undo').hitTestable());
      await app.settle(4);
      expect(undone, isTrue);

      // The snackbar is gone: the "+" is back.
      await tester.pump(const Duration(seconds: 5));
      await app.settle(8);
      expect(PulseMessenger.showing.value, isFalse);
      expect(add.hitTestable(), findsOneWidget);
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });
}
