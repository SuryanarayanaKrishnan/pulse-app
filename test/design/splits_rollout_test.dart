import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/data/local/splits_store.dart' show NewGroupMember;
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';

import '../qa/harness.dart';

/// Splits rollout (calm ledger, living pulse): one hero net number on the
/// only tinted surface, who-owes-whom in words, one next settle action, and
/// Add expense demoted while money is outstanding, light/dark/large-text.
/// (Screenshot goldens join the deliberate refresh in #456.)
void main() {
  Future<void> seed(QaApp app) async {
    final repo = app.container.read(repositoryProvider);
    await app.real(() async {
      final flat = await repo.createSplitGroup(
        name: 'Flat',
        members: const [
          NewGroupMember(name: 'Priya'),
          NewGroupMember(name: 'Omar'),
        ],
      );
      String id(SplitGroup g, String n) =>
          g.members.firstWhere((m) => m.name == n).id;
      await repo.addSplitExpense(
        flat.id,
        SplitExpense(
          id: 'e1',
          title: 'Internet',
          paidBy: 'me',
          amount: 360,
          participants: ['me', id(flat, 'Priya'), id(flat, 'Omar')],
          date: DateTime(2026, 11, 8),
        ),
      );
      final trip = await repo.createSplitGroup(
        name: 'Oman road trip',
        members: const [NewGroupMember(name: 'Lina')],
      );
      await repo.addSplitExpense(
        trip.id,
        SplitExpense(
          id: 'e2',
          title: 'Fuel',
          paidBy: id(trip, 'Lina'),
          amount: 240,
          participants: ['me', id(trip, 'Lina')],
          date: DateTime(2026, 11, 9),
        ),
      );
    });
    invalidateLedgerIn(app.container);
    await app.settle();
  }

  for (final (name, dark, scale) in [
    ('light', false, 1.0),
    ('dark', true, 1.0),
    ('large_text', false, 1.6),
  ]) {
    testWidgets('splits rollout $name', (tester) async {
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/splits',
        dark: dark,
        size: const Size(393, 852),
        dpr: 1,
        textScale: scale,
      );
      await qaGuard(app, () async {
        await seed(app);
        // One hero, net in words: owed 240, owe 120, net owed 120.
        expect(find.byKey(const Key('splits_hero')), findsOneWidget);
        expect(find.text('You are owed'), findsOneWidget);
        expect(find.byKey(const Key('splits_next')), findsOneWidget);
        expect(find.textContaining('Next:'), findsOneWidget);
        expect(find.text('Who owes whom'), findsOneWidget);
        // Settle actions preserved per person, Add expense still reachable.
        expect(find.byKey(const ValueKey('settle-Priya')), findsOneWidget);
        expect(find.byKey(const ValueKey('settle-Lina')), findsOneWidget);
        expect(find.byKey(const Key('splits-add-expense')), findsOneWidget);
        expect(
          find.byKey(const Key('splits-from-transaction')),
          findsOneWidget,
        );
        expect(find.text('Groups'), findsOneWidget);
        expect(find.byKey(const Key('splits-join-row')), findsOneWidget);
        // No overflow at this size/scale.
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });
  }
}
