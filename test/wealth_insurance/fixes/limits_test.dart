import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/networth.dart';
import 'package:pulse/features/wealth/wealth_widgets.dart';

void main() {
  group('money fields (#611)', () {
    test('take up to one trillion, refuse more', () {
      expect(parseMinor('1,000,000,000,000'), 100000000000000);
      expect(parseMinor('9,999,999,999.99'), 999999999999);
      expect(parseMinor('1000000000000.01'), isNull);
      expect(parseMinor('99999999999999999999'), isNull);
      expect(
        moneyTooBigError('99999999999999999999'),
        'That amount is too big',
      );
      expect(moneyTooBigError('1500'), isNull);
      expect(moneyTooBigError('-5'), isNull);
    });
  });

  group('net worth conversion (#610)', () {
    test('same currency is exact at any size', () {
      const big = 1000000000000000; // AED 10 trillion in fils
      expect(convertMinor(big, 1.0), big);
      final r = computeNetWorth([
        const AssetInput('a', 'AED', big),
        const AssetInput('b', 'AED', big),
      ], []);
      expect(r.totalAssetsMinor, 2 * big);
    });

    test('big amounts convert without overflowing', () {
      // ₹10 trillion at 0.044 AED per rupee.
      expect(convertMinor(100000000000000000, 0.044), 4400000000000000);
      // AED 92 billion and up used to wrap past int64.
      expect(convertMinor(9300000000000, 0.25), 2325000000000);
    });

    test('small amounts still round half to even, as before', () {
      expect(convertMinor(1, 0.5), 0);
      expect(convertMinor(3, 0.5), 2);
      expect(convertMinor(100, 0.0435), 4);
      expect(convertMinor(10000, 3.6725), 36725);
    });
  });
}
