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
        // People and Groups side by side, People first.
        expect(find.byKey(const Key('splits-view')), findsOneWidget);
        // Settle actions preserved per person, Add expense still reachable.
        expect(find.byKey(const ValueKey('settle-Priya')), findsOneWidget);
        expect(find.byKey(const ValueKey('settle-Lina')), findsOneWidget);
        expect(find.byKey(const Key('splits-add-expense')), findsOneWidget);
        expect(
          find.byKey(const Key('splits-from-transaction')),
          findsOneWidget,
        );
        expect(find.text('Groups'), findsOneWidget);
        final groupsTab = find.byKey(const ValueKey('splits-view-groups'));
        await tester.ensureVisible(groupsTab);
        await tester.pump();
        await tester.tap(groupsTab, warnIfMissed: false);
        await app.settle();
        expect(find.byKey(const Key('splits-join-row')), findsOneWidget);
        // No overflow at this size/scale.
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });
  }

  // Designer inspection: "They paid" clipped at the card edge and the hero
  // Next row showed no settle action. At 320pt and 1.6x text every pill
  // must sit fully inside the screen/card with its label padded inside it,
  // and the hero settle must be visible and tappable.
  for (final (name, dark, scale) in [
    ('narrow_light', false, 1.0),
    ('narrow_large_text', false, 1.6),
    ('narrow_dark_large_text', true, 1.6),
  ]) {
    testWidgets('splits settle pills fit $name', (tester) async {
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/splits',
        dark: dark,
        size: const Size(320, 852),
        dpr: 1,
        textScale: scale,
      );
      await qaGuard(app, () async {
        await seed(app);
        void expectPillFits(Finder pill, [String? label]) {
          expect(pill, findsOneWidget);
          final rect = tester.getRect(pill);
          expect(rect.left, greaterThanOrEqualTo(0), reason: label);
          expect(rect.right, lessThanOrEqualTo(320), reason: label);
          expect(rect.height, greaterThanOrEqualTo(44), reason: label);
          final text = find.descendant(of: pill, matching: find.byType(Text));
          expect(text, findsOneWidget, reason: label);
          final shown = tester.widget<Text>(text).data;
          expect(shown, label ?? anyOf('They paid', 'I paid'));
          final textRect = tester.getRect(text);
          // Full label inside the pill, with real padding both sides.
          expect(textRect.left - rect.left, greaterThanOrEqualTo(8));
          expect(rect.right - textRect.right, greaterThanOrEqualTo(8));
          expect(textRect.top, greaterThanOrEqualTo(rect.top));
          expect(textRect.bottom, lessThanOrEqualTo(rect.bottom));
        }

        // Hero settle: present, inside the hero card, full label.
        final hero = find.byKey(const Key('splits_hero'));
        final heroSettle = find.byKey(const Key('splits-next-settle'));
        // Largest balance wins; ties may put either direction first.
        expectPillFits(heroSettle);
        final heroRect = tester.getRect(hero);
        final settleRect = tester.getRect(heroSettle);
        expect(settleRect.left, greaterThanOrEqualTo(heroRect.left));
        expect(settleRect.right, lessThanOrEqualTo(heroRect.right));
        expect(settleRect.bottom, lessThanOrEqualTo(heroRect.bottom));

        // Per-person pill likewise, after scrolling it into view.
        final priya = find.byKey(const ValueKey('settle-Priya'));
        await tester.scrollUntilVisible(
          priya,
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();
        expectPillFits(priya, 'They paid');

        // Hero settle actually settles whoever is next.
        await tester.scrollUntilVisible(
          heroSettle,
          -120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();
        await tester.tap(heroSettle);
        await app.settle();
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Text &&
                ((w.data?.contains('paid you back') ?? false) ||
                    (w.data?.contains('You paid') ?? false)),
          ),
          findsWidgets,
        );
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });
  }
}
