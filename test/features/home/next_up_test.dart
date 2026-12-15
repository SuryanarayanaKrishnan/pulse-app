import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/features/home/home_pocket.dart';

void main() {
  const today = CalDate(2026, 12, 15);

  test('subscriptions and payday in date order, soonest first, at most 3', () {
    final items = nextUpItems(
      cards: const [],
      subscriptions: const [
        (
          merchant: 'Netflix',
          cadence: 'monthly',
          amountMinor: 5500,
          nextOn: CalDate(2027, 1, 15),
        ),
        (
          merchant: 'Spotify',
          cadence: 'monthly',
          amountMinor: 2199,
          nextOn: CalDate(2026, 12, 18),
        ),
        // Already past, and too far ahead: left out.
        (
          merchant: 'Old',
          cadence: 'monthly',
          amountMinor: 100,
          nextOn: CalDate(2026, 12, 1),
        ),
        (
          merchant: 'Far',
          cadence: 'yearly',
          amountMinor: 100,
          nextOn: CalDate(2027, 6, 1),
        ),
      ],
      today: today,
      payday: const CalDate(2026, 12, 25),
      salary: 18000,
    );
    expect([for (final i in items) i.title], ['Spotify', 'Payday', 'Netflix']);
    expect(items[0].amount, 21.99);
    expect(items[1].kind, NextUpKind.payday);
    expect(items[1].amount, 18000);
  });

  test('payday with no salary typed in carries no amount', () {
    final items = nextUpItems(
      cards: const [],
      subscriptions: const [],
      today: today,
      payday: const CalDate(2026, 12, 25),
    );
    expect(items.single.amount, isNull);
  });
}
