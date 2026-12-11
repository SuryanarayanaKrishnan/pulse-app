import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Color;
import 'package:pulse/core/engine/cap_tracker.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/data/card_glance.dart';
import 'package:pulse/data/models.dart';

CreditCard card(
  String id, {
  DateTime? due,
  bool hasDue = true,
  double earned = 0,
  double statement = 1000,
}) => CreditCard(
  id: id,
  issuer: 'Bank',
  name: id,
  last4: '0000',
  network: CardNetwork.visa,
  gradient: const [Color(0xFF000000), Color(0xFF111111)],
  limit: 10000,
  balance: statement,
  dueDate: due ?? DateTime(2026, 12, 20),
  minDue: 100,
  rewardsLabel: 'Cashback',
  rewardPoints: 0,
  rewardValueAed: earned,
  categoryRates: const {},
  statementBalance: statement,
  hasDueDate: hasDue,
);

CapMeter meter({
  required double cap,
  required double earned,
  bool total = false,
  String label = 'Groceries',
}) => CapMeter(
  id: label,
  label: label,
  isTotal: total,
  capAed: cap,
  earnedAed: earned,
  rate: 0.05,
  spentAed: earned * 20,
  categories: const {'groceries'},
  approxSpend: false,
  isCashback: true,
);

CardCapStatus status(String id, double earned, List<CapMeter> meters) =>
    CardCapStatus(
      cardId: id,
      title: id,
      cycleStart: const CalDate(2026, 12, 1),
      cycleEnd: const CalDate(2026, 12, 31),
      basis: CycleBasis.calendar,
      spendAed: earned * 20,
      earnedAed: earned,
      meters: meters,
    );

void main() {
  final today = DateTime(2026, 12, 12);

  test('cards due soonest come first, then undated cards by earnings', () {
    final list = cardGlances(
      cards: [
        card('late', due: DateTime(2026, 12, 30)),
        card('none-low', hasDue: false, earned: 5),
        card('soon', due: DateTime(2026, 12, 14)),
        card('none-high', hasDue: false, earned: 50),
        card('overdue', due: DateTime(2026, 12, 10)),
      ],
      today: today,
    );
    expect(list.map((g) => g.card.id), [
      'overdue',
      'soon',
      'late',
      'none-high',
      'none-low',
    ]);
    expect(list.first.due!.overdue, isTrue);
    expect(list[1].due!.daysLeft, 2);
    expect(list[1].due!.urgent, isTrue);
    expect(list[3].due, isNull);
  });

  test('cards due the same day put the bigger bill first', () {
    final day = DateTime(2027, 1, 5);
    final list = cardGlances(
      cards: [
        card('small', due: day, statement: 1250),
        card('big', due: day, statement: 9800),
        card('mid', due: day, statement: 4200),
      ],
      today: today,
    );
    expect(list.map((g) => g.card.id), ['big', 'mid', 'small']);
  });

  test('earnings and the tightest cap come from the cycle status', () {
    final list = cardGlances(
      cards: [card('a', earned: 999)],
      caps: [
        status('a', 70, [
          meter(cap: 150, earned: 61),
          meter(cap: 50, earned: 45, label: 'Dining'),
        ]),
      ],
      today: today,
    );
    final g = list.single;
    expect(g.earnedAed, 70, reason: 'cycle status beats the card figure');
    expect(g.capAed, 50);
    expect(g.capLeftAed, closeTo(5, 1e-9));
    expect(g.capLabel, 'Dining');
    expect(g.capUsed, closeTo(0.9, 1e-9));
    expect(g.nearCap, isTrue);
    expect(g.exhausted, isFalse);
  });

  test('a card-wide cap that is hit marks the card exhausted, no label', () {
    final g = cardGlances(
      cards: [card('a')],
      caps: [
        status('a', 200, [meter(cap: 200, earned: 200, total: true)]),
      ],
      today: today,
    ).single;
    expect(g.exhausted, isTrue);
    expect(g.capLabel, isNull);
    expect(g.capLeftAed, 0);
    expect(g.nearCap, isFalse, reason: 'exhausted is its own state');
  });

  test('no cap status falls back to the card reward value and no cap', () {
    final g = cardGlances(cards: [card('a', earned: 12)], today: today).single;
    expect(g.earnedAed, 12);
    expect(g.hasCap, isFalse);
    expect(g.capUsed, 0);
  });

  test('best-for lists the categories this card wins', () {
    final list = cardGlances(
      cards: [card('a'), card('b')],
      best: const [
        (
          SpendCategory.groceries,
          'Groceries',
          BestCardPick(name: 'a', ratePct: 5, cardId: 'a'),
        ),
        (
          SpendCategory.dining,
          'Dining',
          BestCardPick(name: 'b', ratePct: 3, cardId: 'b'),
        ),
        (
          SpendCategory.transport,
          'Fuel',
          BestCardPick(name: 'a', ratePct: 5, cardId: 'a'),
        ),
        (SpendCategory.travel, 'Travel', null),
      ],
      today: today,
    );
    final a = list.firstWhere((g) => g.card.id == 'a');
    final b = list.firstWhere((g) => g.card.id == 'b');
    expect(a.bestFor, ['Groceries', 'Fuel']);
    expect(b.bestFor, ['Dining']);
  });

  test('totals add earnings, cap room and cards close to a cap', () {
    final list = cardGlances(
      cards: [card('a'), card('b'), card('c', earned: 3)],
      caps: [
        status('a', 40, [meter(cap: 100, earned: 40)]),
        status('b', 95, [meter(cap: 100, earned: 95)]),
      ],
      today: today,
    );
    final t = glanceTotals(list);
    expect(t.earned, 138);
    expect(t.capLeft, 65);
    expect(t.nearCap, 1);
  });

  test('an empty wallet has nothing to show', () {
    expect(cardGlances(cards: const []), isEmpty);
    final t = glanceTotals(const []);
    expect(t.earned, 0);
    expect(t.capLeft, 0);
  });
}
