import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/prices.dart';

PriceQuote _fx(String ccy, double aedPerUnit) => PriceQuote(
  symbol: 'FX_${ccy}_AED',
  price: aedPerUnit,
  fetchedAt: DateTime.utc(2026, 12, 22),
);

void main() {
  final book = PriceBook([_fx('INR', 0.044), _fx('EUR', 4.0)]);

  test('same currency is always 1, even with no rate', () {
    expect(book.fxTo('AED', 'AED'), 1.0);
    expect(book.fxTo('INR', 'INR'), 1.0);
    expect(book.fxTo('JPY', 'JPY'), 1.0);
    expect(book.fxTo('inr', 'INR'), 1.0);
  });

  test('to and from AED match fx', () {
    expect(book.fxTo('INR', 'AED'), closeTo(0.044, 1e-12));
    expect(book.fxTo('AED', 'INR'), closeTo(1 / 0.044, 1e-9));
    expect(book.fxTo('USD', 'AED'), PriceBook.usdPeg);
  });

  test('crosses two foreign currencies through AED', () {
    expect(book.fxTo('EUR', 'INR'), closeTo(4.0 / 0.044, 1e-9));
    expect(book.fxTo('USD', 'INR'), closeTo(PriceBook.usdPeg / 0.044, 1e-9));
    expect(book.fxTo('INR', 'EUR'), closeTo(0.044 / 4.0, 1e-12));
  });

  test('a round trip comes back to 1', () {
    final there = book.fxTo('AED', 'INR')!;
    final back = book.fxTo('INR', 'AED')!;
    expect(there * back, closeTo(1, 1e-12));
  });

  test('null when either side has no rate', () {
    expect(book.fxTo('JPY', 'AED'), isNull);
    expect(book.fxTo('AED', 'JPY'), isNull);
    expect(book.fxTo('JPY', 'INR'), isNull);
    expect(PriceBook([]).fxTo('INR', 'AED'), isNull);
    expect(PriceBook([]).fxTo('AED', 'INR'), isNull);
  });

  test('the bundled book can price INR both ways', () {
    final b = bundledPriceBook();
    expect(b.fxTo('INR', 'AED'), 0.0425);
    expect(b.fxTo('AED', 'INR'), closeTo(1 / 0.0425, 1e-9));
  });
}
