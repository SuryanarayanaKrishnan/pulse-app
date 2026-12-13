import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/card_face_summary.dart';
import 'package:pulse/data/card_glance.dart';
import 'package:pulse/data/card_util.dart';
import 'package:pulse/data/models.dart';

CreditCard _card({
  double balance = 2340,
  double minDue = 120,
  bool hasDueDate = true,
}) => CreditCard(
  id: 'synthetic',
  issuer: 'Synthetic Bank',
  name: 'Cashback',
  last4: '1234',
  network: CardNetwork.visa,
  gradient: const [Color(0xFF123456), Color(0xFF654321)],
  limit: 10000,
  balance: balance,
  dueDate: DateTime(2026, 12, 20),
  minDue: minDue,
  rewardsLabel: 'Cashback',
  rewardPoints: 0,
  rewardValueAed: 0,
  categoryRates: const {},
  hasDueDate: hasDueDate,
);

CardGlance _glance(
  CreditCard card, {
  int daysLeft = 4,
  double earned = 89,
  double? cap,
  double? capLeft,
  bool exhausted = false,
}) => CardGlance(
  card: card,
  earnedAed: earned,
  due: card.hasDueDate
      ? DueInfo(
          card: card,
          daysLeft: daysLeft,
          payBy: DateTime(2026, 12, 19),
          minDue: card.minDue,
          totalDue: card.totalDue,
          today: DateTime(2026, 12, 16),
        )
      : null,
  capAed: cap,
  capLeftAed: capLeft,
  exhausted: exhausted,
  bestFor: const ['Groceries'],
);

Transaction _tx(String id, {bool income = false, bool refund = false, String? transfer}) =>
    Transaction(
      id: id,
      merchant: 'Synthetic $id',
      amount: 50,
      category: SpendCategory.groceries,
      date: DateTime(2026, 12, 1),
      source: TxSource.manual,
      cardId: 'synthetic',
      accountLabel: '',
      isIncome: income,
      refund: refund,
      transferKind: transfer,
    );

void main() {
  group('cardFaceSummary', () {
    test('due soon chip carries total and minimum', () {
      final s = cardFaceSummary(_glance(_card(), cap: 100, capLeft: 11));
      expect(s.state, CardDueState.dueSoon);
      expect(s.dueChip, 'Due in 4d · AED 2,340');
      expect(s.minLabel, 'Min AED 120');
      expect(s.capRing, closeTo(0.89, 0.001));
      expect(s.capLabel, 'AED 11 cap left');
      expect(s.semantics, contains('best for Groceries'));
    });

    test('overdue, paid up and no due day never invent figures', () {
      expect(
        cardFaceSummary(_glance(_card(), daysLeft: -2)).dueChip,
        'Overdue 2d · AED 2,340',
      );
      final paid = cardFaceSummary(_glance(_card(balance: 0, minDue: 0)));
      expect(paid.state, CardDueState.nothingDue);
      expect(paid.dueChip, 'Paid up');
      expect(paid.minLabel, 'No minimum due');
      final noDay = cardFaceSummary(_glance(_card(hasDueDate: false)));
      expect(noDay.state, CardDueState.noDueDay);
      expect(noDay.dueChip, contains('add due day'));
    });

    test('unknown minimum and cap hit are said plainly', () {
      final s = cardFaceSummary(
        _glance(_card(minDue: 0), cap: 100, capLeft: 0, exhausted: true),
      );
      expect(s.minLabel, 'Min on statement');
      expect(s.capLabel, 'Cap hit');
      expect(s.capRing, 1);
    });

    test('benefit-ready dot is opt-in from benefits data', () {
      expect(cardFaceSummary(_glance(_card())).benefitReady, isFalse);
      final s = cardFaceSummary(_glance(_card()), benefitReady: true);
      expect(s.semantics, contains('benefit is ready'));
    });
  });

  group('filterCardTxs', () {
    final txs = [
      _tx('spend'),
      _tx('refund', refund: true),
      _tx('cashback', income: true),
      _tx('bill', transfer: 'card_bill'),
    ];
    test('spent excludes credits and own transfers', () {
      expect(
        filterCardTxs(txs, CardTxFilter.spent).map((t) => t.id),
        ['spend'],
      );
    });
    test('credits keeps refunds, cashback and bill payments', () {
      expect(filterCardTxs(txs, CardTxFilter.credits).length, 3);
      expect(filterCardTxs(txs, CardTxFilter.all).length, 4);
    });
  });
}
