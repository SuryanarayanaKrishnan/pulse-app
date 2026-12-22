import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/utils/money.dart';

void main() {
  final values = <num>[
    0,
    0.004,
    0.5,
    1,
    9.99,
    45,
    999.5,
    1000,
    1234.5,
    99999.99,
    100000,
    123456.78,
    1000000,
    1234567.891,
    99999999,
    1e9,
    2.5e12,
  ];

  group('AED is identical to Money.aed', () {
    test('across a range of values, signs and options', () {
      for (final v in [...values, for (final x in values) -x]) {
        for (final decimals in [true, false]) {
          for (final sign in [true, false]) {
            expect(
              Money.fmt(v, 'AED', decimals: decimals, sign: sign),
              Money.aed(v, decimals: decimals, sign: sign),
              reason: '$v decimals=$decimals sign=$sign',
            );
          }
        }
        expect(Money.fmt(v, 'aed'), Money.aed(v));
      }
    });

    test('compact matches aedCompact', () {
      for (final v in [...values, for (final x in values) -x]) {
        expect(Money.fmt(v, 'AED', compact: true), Money.aedCompact(v));
      }
      expect(Money.fmt(1200000, 'AED', compact: true), 'AED 1.2M');
    });
  });

  group('INR', () {
    test('uses the rupee sign and lakh and crore grouping', () {
      expect(Money.fmt(0, 'INR'), '₹0.00');
      expect(Money.fmt(45, 'INR'), '₹45.00');
      expect(Money.fmt(1234.5, 'INR'), '₹1,234.50');
      expect(Money.fmt(99999.99, 'INR'), '₹99,999.99');
      expect(Money.fmt(100000, 'INR'), '₹1,00,000.00');
      expect(Money.fmt(123456.78, 'INR'), '₹1,23,456.78');
      expect(Money.fmt(12345678.9, 'INR'), '₹1,23,45,678.90');
      expect(Money.fmt(1000000000, 'INR'), '₹1,00,00,00,000.00');
    });

    test('whole rupees', () {
      expect(Money.fmt(123456.78, 'INR', decimals: false), '₹1,23,457');
      expect(Money.fmt(0, 'INR', decimals: false), '₹0');
    });

    test('negatives and signs', () {
      expect(Money.fmt(-1234.5, 'INR'), '-₹1,234.50');
      expect(Money.fmt(-123456, 'INR', decimals: false), '-₹1,23,456');
      expect(Money.fmt(500, 'INR', sign: true), '+₹500.00');
      expect(Money.fmt(0, 'INR', sign: true), '₹0.00');
      expect(Money.fmt(-500, 'INR', sign: true), '-₹500.00');
    });

    test('compact lakh and crore', () {
      expect(Money.fmt(450000, 'INR', compact: true), '₹4.5 L');
      expect(Money.fmt(12500000, 'INR', compact: true), '₹1.25 Cr');
      expect(Money.fmt(100000, 'INR', compact: true), '₹1 L');
      expect(Money.fmt(1234567, 'INR', compact: true), '₹12.35 L');
      expect(Money.fmt(10000000, 'INR', compact: true), '₹1 Cr');
      expect(Money.fmt(2500000000, 'INR', compact: true), '₹250 Cr');
      expect(Money.fmt(-450000, 'INR', compact: true), '-₹4.5 L');
      expect(Money.fmt(450000, 'INR', compact: true, sign: true), '+₹4.5 L');
    });

    test('compact below a lakh is the whole amount', () {
      expect(Money.fmt(0, 'INR', compact: true), '₹0');
      expect(Money.fmt(950, 'INR', compact: true), '₹950');
      expect(Money.fmt(45000, 'INR', compact: true), '₹45,000');
      expect(Money.fmt(99999.4, 'INR', compact: true), '₹99,999');
    });

    test('compact promotes on the rounded figure', () {
      expect(Money.fmt(99999.6, 'INR', compact: true), '₹1 L');
      expect(Money.fmt(9999999, 'INR', compact: true), '₹1 Cr');
      expect(Money.fmt(9994000, 'INR', compact: true), '₹99.94 L');
    });
  });

  test('other currencies read like AED with their own code', () {
    expect(Money.fmt(1234.5, 'USD'), 'USD 1,234.50');
    expect(Money.fmt(-10, 'eur', decimals: false), '-EUR 10');
    expect(Money.fmt(1200000, 'USD', compact: true), 'USD 1.2M');
  });

  test('symbolFor', () {
    expect(Money.symbolFor('INR'), '₹');
    expect(Money.symbolFor('aed'), 'AED');
  });

  test('Money.aed itself is unchanged', () {
    expect(Money.aed(1234.5), 'AED 1,234.50');
    expect(Money.aed(-45), '-AED 45.00');
    expect(Money.aed(45, sign: true), '+AED 45.00');
    expect(Money.aedCompact(1200000), 'AED 1.2M');
  });
}
