import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:pulse/core/widgets/credit_card_visual.dart';

import 'cards_panes_test.dart' show pumpCards;

/// Regression for the 2026-12-13 screenshot: the due pill was drawn over
/// the printed issuer name, the best-use pill over the product, and bank
/// logos were monograms buried under both. Identity, due and best-use
/// each own a row now — assert their geometry never intersects.
void main() {
  testWidgets('stack header rows never overlap', (tester) async {
    await pumpCards(tester);
    final issuers = find.byKey(const Key('card_face_issuer'));
    expect(issuers, findsWidgets);
    final dues = find.byKey(const Key('card_face_due_chip'));
    expect(dues, findsWidgets);
    for (var i = 0; i < issuers.evaluate().length; i++) {
      final issuerRect = tester.getRect(issuers.at(i));
      final dueRect = tester.getRect(dues.at(i));
      expect(
        issuerRect.overlaps(dueRect),
        isFalse,
        reason: 'issuer $i overlaps its due pill',
      );
      expect(dueRect.top, greaterThanOrEqualTo(issuerRect.bottom));
    }
    final expanded = find.byKey(const Key('card_face_expanded'));
    if (expanded.evaluate().isNotEmpty) {
      final dueRect = tester.getRect(dues.last);
      final bestRect = tester.getRect(expanded);
      expect(bestRect.overlaps(dueRect), isFalse);
      expect(bestRect.top, greaterThanOrEqualTo(dueRect.bottom));
    }
    // The pill band owns the EMV chip's spot: stack faces hide the
    // decorative chip/contactless so the best-use pill can never draw
    // over it at narrow widths or large text.
    final faces = tester
        .widgetList<CreditCardVisual>(find.byType(CreditCardVisual))
        .where((w) => w.stackedHeader);
    expect(faces, isNotEmpty);
    expect(faces.every((w) => w.hideChip), isTrue);
    // Bank mark present on every stacked face (logo or honest monogram).
    expect(
      find.byWidgetPredicate(
        (w) =>
            w.key == const Key('bank_logo') || w.key == const Key('bank_mark'),
      ),
      findsWidgets,
    );
  });
}
