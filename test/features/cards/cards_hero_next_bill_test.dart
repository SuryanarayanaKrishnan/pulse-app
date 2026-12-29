import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/statement_parser.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/local/card_dues_store.dart';
import 'package:pulse/data/providers.dart';

import '../../qa/harness.dart';
import '../../qa/seed.dart';

void main() {
  testWidgets('Cards hero names the next card and what is due on it', (
    tester,
  ) async {
    AppClock.source = () => DateTime(2026, 12, 11, 10);
    addTearDown(() => AppClock.source = DateTime.now);
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/cards',
      size: const Size(786, 1704),
      dpr: 2,
    );
    await seedTypical(app);
    await app.settle(8);
    // No statement yet: the date is known, no amount is made up (#727).
    expect(find.text('Next: 3 cards, bills not in yet, due 5 Jan'), findsOne);
    expect(find.textContaining('Paid up'), findsNothing);

    await app.real(() async {
      final p = ParsedStatement(StatementKind.creditCard)
        ..last4 = '6600'
        ..statementDate = const CalDate(2026, 12, 10)
        ..dueDate = const CalDate(2027, 1, 5)
        ..closingMinor = 235000;
      await recordStatementDue(app.db!, p, null);
    });
    app.container.invalidate(repositoryProvider);
    await app.settle(8);
    final line = find.byWidgetPredicate(
      (w) =>
          w is Text &&
          (w.data ?? '').startsWith('Next: ') &&
          (w.data ?? '').contains('AED'),
    );
    expect(line, findsOneWidget);
    final text = tester.widget<Text>(line).data!;
    expect(text, contains('AED 2,350'));
    // "Next: FAB Cashback, AED 2,350 on 5 Jan": card, amount, then when.
    expect(
      text,
      matches(RegExp(r'^Next: .+, AED [\d,]+ (today|tomorrow|on \d+ \w+)$')),
    );
    await shutDown(tester);
  });
}
