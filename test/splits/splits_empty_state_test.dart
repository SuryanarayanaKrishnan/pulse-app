// Splits before anything is split: one line on what it does, the two ways
// to share (a person, a group), one clear first step, and the other ways in
// still there. Fits an iPhone SE at 1.3x text.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/widgets/widgets.dart';

import '../qa/harness.dart';

void main() {
  for (final (name, size, scale) in [
    ('iPhone 14', const Size(390, 844), 1.0),
    ('iPhone SE 1.3x', const Size(375, 667), 1.3),
  ]) {
    testWidgets('empty Splits explains itself and offers one action, $name', (
      tester,
    ) async {
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/splits',
        size: size,
        dpr: 1,
        textScale: scale,
      );
      await qaGuard(app, () async {
        await app.settle(4);
        expect(find.text('Nothing split yet'), findsOneWidget);
        expect(
          find.text('Share a cost. Pulse tracks who owes whom.'),
          findsOneWidget,
        );
        expect(find.text('With a person'), findsOneWidget);
        expect(find.text('In a group'), findsOneWidget);
        // One primary action: Add expense.
        final empty = find.byKey(const Key('splits_empty'));
        expect(
          find.descendant(of: empty, matching: find.byType(PrimaryButton)),
          findsOneWidget,
        );
        expect(find.byKey(const Key('splits-empty-add')), findsOneWidget);
        // Nothing removed: the other ways in are still here.
        for (final k in [
          'splits-from-transaction',
          'splits-someone-paid',
          'splits-join',
          'splits-create-group',
          'splits-empty-person',
        ]) {
          expect(find.byKey(Key(k)), findsOneWidget, reason: k);
        }
        expect(
          app.errors.drain().where((e) => !e.contains('MissingPlugin')),
          isEmpty,
        );
        // In a group opens the new-group sheet.
        final group = find.byKey(const Key('splits-create-group'));
        await tester.ensureVisible(group);
        await app.settle(1);
        await tester.tap(group);
        await app.settle(4);
        expect(find.byKey(const Key('group-name')), findsOneWidget);
      });
      await shutDown(tester);
    });
  }
}
