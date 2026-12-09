import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/wallet/add_sheets.dart';

import '../qa/harness.dart';

/// A statement for a card that is not in Pulse asks to add it (surya,
/// 2026-12-09): once by itself, then a Home row. The card stays optional.
void main() {
  testWidgets('a statement for an unknown card offers to add it', (
    tester,
  ) async {
    final app = await launchApp(tester, data: QaData.empty, location: '/home');
    await qaGuard(app, () async {
      await app.real(() async {
        final db = app.db!;
        await db
            .into(db.accounts)
            .insert(
              AccountsCompanion.insert(
                id: 'ph-1',
                type: IngestPipeline.unconfirmedType,
                name: 'Card ending 1234',
                institution: const Value('mashreq'),
                last4: const Value('1234'),
              ),
            );
        await db
            .into(db.statements)
            .insert(
              StatementsCompanion.insert(
                id: 'found-1',
                institution: const Value('mashreq'),
                accountId: const Value('ph-1'),
                kind: const Value('credit_card'),
                originalFilename: const Value('card.pdf'),
                fileSha256: const Value('abc'),
                source: const Value('gmail'),
                parseStatus: const Value('parsed'),
                summary: Value(jsonEncode({'last4': '1234'})),
              ),
            );
      });
      app.container.invalidate(statementsProvider);
      await app.settle(10);

      // Asked by itself.
      expect(find.text('Add this card?'), findsOneWidget);
      expect(
        find.textContaining('statement for Mashreq card ····1234'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('found_card_later')));
      await app.settle(10);

      // Not asked again; a row waits on Home.
      expect(find.text('Add this card?'), findsNothing);
      expect(find.text('Mashreq card ····1234 found'), findsOneWidget);

      // From the row: add it, with the bank already filled in.
      await tester.tap(find.text('Mashreq card ····1234 found'));
      await app.settle(10);
      await tester.tap(find.byKey(const Key('found_card_add')));
      await app.settle(10);
      expect(
        find.byWidgetPredicate(
          (w) => w is TextField && w.controller?.text == 'Mashreq',
        ),
        findsOneWidget,
      );

      // Pick the card: its digits come from the statement.
      await tester.tap(
        find
            .descendant(
              of: find.byType(AddCardSheet),
              matching: find.textContaining('Mashreq '),
            )
            .first,
      );
      await app.settle(10);
      final digits = tester.widget<TextField>(
        find.byKey(const Key('add_card_last4')),
      );
      expect(digits.controller?.text, '1234');
      await tester.ensureVisible(find.byKey(const Key('add_card_save')));
      await tester.tap(find.byKey(const Key('add_card_save')));
      await app.settle(20);

      // The statement now belongs to the new card; the row is gone.
      final row = await app.real(
        () => (app.db!.select(
          app.db!.statements,
        )..where((t) => t.id.equals('found-1'))).getSingle(),
      );
      expect(row.accountId, isNot('ph-1'));
      app.container.invalidate(statementsProvider);
      await app.settle(10);
      expect(find.text('Mashreq card ····1234 found'), findsNothing);
    });
    await shutDown(tester);
  });
}
