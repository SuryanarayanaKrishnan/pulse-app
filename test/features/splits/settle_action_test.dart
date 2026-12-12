import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/data/local/splits_store.dart' show NewGroupMember;
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';

import '../../qa/harness.dart';

/// The settle-up action beside a person reads as a button ("They paid" in a
/// pill), not as a status, and is a full 44pt tap target.
void main() {
  testWidgets('settle-up on People is a 44pt "They paid" button', (
    tester,
  ) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/splits',
    );
    await qaGuard(app, () async {
      final repo = app.container.read(repositoryProvider);
      await app.real(() async {
        final g = await repo.createSplitGroup(
          name: 'Flat',
          members: const [NewGroupMember(name: 'Priya')],
        );
        final priya = g.members.firstWhere((m) => m.name == 'Priya').id;
        await repo.addSplitExpense(
          g.id,
          SplitExpense(
            id: 'e1',
            title: 'Internet',
            paidBy: 'me',
            amount: 300,
            participants: ['me', priya],
            date: DateTime(2026, 11, 8),
          ),
        );
      });
      invalidateLedgerIn(app.container);
      await app.settle();
      final settle = find.byKey(const ValueKey('settle-Priya'));
      expect(settle, findsOneWidget);
      expect(
        find.descendant(of: settle, matching: find.text('They paid')),
        findsOneWidget,
      );
      final size = tester.getSize(settle);
      expect(size.height, greaterThanOrEqualTo(44));
      expect(size.width, greaterThanOrEqualTo(44));
    });
  });
}
