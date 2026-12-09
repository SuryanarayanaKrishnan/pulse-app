import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/providers.dart';

import '../qa/harness.dart';

/// A statement Pulse found but could not open asks for its password on
/// screen (surya, 2026-12-09): once by itself, then a Home card until saved.
void main() {
  testWidgets('a locked statement asks once, then waits on Home', (
    tester,
  ) async {
    final app = await launchApp(tester, data: QaData.empty, location: '/home');
    await qaGuard(app, () async {
      // A statement found (Gmail or a file) that the saved details could
      // not open: kept, waiting for its password.
      await app.real(
        () => app.db!
            .into(app.db!.statements)
            .insert(
              StatementsCompanion.insert(
                id: 'locked-1',
                institution: const Value('mashreq'),
                originalFilename: const Value('card.pdf'),
                fileSha256: const Value('abc'),
                source: const Value('gmail'),
                parseStatus: const Value('needs_password'),
              ),
            ),
      );
      app.container.invalidate(statementsProvider);
      await app.settle(10);

      // Asked by itself, without opening Statements.
      expect(find.text('Mashreq password'), findsOneWidget);
      Navigator.of(tester.element(find.text('Mashreq password'))).pop();
      await app.settle(10);

      // Not asked again; the card stays on Home.
      expect(find.text('Mashreq password'), findsNothing);
      expect(find.byKey(const Key('locked_statements_card')), findsOneWidget);
      expect(find.text('Mashreq statement is locked'), findsOneWidget);

      await tester.tap(find.text('Mashreq statement is locked'));
      await app.settle(10);
      expect(find.text('Mashreq password'), findsOneWidget);
    });
    await shutDown(tester);
  });
}
