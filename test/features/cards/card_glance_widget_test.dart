import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'cards_panes_test.dart' show pumpCards;

/// Wallet answers "what do I owe, what did I earn, which card" on one list.
void main() {
  testWidgets('Card by card lists every card with due, cashback and cap', (
    tester,
  ) async {
    await pumpCards(tester);
    final section = find.byKey(const Key('card_glance'));
    await tester.scrollUntilVisible(
      section,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Card by card'), findsOneWidget);
    expect(find.byKey(const Key('card_glance_totals')), findsOneWidget);
    // The old due-only list is folded into this one.
    expect(find.text('Upcoming dues'), findsNothing);

    // Mashreq: its cashback, and room left on its tightest cap.
    final mashreq = find.byKey(const Key('card_glance_mashreq-cb'));
    await tester.scrollUntilVisible(
      mashreq,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.descendant(
        of: mashreq,
        matching: find.textContaining('AED 312 back'),
      ),
      findsOneWidget,
    );
    // The cap gets its own line under the bar, said in full, so it can't be
    // cut off mid-word the way "AED 89 left on groce..." was.
    final cap = find.byKey(const Key('card_glance_cap_mashreq-cb'));
    expect(cap, findsOneWidget);
    final capText = tester.widget<Text>(cap);
    expect(capText.data, contains('left before the'));
    expect(capText.overflow, isNot(TextOverflow.ellipsis));
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a row opens that card', (tester) async {
    await pumpCards(tester);
    final mashreq = find.byKey(const Key('card_glance_mashreq-cb'));
    await tester.scrollUntilVisible(
      mashreq,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(mashreq);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Mashreq Cashback Card'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
