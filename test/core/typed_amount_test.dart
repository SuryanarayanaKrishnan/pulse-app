import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/utils/money.dart';

/// Muse #283: a typed or pasted amount must not lose its decimal comma.
void main() {
  final cases = <String, double?>{
    '45': 45,
    '45.50': 45.5,
    '45,50': 45.5,
    '45,5': 45.5,
    '1,234': 1234,
    '12,345,678': 12345678,
    '1,234.50': 1234.5,
    '1.234,50': 1234.5,
    '1.234.567': 1234567,
    'AED 99.99': 99.99,
    '99,99 AED': 99.99,
    '٤٥٫٥٠': 45.5,
    '۱۲۰': 120,
    '0': null,
    '-45': null,
    '': null,
    'abc': null,
    '1.2.3': null,
  };
  for (final e in cases.entries) {
    test('"${e.key}"', () => expect(Money.parseTyped(e.key), e.value));
  }
  test('zero only when allowed', () {
    expect(Money.parseTyped('0', allowZero: true), 0);
    expect(Money.parseTyped('0,00', allowZero: true), 0);
    expect(Money.parseTyped('-1', allowZero: true), isNull);
  });
}
