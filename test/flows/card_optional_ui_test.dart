import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/transactions/tx_tile.dart';

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;

/// The card is optional (surya, 2026-12-07): nothing asks for it, but a
/// payment, a handful of payments or a whole statement can be put on a card
/// in one tap, and its cashback then counts.
void main() {
  Future<(QaApp, CreditCard, List<Transaction>)> open(
    WidgetTester tester,
  ) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 5, 9);
    addTearDown(() => AppClock.source = prev);
    final app = await launchApp(tester, data: QaData.empty, location: '/home');
    final repo = app.container.read(repositoryProvider);
    final (card, txs) = await app.real(() async {
      final card = await repo.addCard(
        catalogId: 'adcb-365-cashback',
        last4: '4321',
      );
      final txs = [
        for (final (m, a, d) in [
          ('Example Grocer', 80.0, 3),
          ('Example Cafe', 25.0, 4),
          ('Example Fuel', 120.0, 4),
        ])
          await repo.addManualTransaction(
            merchant: m,
            amount: a,
            category: SpendCategory.groceries,
            date: dubai(2026, 12, d, 18),
          ),
      ];
      return (card, txs);
    });
    invalidateLedgerIn(app.container);
    app.container.invalidate(myCardsProvider);
    await app.settle();
    return (app, card, txs);
  }

  Future<Transaction> reload(QaApp app, String id) => app.real(
    () async => (await app.container.read(repositoryProvider).transactions())
        .firstWhere((t) => t.id == id),
  );

  testWidgets('one payment: Paid with, pick the card', (tester) async {
    final (app, card, txs) = await open(tester);
    await qaGuard(app, () async {
      await app.go('/activity');
      // The payment's row, not its "Where you spent most" tile (#338).
      await tester.tap(
        find.descendant(
          of: find.byType(TxTile),
          matching: find.text('Example Cafe'),
        ),
      );
      await app.settle();
      await tester.ensureVisible(find.byKey(const Key('tx_paid_with')));
      await tester.tap(find.byKey(const Key('tx_paid_with')));
      await app.settle();
      expect(find.text('Paid with'), findsWidgets);
      await tester.tap(find.byKey(Key('paid_with_${card.id}')));
      await app.settle(8);
      expect((await reload(app, txs[1].id)).cardId, card.id);
      // The others are untouched.
      expect((await reload(app, txs[0].id)).cardId, isNot(card.id));
    });
    await shutDown(tester);
  });

  testWidgets('many payments: Select, pick two, Set card', (tester) async {
    final (app, card, txs) = await open(tester);
    await qaGuard(app, () async {
      await app.go('/activity');
      await tester.tap(find.byKey(const Key('activity_pick_toggle')));
      await app.settle();
      await tester.tap(find.text('Example Grocer'));
      await tester.tap(find.text('Example Fuel'));
      await app.settle();
      expect(find.text('Set card for 2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('activity_set_card')));
      await app.settle();
      await tester.tap(find.byKey(Key('paid_with_${card.id}')));
      await app.settle(8);
      expect((await reload(app, txs[0].id)).cardId, card.id);
      expect((await reload(app, txs[2].id)).cardId, card.id);
      expect((await reload(app, txs[1].id)).cardId, isNot(card.id));
      // Back to the plain list.
      expect(find.byKey(const Key('activity_set_card')), findsNothing);
    });
    await shutDown(tester);
  });

  testWidgets('a statement Pulse cannot place: Set card on its row', (
    tester,
  ) async {
    final (app, card, _) = await open(tester);
    await qaGuard(app, () async {
      final svc = app.container.read(localStatementServiceProvider)!;
      final Uint8List bytes = utf8.encode(
        'Example Bank - Card statement\nCard Number,XXXX8765\n\n'
        'Date,Description,Debit,Credit,Balance\n'
        '01/12/2026,Example Bakery,30.00,,30.00\n'
        '02/12/2026,Example Books,45.00,,75.00\n',
      );
      final up = await app.real(
        () => svc.upload(bytes: bytes, filename: 'dec.csv'),
      );
      expect(up.lines?.onPlaceholder, isTrue);
      // On Statements, Home's "Add this card?" stays quiet: it only opens
      // by itself while Home is in front.
      await app.go('/statements');
      app.container.invalidate(statementsProvider);
      await app.settle();
      expect(find.text('Add this card?'), findsNothing);
      final setCard = find.byKey(Key('statement_set_card_${up.id}'));
      await tester.ensureVisible(setCard);
      await tester.tap(setCard);
      await app.settle();
      await tester.tap(find.byKey(Key('paid_with_${card.id}')));
      await app.settle(8);
      final moved = await app.real(
        () async =>
            (await app.container.read(repositoryProvider).transactions())
                .where((t) => t.merchant.startsWith('Example B'))
                .toList(),
      );
      expect(moved, hasLength(2));
      expect(moved.every((t) => t.cardId == card.id), isTrue);
      expect(find.byKey(Key('statement_set_card_${up.id}')), findsNothing);
    });
    await shutDown(tester);
  });
}
