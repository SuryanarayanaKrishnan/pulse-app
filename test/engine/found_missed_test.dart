import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/found_missed.dart';
import 'package:pulse/core/engine/rewards.dart';

/// Synthetic cards and payments only. "Left on the table" for the first
/// look at found history (#337).
void main() {
  // Groceries 5% (optionally capped), everything else 1%.
  CardSpec grocer({double? cap}) => CardSpec(
    unit: 'cashback',
    pointValueAed: 1,
    baseRate: 0.01,
    rules: [
      RuleSpec(
        name: 'Groceries',
        rate: 0.05,
        categories: const {'groceries'},
        capUnits: cap,
      ),
    ],
  );
  const diner = CardSpec(
    unit: 'cashback',
    pointValueAed: 1,
    baseRate: 0.01,
    rules: [
      RuleSpec(name: 'Dining', rate: 0.05, categories: {'dining'}),
    ],
  );
  const nothing = CardSpec(unit: 'cashback', pointValueAed: 1, baseRate: 0);

  List<FoundCard> two({double? cap}) => [
    FoundCard(
      id: 'a',
      title: 'Test Grocer',
      spec: grocer(cap: cap),
    ),
    const FoundCard(id: 'b', title: 'Test Diner', spec: diner, order: 1),
  ];

  FoundCardSpend pay(String card, int day, int aed, String cat) =>
      FoundCardSpend(
        cardId: card,
        date: CalDate(2026, 12, day),
        spend: Spend(aed * 100, cat),
        categoryId: cat,
        categoryLabel: cat == 'groceries'
            ? 'Groceries'
            : cat == 'dining'
            ? 'Dining'
            : 'Other',
      );

  const from = CalDate(2026, 12, 1), to = CalDate(2026, 12, 12);

  test('sums best card minus card used, per category, biggest first', () {
    final r = foundMissedCashback(
      cards: two(),
      spends: [
        // Groceries on the dining card: 50 vs 10 -> 40 missed.
        pay('b', 3, 1000, 'groceries'),
        // Dining on the grocery card: 10 vs 2 -> 8 missed.
        pay('a', 4, 200, 'dining'),
        // Same rate on both: a tie is never a miss.
        pay('a', 5, 300, 'other'),
        // Right card: nothing missed.
        pay('a', 6, 400, 'groceries'),
      ],
      from: from,
      to: to,
    );
    expect(r.totalMinor, 4800);
    expect(r.show, isTrue);
    expect(r.checked, 4);
    expect(
      [for (final c in r.categories) c.categoryLabel],
      ['Groceries', 'Dining'],
    );
    expect(r.categories.first.missedMinor, 4000);
    expect(r.categories.first.payments, 1);
    expect(r.categories.first.bestTitle, 'Test Grocer');
    expect(r.categories.last.bestTitle, 'Test Diner');
  });

  test('nothing with fewer than two cards that earn', () {
    final one = foundMissedCashback(
      cards: [
        FoundCard(id: 'a', title: 'Test Grocer', spec: grocer()),
        const FoundCard(id: 'z', title: 'Test Plain', spec: nothing),
      ],
      spends: [pay('z', 3, 1000, 'groceries')],
      from: from,
      to: to,
    );
    expect(one.show, isFalse);
    expect(one.totalMinor, 0);
    expect(one.checked, 0, reason: 'not even compared: never a guess');
  });

  test('caps used earlier in the cycle count, so no miss is invented', () {
    final r = foundMissedCashback(
      cards: two(cap: 20),
      spends: [
        // Before the window, same cycle: the grocery cap is used up.
        pay('a', 1, 400, 'groceries'),
        // In the window: the capped grocery card earns nothing more, so the
        // dining card was the right choice.
        pay('b', 5, 1000, 'groceries'),
      ],
      from: const CalDate(2026, 12, 2),
      to: to,
    );
    expect(r.totalMinor, 0);
    expect(r.show, isFalse);
  });

  test('payments outside the window and misses under AED 1 are left out', () {
    final r = foundMissedCashback(
      cards: two(),
      spends: [
        pay('b', 13, 1000, 'groceries'), // after the window
        pay('b', 2, 20, 'groceries'), // 1.00 vs 0.20: under AED 1
        pay('x', 3, 1000, 'groceries'), // a card Pulse does not know
      ],
      from: from,
      to: to,
    );
    expect(r.totalMinor, 0);
    expect(r.show, isFalse);
  });

  test('a new statement cycle resets the caps', () {
    final r = foundMissedCashback(
      cards: two(cap: 20),
      spends: [
        pay('a', 1, 400, 'groceries'), // cap used in December
        FoundCardSpend(
          cardId: 'b',
          date: const CalDate(2027, 1, 2),
          spend: const Spend(100000, 'groceries'),
          categoryId: 'groceries',
          categoryLabel: 'Groceries',
        ),
      ],
      from: from,
      to: const CalDate(2027, 1, 5),
    );
    // January: the grocery card has its full AED 20 cap again: 20 vs 10.
    expect(r.totalMinor, 1000);
  });

  test('earnsRewards', () {
    expect(earnsRewards(diner), isTrue);
    expect(earnsRewards(nothing), isFalse);
  });
}
