import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/utils/money.dart';

import 'messy_kit.dart';

/// The sweep's own text checks, and the formats they guard: ₹ in lakh and
/// crore grouping at every size, AED in thousands, and no NaN or Infinity.
void main() {
  group('the checker', () {
    test('accepts lakh and crore grouping and short forms', () {
      for (final t in [
        '₹99,99,99,999',
        '₹1,23,456.50',
        '₹999',
        '₹4.5 L',
        '₹1.25 Cr',
        '₹2,55,18,540 Cr',
        'AED 9,999,999,999.99',
        'AED 1.2B',
        'Claimed AED 1,100, approved AED 0',
      ]) {
        expect(textProblems(t), isEmpty, reason: t);
      }
    });

    test('catches western grouping in ₹, ungrouped amounts and NaN', () {
      for (final t in [
        '₹999,999,999',
        '₹25518540.23 Cr',
        '₹123456',
        'AED 12,34,567',
        'AED 1234567',
        'Value NaN',
        'AED Infinity',
        '∞ left',
      ]) {
        expect(textProblems(t), isNotEmpty, reason: t);
      }
    });
  });

  group('money formats at the extremes', () {
    test('₹ short form groups whole crores from a thousand crore up', () {
      expect(
        Money.fmt(2.551854023e14, 'INR', compact: true),
        '₹2,55,18,540 Cr',
      );
      expect(Money.fmt(1e10, 'INR', compact: true), '₹1,000 Cr');
      expect(Money.fmt(9.994e9, 'INR', compact: true), '₹999.4 Cr');
      expect(Money.fmt(-2.5e13, 'INR', compact: true), '-₹25,00,000 Cr');
      expect(Money.fmt(12500000, 'INR', compact: true), '₹1.25 Cr');
    });

    test('the largest amounts the sweep uses format without NaN', () {
      for (final (v, ccy) in [
        (9999999999.99, 'AED'),
        (999999999.0, 'INR'),
        (0.0, 'AED'),
        (0.0, 'INR'),
        // Net worth with several of the largest holdings.
        (4e11, 'AED'),
        (2.55e14, 'INR'),
      ]) {
        for (final compact in [false, true]) {
          final s = Money.fmt(v, ccy, compact: compact);
          expect(textProblems(s), isEmpty, reason: s);
        }
      }
      expect(Money.fmt(999999999, 'INR'), '₹99,99,99,999.00');
    });
  });
}
