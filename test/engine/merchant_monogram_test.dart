import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/merchant_monogram.dart';

void main() {
  group('merchantMonogram (synthetic)', () {
    test('single-word merchant gives one initial', () {
      expect(merchantMonogram('CARREFOUR MOE DUBAI AE').initials, 'C');
      expect(merchantMonogram('Noon').initials, 'N');
    });

    test('two-word merchant gives two initials', () {
      expect(merchantMonogram('Vox Cinemas').initials, 'VC');
      expect(merchantMonogram('Talabat Mart').initials, 'TM');
    });

    test('noise words never contribute initials', () {
      expect(merchantMonogram('The Coffee Club UAE').initials, 'CC');
    });

    test('symbols and empty names are safe', () {
      expect(merchantMonogram('e&').initials, 'E');
      expect(merchantMonogram('').initials, '?');
      expect(merchantMonogram('***').initials, '?');
    });

    test('colour is stable for the same merchant, in palette range', () {
      final a = merchantMonogram('CARREFOUR MOE');
      final b = merchantMonogram('Carrefour');
      expect(a.colourIndex, b.colourIndex);
      expect(a.colourIndex, inInclusiveRange(0, 7));
    });

    test('colours spread across the palette, not two or three', () {
      // Synthetic list of common merchant names.
      const names = [
        'Talabat',
        'Carrefour',
        'Noon',
        'Salik',
        'Starbucks',
        'DEWA',
        'Spinneys',
        'Careem',
        'Rent',
        'Emirates',
        'Lulu',
        'Amazon',
        'ADNOC',
        'ENOC',
        'Netflix',
        'du',
        'Etisalat',
        'IKEA',
        'Uber',
        'Deliveroo',
      ];
      final used = {for (final n in names) merchantMonogram(n).colourIndex};
      expect(used.length, greaterThanOrEqualTo(6));
    });

    test('Arabic names wear Arabic initials, never ?', () {
      expect(merchantMonogram('بيت المندي').initials, 'با');
      expect(merchantMonogram('البيك').initials, 'ا');
    });

    test('descriptor noise does not change identity', () {
      expect(
        merchantMonogram('POS CARREFOUR DUBAI AE 0123'),
        merchantMonogram('Carrefour'),
      );
    });
  });
}
