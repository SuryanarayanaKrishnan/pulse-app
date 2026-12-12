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

    test('descriptor noise does not change identity', () {
      expect(
        merchantMonogram('POS CARREFOUR DUBAI AE 0123'),
        merchantMonogram('Carrefour'),
      );
    });
  });
}
