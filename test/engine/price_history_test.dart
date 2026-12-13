import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/price_history.dart';
import 'package:pulse/core/engine/recurring.dart';

/// Subscription price history (#340), from charges already seen. Every name
/// and amount here is made up.
void main() {
  Charge c(int y, int m, int d, int minor) =>
      Charge(CalDate(y, m, d), minor, 'Example Stream', 'example stream');

  test('no charges, no history', () {
    expect(priceHistory(const []), isEmpty);
  });

  test('one steady price is one point, first seen, all its charges', () {
    final h = priceHistory([
      c(2026, 1, 3, 3900),
      c(2026, 2, 3, 3900),
      c(2026, 3, 3, 3900),
    ]);
    expect(h, hasLength(1));
    expect(h.single.amountMinor, 3900);
    expect(h.single.since, const CalDate(2026, 1, 3));
    expect(h.single.lastOn, const CalDate(2026, 3, 3));
    expect(h.single.count, 3);
    expect(h.single.previousMinor, isNull);
    expect(h.single.changeMinor, isNull);
    expect(h.single.changePct, isNull);
  });

  test('a rise and a fall: newest first, each against the one before', () {
    final h = priceHistory([
      // Out of order on purpose: the engine sorts.
      c(2026, 5, 3, 4900),
      c(2026, 1, 3, 3900),
      c(2026, 2, 3, 3900),
      c(2026, 3, 3, 4500),
      c(2026, 4, 3, 4500),
    ]);
    expect([for (final p in h) p.amountMinor], [4900, 4500, 3900]);
    expect(
      [for (final p in h) p.since],
      const [CalDate(2026, 5, 3), CalDate(2026, 3, 3), CalDate(2026, 1, 3)],
    );
    expect(h[0].changeMinor, 400);
    expect(h[0].changePct, 8.9);
    expect(h[1].changeMinor, 600);
    expect(h[1].changePct, 15.4);
    expect(h[2].changeMinor, isNull);
    final down = priceHistory([c(2026, 1, 3, 5000), c(2026, 2, 3, 4000)]);
    expect(down.first.changeMinor, -1000);
    expect(down.first.changePct, -20);
  });

  test('a foreign-currency wobble inside the tolerance is the same price', () {
    final h = priceHistory([
      c(2026, 1, 3, 3671),
      c(2026, 2, 3, 3690),
      c(2026, 3, 3, 3702),
    ]);
    expect(h, hasLength(1));
    // What it costs now: the latest charge of the run.
    expect(h.single.amountMinor, 3702);
  });

  test('going back to an old price is a new change, not a merge', () {
    final h = priceHistory([
      c(2026, 1, 3, 3900),
      c(2026, 2, 3, 2900),
      c(2026, 3, 3, 3900),
    ]);
    expect([for (final p in h) p.amountMinor], [3900, 2900, 3900]);
    expect(h.first.changeMinor, 1000);
  });

  test('refunds and zero charges are left out', () {
    final h = priceHistory([
      c(2026, 1, 3, 3900),
      c(2026, 1, 9, -3900),
      c(2026, 2, 3, 0),
      c(2026, 3, 3, 3900),
    ]);
    expect(h, hasLength(1));
    expect(h.single.count, 2);
  });

  test('the same charges always give the same history', () {
    final input = [
      c(2026, 3, 3, 4500),
      c(2026, 1, 3, 3900),
      c(2026, 2, 3, 3900),
    ];
    final a = priceHistory(input);
    final b = priceHistory(input.reversed);
    expect(
      [for (final p in a) (p.since, p.amountMinor, p.count)],
      [for (final p in b) (p.since, p.amountMinor, p.count)],
    );
  });

  test('a stepped price is told apart from a bill that moves every time', () {
    final stepped = priceHistory([
      for (var m = 1; m <= 4; m++) c(2026, m, 3, 3900),
      for (var m = 5; m <= 8; m++) c(2026, m, 3, 4900),
    ]);
    expect(pricesStep(stepped), isTrue);
    final utility = priceHistory([
      for (final (m, a) in [(1, 31000), (2, 42000), (3, 28000), (4, 51000)])
        c(2026, m, 3, a),
    ]);
    expect(pricesStep(utility), isFalse);
    expect(pricesStep(const []), isFalse);
  });
}
