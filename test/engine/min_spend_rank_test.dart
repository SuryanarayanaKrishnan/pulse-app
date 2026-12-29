import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/cap_tracker.dart';
import 'package:pulse/core/engine/card_value.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/found_missed.dart';
import 'package:pulse/core/engine/next_best.dart';
import 'package:pulse/core/engine/rewards.dart';
import 'package:pulse/core/engine/which_card.dart';
import 'package:pulse/core/utils/money.dart';

/// #733: a card pays nothing in a month that misses its minimum spend, so it
/// ranks on what it will really earn. Synthetic cards only.
CardSpec _spec(double groceries, {double base = 0.01, int min = 0}) => CardSpec(
  unit: 'cashback',
  pointValueAed: 1,
  baseRate: base,
  minMonthlySpendMinor: min,
  rules: [
    RuleSpec(
      name: 'Groceries',
      rate: groceries,
      categories: const {'groceries'},
    ),
  ],
);

RankableCard _card(
  String id,
  CardSpec spec, {
  int spent = 0,
  int? pace,
  int order = 0,
}) => RankableCard(
  id: id,
  title: id,
  spec: spec,
  state: computeCycle(spec, [if (spent > 0) Spend(spent, 'dining')]),
  projectedSpendMinor: pace,
  createdOrder: order,
);

void main() {
  final gated = _spec(0.05, min: 300000);
  final plain = _spec(0.02);

  test('met, likely by this purchase, likely by pace, or short', () {
    MinSpendState at(int spent, {int buy = 0, int? pace}) => minSpendOf(
      gated,
      computeCycle(gated, [if (spent > 0) Spend(spent)]),
      purchaseMinor: buy,
      projectedMinor: pace,
    ).state;
    expect(at(300000), MinSpendState.met);
    expect(at(250000, buy: 50000), MinSpendState.likely);
    expect(at(100000, pace: 310000), MinSpendState.likely);
    expect(at(100000, pace: 290000), MinSpendState.short);
    expect(at(0), MinSpendState.short);
    expect(minSpendOf(plain, CycleResult()).state, MinSpendState.none);
  });

  test('pace needs five days and three payments', () {
    int? pace(int day, int n) => paceSpendMinor(
      spentMinor: 100000,
      payments: n,
      start: const CalDate(2026, 12, 1),
      end: const CalDate(2026, 12, 31),
      today: CalDate(2026, 12, day),
    );
    expect(pace(10, 3), 310000);
    expect(pace(4, 9), isNull);
    expect(pace(10, 2), isNull);
  });

  test('the ranking puts the card that really earns first', () {
    List<RankedCard> rank(RankableCard a) => rankCards(
      [a, _card('plain', plain, order: 1)],
      category: 'groceries',
      amountMinor: 10000,
    );
    final short = rank(_card('gated', gated));
    expect(short.first.card.id, 'plain');
    expect(short.last.worthMinor, 0);
    expect(rank(_card('gated', gated, spent: 300000)).first.card.id, 'gated');
    expect(rank(_card('gated', gated, pace: 400000)).first.card.id, 'gated');
  });

  group('which card', () {
    CheckoutAdvice advise(List<RankableCard> held, {int amount = 0}) =>
        adviseCheckout(
          held: held,
          statuses: const <CardCapStatus>[],
          category: 'groceries',
          amountMinor: amount,
        );

    test('a short card goes last and says why', () {
      final a = advise([
        _card('gated', gated, spent: 60000),
        _card('plain', plain, order: 1),
      ]);
      expect(a.best!.cardId, 'plain');
      expect(a.others.single.minLeftMinor, 240000);
      expect(
        a.others.single.reason,
        startsWith(
          'Earns nothing this month until you spend AED 2,400 more on it',
        ),
      );
    });

    test('when only a short card is held, the pick itself says so', () {
      final best = advise([_card('gated', gated)]).best!;
      expect(best.minShort, isTrue);
      expect(best.worthMinor, 0);
      expect(best.reason, contains('AED 3,000 more'));
    });

    test('a purchase that reaches the minimum counts', () {
      final best = advise([
        _card('gated', gated, spent: 260000),
        _card('plain', plain, order: 1),
      ], amount: 50000).best!;
      expect(best.cardId, 'gated');
      expect(best.minShort, isFalse);
      expect(
        best.caveat,
        'This payment reaches the AED 3,000 it needs this month',
      );
    });
  });

  test('a card out of its minimum\'s reach is never a missed cashback', () {
    const from = CalDate(2026, 12, 1), to = CalDate(2026, 12, 20);
    FoundMissed missed(int onGated) => foundMissedCashback(
      cards: [
        FoundCard(id: 'gated', title: 'gated', spec: gated),
        FoundCard(id: 'plain', title: 'plain', spec: plain, order: 1),
      ],
      spends: [
        FoundCardSpend(
          cardId: 'plain',
          date: const CalDate(2026, 12, 3),
          spend: const Spend(50000, 'groceries'),
          categoryId: 'groceries',
          categoryLabel: 'Groceries',
        ),
        FoundCardSpend(
          cardId: 'gated',
          date: const CalDate(2026, 12, 9),
          spend: Spend(onGated, 'other'),
          categoryId: 'other',
          categoryLabel: 'Other',
        ),
      ],
      from: from,
      to: to,
    );
    // AED 200 on it all month: it would have paid nothing.
    expect(
      missed(20000).categories.where((c) => c.categoryId == 'groceries'),
      isEmpty,
    );
    // Its month did pass AED 3,000: 5% instead of 2% on AED 500.
    expect(
      missed(300000).categories
          .firstWhere((c) => c.categoryId == 'groceries')
          .missedMinor,
      1500,
    );
    expect(
      checkCard(
        paidCardId: 'plain',
        before: [_card('gated', gated), _card('plain', plain, order: 1)],
        spend: const Spend(50000, 'groceries'),
      )!.right,
      isTrue,
    );
  });

  group('the month split', () {
    NextBestPlan plan(List<RankableCard> held, Map<String, int> spend) =>
        rankNextBest(
          forecast: SpendForecast(
            remainingMinor: spend,
            basis: ForecastBasis.history,
            cycles: 3,
            volatile: false,
            confidence: ForecastConfidence.medium,
            note: 'Based on your last 3 months of spending',
          ),
          held: held,
          catalog: const [],
        );

    test('pushes a card over its minimum when that earns more', () {
      final p = plan(
        [_card('gated', gated), _card('plain', plain, order: 1)],
        const {'groceries': 200000, 'dining': 120000},
      );
      // 5% of 2,000 + 1% of 1,200 beats 2% of 2,000 + 1% of 1,200.
      expect(p.pushes.single.card.id, 'gated');
      expect(p.pushes.single.leftMinor, 300000);
      expect(p.outOfReach, isEmpty);
      expect(p.heldValueMinor, 11200);
      expect(p.heldByCategory['dining']!.card.id, 'gated');
    });

    test('leaves out a card whose minimum cannot be reached', () {
      final p = plan(
        [_card('gated', gated), _card('plain', plain, order: 1)],
        const {'groceries': 100000},
      );
      expect(p.pushes, isEmpty);
      expect(p.outOfReach.single.card.id, 'gated');
      expect(p.heldByCategory['groceries']!.card.id, 'plain');
      expect(p.heldValueMinor, 2000);
    });

    test('no push when it would earn less in all', () {
      final weak = _spec(0.021, base: 0, min: 300000);
      final p = plan(
        [
          _card('weak', weak),
          _card('plain', _spec(0.02, base: 0.02), order: 1),
        ],
        const {'groceries': 200000, 'dining': 150000},
      );
      expect(p.pushes, isEmpty);
      expect(p.outOfReach.single.card.id, 'weak');
    });
  });

  test('whole lines add up to the whole total', () {
    for (final parts in [
      [12.5, 12.5, 12.5],
      [40.4, 20.4, 7.4, 11.6],
      [0.4, 0.4],
      <double>[],
    ]) {
      final total = parts.fold(0.0, (a, b) => a + b).round();
      expect(Money.wholeLines(parts).fold(0, (a, b) => a + b), total);
    }
  });
}
