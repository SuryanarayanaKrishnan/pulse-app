import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/card_face_summary.dart';
import 'package:pulse/features/cards/card_face_strip.dart';

void main() {
  testWidgets(
    'stack header: logo/issuer/product/due never overlap, fits peek',
    (tester) async {
      const summary = CardFaceSummary(
        state: CardDueState.dueSoon,
        dueChip: 'Due in 15d · AED 9,800',
        minLabel: 'Min on statement',
        capRing: 0.4,
        capLabel: 'No cap',
        bestFor: ['Dining', 'Fuel', 'Travel'],
        utilisation: 0.06,
        benefitReady: true,
        semantics: 'synthetic',
      );
      PulseTheme.useGoogleFonts = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: PulseTheme.light,
          home: const Scaffold(
            body: SizedBox(
              width: 360,
              child: CardFaceStrip(
                summary: summary,
                issuer: 'Emirates NBD',
                product: 'Skywards Infinite',
                expanded: true,
              ),
            ),
          ),
        ),
      );
      final issuer = tester.getRect(find.text('Emirates NBD'));
      final product = tester.getRect(find.text('Skywards Infinite'));
      final due = tester.getRect(find.byKey(const Key('card_face_due_chip')));
      final expanded = tester.getRect(
        find.byKey(const Key('card_face_expanded')),
      );
      expect(issuer.overlaps(due), isFalse);
      expect(product.overlaps(due), isFalse);
      expect(issuer.bottom, lessThanOrEqualTo(product.top + 1));
      expect(product.bottom, lessThan(expanded.top));
      // Header row (peek zone) fits the 58pt stack peek.
      expect(product.bottom, lessThanOrEqualTo(58));
      // Expanded line ends above the reserved-mode chip zone (~97pt).
      expect(expanded.bottom, lessThan(97));
    },
  );
}
