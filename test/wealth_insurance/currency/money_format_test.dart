import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/utils/money_format.dart';

void main() {
  group('INR uses Indian grouping', () {
    test('lakh and crore', () {
      expect(formatMoney(45000000, 'INR'), '₹4,50,000');
      expect(formatMoney(500000000, 'INR'), '₹50,00,000');
      expect(formatMoney(1250000000, 'INR'), '₹1,25,00,000');
      expect(formatMoney(99900, 'INR'), '₹999');
      expect(formatMoney(123450, 'INR'), '₹1,234.50');
    });

    test('negatives and zero', () {
      expect(formatMoney(-45000000, 'INR'), '-₹4,50,000');
      expect(formatMoney(0, 'INR'), '₹0');
      expect(formatMoney(-1250000000, 'INR', compact: true), '-₹1.25 Cr');
    });

    test('compact reads in lakh and crore', () {
      expect(formatMoney(45000000, 'INR', compact: true), '₹4.5 L');
      expect(formatMoney(1250000000, 'INR', compact: true), '₹1.25 Cr');
      expect(formatMoney(10000000000, 'INR', compact: true), '₹10 Cr');
      expect(formatMoney(5000000, 'INR', compact: true), '₹50,000');
    });

    test('lower case codes work too', () {
      expect(formatMoney(45000000, 'inr'), '₹4,50,000');
    });
  });

  group('AED follows the app', () {
    test('whole and with fils', () {
      expect(formatMoney(450000, 'AED'), 'AED 4,500');
      expect(formatMoney(123450, 'AED'), 'AED 1,234.50');
      expect(formatMoney(500000000, 'AED'), 'AED 5,000,000');
    });

    test('negatives and zero', () {
      expect(formatMoney(-450000, 'AED'), '-AED 4,500');
      expect(formatMoney(0, 'AED'), 'AED 0');
    });

    test('compact', () {
      expect(formatMoney(120000000, 'AED', compact: true), 'AED 1.2M');
      expect(formatMoney(-120000000, 'AED', compact: true), '-AED 1.2M');
    });
  });

  test('other currencies show their code', () {
    expect(formatMoney(123400, 'USD'), 'USD 1,234');
    expect(formatMoney(-5, 'EUR'), '-EUR 0.05');
  });

  test('labels for amount fields', () {
    expect(currencyLabel('INR'), '₹');
    expect(currencyLabel('AED'), 'AED');
  });
}
