import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/card_choice.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/found_missed.dart';
import 'package:pulse/core/engine/month_review.dart';
import 'package:pulse/core/engine/rewards.dart';
import 'package:pulse/core/engine/which_card.dart';

/// Money that moves is never a card question (#734). Synthetic only.
void main() {
  CardSpec spec(double rate) =>
      parseStructure({'unit': 'cashback', 'base_rate': rate, 'rules': []});

  test('transfers, remittances, cash out and bills are not purchases', () {
    for (final m in [
      'Bank transfer',
      'Transfer to India',
      'IPI TRANSFER 00123',
      'Money to mum',
      'ATM Withdrawal',
      'Cash advance',
      'Western Union',
      'Al Ansari Exchange',
      'Wise',
      'TRF 123',
    ]) {
      expect(isCardPurchase(merchant: m), isFalse, reason: m);
    }
    for (final c in [
      'transfer',
      'family',
      'savings',
      'cc_payment',
      'fees',
      'salary',
    ]) {
      expect(isCardPurchase(category: c), isFalse, reason: c);
    }
  });

  test('shops stay purchases, also with a near name', () {
    for (final m in [
      'Carrefour',
      'Lulu Hypermarket',
      'Airport Transfer Taxi',
      'Matmaster',
      'Likewise Cafe',
      'Moneyball Books',
      '',
      null,
    ]) {
      expect(isCardPurchase(merchant: m), isTrue, reason: '$m');
    }
    expect(isCardPurchase(category: 'dining', merchant: 'Cafe'), isTrue);
    expect(isCardPurchase(category: 'other'), isTrue);
  });

  const day = CalDate(2026, 12, 5);
  const from = CalDate(2026, 12, 1);

  FoundMissed missed(List<Spend> spends) => foundMissedCashback(
    cards: [
      FoundCard(id: 'low', title: 'Low', spec: spec(0.005), order: 0),
      FoundCard(id: 'high', title: 'High', spec: spec(0.05), order: 1),
    ],
    spends: [
      for (final s in spends)
        FoundCardSpend(
          cardId: 'low',
          date: day,
          spend: s,
          categoryId: s.category ?? 'other',
          categoryLabel: 'x',
        ),
    ],
    from: from,
    to: day,
  );

  test('missed cashback counts the shop and never the transfer', () {
    const shop = Spend(10000, 'dining', 'cafe');
    final only = missed([shop]);
    expect(only.totalMinor, 450);
    final both = missed([
      shop,
      const Spend(210000, 'transfer', 'bank transfer'),
      const Spend(100000, 'other', 'atm withdrawal'),
      const Spend(100000, 'family', 'western union'),
    ]);
    expect(both.totalMinor, 450);
    expect(both.checked, 1);
  });

  test('the monthly review does not call a transfer a miss', () {
    final r = reviewMonth(
      cards: [
        ReviewCard(id: 'low', title: 'Low', spec: spec(0.005), order: 0),
        ReviewCard(id: 'high', title: 'High', spec: spec(0.05), order: 1),
      ],
      spends: const [
        ReviewSpend(
          cardId: 'low',
          date: day,
          spend: Spend(210000, 'other', 'bank transfer'),
          merchant: 'Bank transfer',
        ),
      ],
    );
    expect(r.missed, isEmpty);
    expect(r.checked, 0);
  });

  test('the checkout answer has no card for a transfer', () {
    final held = [
      RankableCard(
        id: 'high',
        title: 'High',
        spec: spec(0.05),
        state: CycleResult(),
      ),
    ];
    CheckoutAdvice ask(String merchant) => adviseCheckout(
      held: held,
      statuses: const [],
      category: 'other',
      merchant: merchant,
      amountMinor: 210000,
    );
    expect(ask('Bank transfer to India').best, isNull);
    expect(ask('Carrefour').best?.cardId, 'high');
  });
}
