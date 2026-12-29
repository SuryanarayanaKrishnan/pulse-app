import 'package:flutter/painting.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/ai/answer_card.dart';
import 'package:pulse/core/ai/assistant_quick.dart';
import 'package:pulse/core/ai/assistant_services.dart' show SubLine;
import 'package:pulse/data/card_ranking.dart' show CardStanding;
import 'package:pulse/data/insights.dart' show SafeToSpend;
import 'package:pulse/data/models.dart';

/// #501 / #503: Ask Pulse answers are structured (lead, hero, list or
/// verdict, provenance, workings, follow-ups), and every number on them is
/// read or summed from the records handed in. Synthetic data only.
void main() {
  final now = DateTime(2026, 12, 16, 10);

  Transaction tx(
    String merchant,
    double amount,
    DateTime date, {
    SpendCategory category = SpendCategory.groceries,
  }) => Transaction(
    id: '$merchant-$date-$amount',
    merchant: merchant,
    amount: amount,
    category: category,
    date: date,
    source: TxSource.sms,
    cardId: 'c1',
    accountLabel: 'Example Bank Card',
  );

  CreditCard card(
    String name, {
    double balance = 0,
    double limit = 10000,
    DateTime? due,
    String issuer = 'Example Bank',
  }) => CreditCard(
    id: name,
    issuer: issuer,
    name: name,
    last4: '1234',
    network: CardNetwork.visa,
    gradient: const [Color(0xFF123456), Color(0xFF654321)],
    limit: limit,
    balance: balance,
    dueDate: due ?? now,
    minDue: 0,
    statementBalance: balance,
    rewardsLabel: '',
    rewardPoints: 0,
    rewardValueAed: 0,
    categoryRates: const {},
  );

  void looksStructured(AnswerCard c) {
    expect(c.leadParts.any((p) => p.bold), isTrue, reason: 'bold key facts');
    expect(c.workings, isNotEmpty, reason: 'How I worked this out');
    expect(c.followUps.length, inInclusiveRange(1, 3));
    expect(c.provenance, startsWith('From your'));
  }

  group('lead markup', () {
    test('bold runs split on ** only', () {
      final parts = leadOf('**2 payments**, both on **17 Dec**.');
      expect(parts, const [
        LeadPart('2 payments', bold: true),
        LeadPart(', both on '),
        LeadPart('17 Dec', bold: true),
        LeadPart('.'),
      ]);
      expect(leadText(parts), '2 payments, both on 17 Dec.');
    });

    test('money and ranges', () {
      expect(aedMinor(13300), 'AED 133');
      expect(aedMinor(23050), 'AED 230.50');
      expect(aedMinor(124000000), 'AED 1,240,000');
      expect(
        dateRange(DateTime(2026, 12, 16), DateTime(2026, 12, 30)),
        '16–30 Dec',
      );
      expect(
        dateRange(DateTime(2026, 12, 28), DateTime(2027, 1, 3)),
        '28 Dec – 3 Jan',
      );
    });
  });

  group('bills and subscriptions due', () {
    final items = <DueItem>[
      (what: 'Streamly', amount: 74, on: DateTime(2026, 12, 17)),
      (what: 'Example Card ••1234', amount: 59, on: DateTime(2026, 12, 17)),
      (what: 'Later', amount: 10, on: DateTime(2027, 1, 20)),
    ];

    test('lead, hero, rows, total and payday', () {
      final c = dueSoonCard(
        items,
        now,
        days: 14,
        payday: DateTime(2026, 12, 25),
        cardsRead: 1,
        subsRead: 2,
      )!;
      looksStructured(c);
      expect(c.kind, AnswerKind.due);
      expect(
        leadText(c.leadParts),
        '2 payments, both on 17 Dec. Next payday 25 Dec.',
      );
      expect(c.eyebrow, 'DUE · 16–30 DEC');
      expect(c.heroMinor, 13300);
      expect(c.rows.map((r) => r.name), ['Streamly', 'Example Card ••1234']);
      expect(c.rows[1].kind, AnswerRowKind.bank);
      expect(c.listTitle, 'Coming up');
      expect(c.provenance, 'From your card bills + subscriptions');
      expect(c.from, DateTime(2026, 12, 16));
      expect(c.to, DateTime(2026, 12, 30));
      expect(c.workings.first, 'Read 1 card with a balance and a due date');
      expect(c.workings, contains('Added them up: AED 133'));
      expect(c.filters.map((f) => f.label), ['All', 'Due this week']);
      expect(c.totalMinorFor(c.filters[1]), 13300);
    });

    test('"set aside" only when the plan holds it before payday', () {
      final held = dueSoonCard(
        items,
        now,
        days: 14,
        reservedMinor: 20000,
        reservedUntil: DateTime(2026, 12, 25),
      )!;
      expect(held.heroContext, 'Already set aside in your plan');

      final tooLittle = dueSoonCard(
        items,
        now,
        days: 14,
        reservedMinor: 10000,
        reservedUntil: DateTime(2026, 12, 25),
      )!;
      expect(tooLittle.heroContext, isNull);

      final afterPayday = dueSoonCard(
        items,
        now,
        days: 14,
        reservedMinor: 20000,
        reservedUntil: DateTime(2026, 12, 17),
      )!;
      expect(afterPayday.heroContext, isNull);
      expect(dueSoonCard(items, now, days: 14)!.heroContext, isNull);
    });

    test('spread dates read from–to; fils keep decimals', () {
      final c = dueSoonCard(
        [
          (what: 'A', amount: 10.5, on: DateTime(2026, 12, 18)),
          (what: 'B', amount: 20, on: DateTime(2026, 12, 22)),
          (what: 'C', amount: 1, on: DateTime(2026, 12, 23)),
        ],
        now,
        days: 7,
      )!;
      expect(leadText(c.leadParts), '3 payments, from 18 Dec to 23 Dec.');
      expect(c.totalMinor, 3150);
      expect(c.needsDecimals, isTrue);
      expect(c.filters, isEmpty, reason: 'a week ask needs no week filter');
    });
  });

  group('subscriptions', () {
    final subs = [
      const SubLine(
        key: 'a',
        merchant: 'Streamly',
        cadence: 'monthly',
        amountMinor: 5900,
        nextOn: '2026-12-17',
      ),
      const SubLine(
        key: 'b',
        merchant: 'Gymly',
        cadence: 'yearly',
        amountMinor: 120000,
        nextOn: '2027-06-01',
        flags: ['priceRise'],
      ),
    ];

    test('monthly total, flag filter, "about" for mixed cadences', () {
      final c = subscriptionsCard(subs, now)!;
      looksStructured(c);
      expect(c.kind, AnswerKind.subscriptions);
      expect(c.heroMinor, 15900);
      expect(
        leadText(c.leadParts),
        '2 subscriptions, about AED 159 a month. 1 to look at.',
      );
      expect(c.filters.map((f) => f.label), [
        'All',
        'Due this week',
        'To look at',
      ]);
      expect(c.rowsFor(c.filters[1]).map((r) => r.name), ['Streamly']);
      expect(c.rowsFor(c.filters[2]).map((r) => r.name), ['Gymly']);
    });
  });

  group('spending', () {
    test('by category: whole month total, extra categories folded', () {
      final lines = [
        for (final (i, cat) in SpendCategory.defaults.take(8).indexed)
          BudgetLine(
            category: cat,
            planned: i == 7 ? 100 : 0,
            spent: 100.0 + i,
          ),
      ];
      final c = spendByCategoryCard(
        lines,
        now,
        from: DateTime(2026, 12, 1),
        planned: 100,
        daysLeft: 16,
      )!;
      looksStructured(c);
      // 100+101+...+107 = 828; six rows + one "2 more categories" row.
      expect(c.totalMinor, 82800);
      expect(c.rows.length, 7);
      expect(c.rows.last.kind, AnswerRowKind.more);
      expect(c.rows.last.name, '2 more categories');
      expect(c.rows.last.amountMinor, 10000 + 10100);
      expect(c.eyebrow, 'SPENT · 1–16 DEC');
      expect(c.heroContext, 'AED 828 of AED 100 planned · 16 days left');
      expect(c.filters.map((f) => f.label), ['All', 'Over budget']);
      expect(c.rowsFor(c.filters[1]).single.name, lines.last.category.label);
    });

    final txs = [
      tx('Carrefour', 230.5, DateTime(2026, 12, 14)),
      tx('Carrefour', 100, DateTime(2026, 12, 3)),
      tx('Spinneys', 40, DateTime(2026, 12, 12)),
    ];

    test('payments at a shop: lead, rows newest first, exact total', () {
      final shop = txs.where((t) => t.merchant == 'Carrefour').toList();
      final c = paymentsCard(
        shop,
        now,
        from: DateTime(2026, 12, 1),
        periodLabel: 'this month',
        what: 'at **Carrefour**',
      )!;
      looksStructured(c);
      expect(
        leadText(c.leadParts),
        'You spent AED 330.50 at Carrefour this month, over 2 payments.',
      );
      expect(c.rows.map((r) => r.date), [
        DateTime(2026, 12, 14),
        DateTime(2026, 12, 3),
      ]);
      expect(c.totalMinor, 33050);
      expect(c.filters.map((f) => f.label), ['All', 'Last 7 days']);
      expect(c.rowsFor(c.filters[1]).length, 1);
    });

    test('long lists fold into one row; the total stays every payment', () {
      final many = [
        for (var d = 1; d <= 10; d++) tx('Shop $d', 10, DateTime(2026, 12, d)),
      ];
      final c = paymentsCard(
        many,
        now,
        from: DateTime(2026, 12, 1),
        periodLabel: 'this month',
      )!;
      expect(c.rows.length, 7);
      expect(c.rows.last.name, '4 more payments');
      expect(c.rows.last.amountMinor, 4000);
      expect(c.totalMinor, 10000);
    });

    test('latest payments: no hero, no total', () {
      final c = paymentsCard(
        txs,
        now,
        from: DateTime(2026, 12, 3),
        periodLabel: 'lately',
        recent: true,
      )!;
      expect(c.showHero, isFalse);
      expect(c.showTotal, isFalse);
      expect(c.eyebrow, 'LATEST PAYMENTS');
      expect(c.from, DateTime(2026, 12, 3));
      expect(c.to, DateTime(2026, 12, 14));
    });

    test('one transaction lookup: newest as hero, history listed', () {
      final c = transactionCard(
        txs.where((t) => t.merchant == 'Carrefour').toList(),
        now,
      )!;
      looksStructured(c);
      expect(c.kind, AnswerKind.transaction);
      expect(c.heroMinor, 23050);
      expect(c.eyebrow, 'LAST PAYMENT · 14 DEC');
      expect(
        leadText(c.leadParts),
        startsWith('Your last payment at Carrefour was AED 230.50 on 14 Dec.'),
      );
      expect(c.heroContext, 'Groceries · Example Bank Card');
      expect(c.rows.length, 2);
      expect(c.showTotal, isFalse);
      expect(transactionCard(const [], now), isNull);
    });

    test('compare months: three bars and the difference', () {
      final c = monthCompareCard(
        thisMonth: 1200,
        lastToSameDay: 1000,
        lastWhole: 2500,
        start: DateTime(2026, 12, 1),
        today: DateTime(2026, 12, 16),
        lastStart: DateTime(2026, 11, 1),
        lastSameDay: DateTime(2026, 11, 16),
        lastEnd: DateTime(2026, 11, 30),
        now: now,
      );
      looksStructured(c);
      expect(c.kind, AnswerKind.compare);
      expect(
        leadText(c.leadParts),
        'AED 200 more than by this day last month.',
      );
      expect(c.heroMinor, 120000);
      expect(c.facts.map((f) => f.amountMinor), [120000, 100000, 250000]);
      expect(c.facts.every((f) => f.bar), isTrue);
      expect(c.facts.first.label, 'This month, 1–16 Dec');
      expect(c.heroContext, 'Last month came to AED 2,500 in all');

      final same = monthCompareCard(
        thisMonth: 1010,
        lastToSameDay: 1000,
        lastWhole: 2500,
        start: DateTime(2026, 12, 1),
        today: DateTime(2026, 12, 16),
        lastStart: DateTime(2026, 11, 1),
        lastSameDay: DateTime(2026, 11, 16),
        lastEnd: DateTime(2026, 11, 30),
        now: now,
      );
      expect(leadText(same.leadParts), startsWith('About the same'));
    });
  });

  group('can I afford it / free today', () {
    const s = SafeToSpend(
      today: 200,
      available: 3000,
      bills: 400,
      cardDues: 600,
      goals: 0,
      daysLeft: 11,
    );

    test('three verdicts with the numbers behind them', () {
      final yes = affordCard(amount: 150, s: s, now: now);
      looksStructured(yes);
      expect(yes.verdict, AnswerVerdict.yes);
      expect(yes.heroMinor, 15000);
      expect(leadText(yes.leadParts), 'It fits in today’s AED 200.');
      final strong = yes.facts.singleWhere((f) => f.strong);
      expect(strong.label, 'Left until month end after it');
      expect(strong.amountMinor, 285000);
      expect(yes.facts.map((f) => f.label), contains('Bills before month end'));
      expect(
        yes.facts.map((f) => f.label),
        isNot(contains('Set aside for goals')),
        reason: 'no zero rows',
      );

      final almost = affordCard(amount: 1000, s: s, now: now);
      expect(almost.verdict, AnswerVerdict.almost);

      final no = affordCard(
        amount: 4000,
        s: s,
        now: now,
        where: 'Example Shop',
      );
      expect(no.verdict, AnswerVerdict.notYet);
      expect(no.eyebrow, 'YOU ASKED ABOUT · EXAMPLE SHOP');
      final short = no.facts.singleWhere((f) => f.strong);
      expect(short.label, 'Short by');
      expect(short.amountMinor, 100000);
    });

    test('the card to pay with rides along as a bank row', () {
      final c = affordCard(
        amount: 150,
        s: s,
        now: now,
        card: const BestCardPick(name: 'Example Cashback', ratePct: 5),
        cardBack: 7.5,
      );
      expect(c.rows.single.kind, AnswerRowKind.bank);
      expect(c.rows.single.trailingLabel, 'about AED 7.50 back');
    });

    test('free to spend today', () {
      final c = safeToSpendCard(s, now)!;
      looksStructured(c);
      expect(c.heroMinor, 20000);
      expect(c.facts.first.amountMinor, 300000);
      expect(
        safeToSpendCard(
          const SafeToSpend(
            today: 0,
            available: 0,
            bills: 0,
            cardDues: 0,
            goals: 0,
            daysLeft: 3,
          ),
          now,
        ),
        isNull,
      );
    });
  });

  group('cards', () {
    test('balances: total owed, soonest due first, next due in the lead', () {
      final c = balancesCard([
        card('Later Card', balance: 500, due: DateTime(2026, 12, 28)),
        card('Soon Card', balance: 1200.25, due: DateTime(2026, 12, 18)),
      ], now)!;
      looksStructured(c);
      expect(c.kind, AnswerKind.balances);
      expect(c.totalMinor, 170025);
      expect(c.rows.first.name, 'Soon Card ••1234');
      expect(c.rows.first.issuer, 'Example Bank');
      expect(c.rows.first.detail, 'due 18 Dec · 12% of limit');
      expect(
        leadText(c.leadParts),
        'You owe AED 1,700.25 across 2 cards. Next due: Soon Card on 18 Dec.',
      );
      expect(balancesCard(const [], now), isNull);
    });

    test('cashback and best card keep their exact rules, with a lead', () {
      final cb = cashbackCard([
        CardStanding(
          card: card('Example Cashback'),
          spend: 2000,
          share: 1,
          rewards: 50,
          count: 9,
        ),
      ], now)!;
      looksStructured(cb);
      expect(
        leadText(cb.leadParts),
        'About AED 50 back this month, all on Example Cashback.',
      );

      final best = bestCardCard(
        const [
          BestCardPick(name: 'Example Dining', ratePct: 5),
          BestCardPick(name: 'Other Dining', ratePct: 2),
        ],
        'Dining',
        now,
      )!;
      looksStructured(best);
      expect(best.heroMinor, 500);
      expect(
        leadText(best.leadParts),
        'Use Example Dining for dining: about 5.0% back. Next best: Other Dining.',
      );
    });
  });
}
