import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/month_review.dart';
import 'package:pulse/core/engine/rewards.dart';

CardSpec flat(double rate, {double? cap}) => CardSpec(
  unit: 'cashback',
  pointValueAed: 1,
  baseRate: rate,
  rules: const [],
  excludedCategories: const {},
  minMonthlySpendMinor: 0,
  totalCapUnits: cap,
);

ReviewSpend pay(String card, int day, int aed, {String m = 'Shop'}) =>
    ReviewSpend(
      cardId: card,
      date: CalDate(2026, 11, day),
      spend: Spend(aed * 100, 'other', m.toLowerCase()),
      merchant: m,
    );

void main() {
  final a = ReviewCard(id: 'a', title: 'Alpha', spec: flat(0.01));
  final b = ReviewCard(id: 'b', title: 'Beta', spec: flat(0.05), order: 1);

  test('no cards: empty review', () {
    final r = reviewMonth(cards: const [], spends: [pay('a', 1, 100)]);
    expect(r.hasCards, isFalse);
    expect(r.earnedMinor, 0);
  });

  test('earned adds up per card; a single card can miss nothing', () {
    final r = reviewMonth(cards: [a], spends: [pay('a', 1, 1000)]);
    expect(r.earnedMinor, 1000);
    expect(r.missedMinor, 0);
    expect(r.checked, 0);
  });

  test('paying with the worse card counts the gap as missed', () {
    final r = reviewMonth(
      cards: [a, b],
      spends: [pay('a', 1, 1000, m: 'Spinneys')],
    );
    expect(r.earnedMinor, 1000);
    expect(r.missedMinor, 4000);
    expect(r.checked, 1);
    expect(r.missed.single.bestTitle, 'Beta');
    expect(r.missed.single.merchant, 'Spinneys');
  });

  test('the best card used: nothing missed; ties are never misses', () {
    final r = reviewMonth(
      cards: [
        b,
        ReviewCard(id: 'c', title: 'Twin', spec: flat(0.05), order: 2),
      ],
      spends: [pay('c', 2, 500), pay('b', 3, 500)],
    );
    expect(r.missedMinor, 0);
    expect(r.checked, 2);
  });

  test('a cap used up earlier in the month makes the other card best', () {
    final capped = ReviewCard(
      id: 'b',
      title: 'Beta',
      spec: flat(0.05, cap: 10),
    );
    final r = reviewMonth(
      cards: [a, capped],
      spends: [pay('b', 1, 1000), pay('b', 2, 1000)],
    );
    // First payment earns the 10 cap; the second would earn 1% on Alpha.
    expect(r.cards.firstWhere((c) => c.id == 'b').earnedMinor, 1000);
    expect(r.missed.single.bestTitle, 'Alpha');
    expect(r.missed.single.missedMinor, 1000);
  });

  test('sub-dirham misses are ignored; unverified terms flag an estimate', () {
    final r = reviewMonth(
      cards: [
        ReviewCard(id: 'a', title: 'Alpha', spec: flat(0.01), unverified: true),
        b,
      ],
      spends: [pay('a', 1, 10)],
    );
    expect(r.missedMinor, 0);
    expect(r.estimated, isTrue);
  });

  test('only payments inside a card statement cycle count for that card', () {
    final cyc = ReviewCard(
      id: 'a',
      title: 'Alpha',
      spec: flat(0.01),
      from: const CalDate(2026, 11, 10),
      to: const CalDate(2026, 12, 9),
    );
    final r = reviewMonth(
      cards: [cyc],
      spends: [pay('a', 5, 1000), pay('a', 12, 1000)],
    );
    expect(r.earnedMinor, 1000);
    expect(r.cards.single.spendMinor, 100000);
  });

  test('a cap resets with the cycle, not the calendar month', () {
    final capped = ReviewCard(
      id: 'a',
      title: 'Alpha',
      spec: flat(0.05, cap: 10),
      from: const CalDate(2026, 11, 20),
      to: const CalDate(2026, 12, 19),
    );
    // Two payments that hit the cap in one cycle: only AED 10 earned.
    final r = reviewMonth(
      cards: [capped],
      spends: [pay('a', 21, 1000), pay('a', 25, 1000)],
    );
    expect(r.earnedMinor, 1000);
  });
}
