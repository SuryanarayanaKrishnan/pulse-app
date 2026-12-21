import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/ai/answer_card.dart';
import 'package:pulse/core/ai/ask_history.dart';
import 'package:pulse/core/ai/assistant_quick.dart';
import 'package:pulse/core/ai/assistant_services.dart' show SubLine;
import 'package:pulse/data/card_ranking.dart' show CardStanding;
import 'package:pulse/data/models.dart'
    show BestCardPick, BudgetLine, CardNetwork, CreditCard, SpendCategory;

void main() {
  final now = DateTime(2026, 12, 13, 12);

  group('structured due card (synthetic)', () {
    final card = dueSoonCard(
      [
        (what: 'Streamly', amount: 59, on: DateTime(2026, 12, 17)),
        (what: 'Example Bank ••1234', amount: 340, on: DateTime(2026, 12, 17)),
        (what: 'Musicly', amount: 25, on: DateTime(2026, 12, 25)),
        (what: 'Old', amount: 10, on: DateTime(2026, 12, 1)),
      ],
      now,
      days: 14,
    )!;

    test('rows sorted, past excluded, total summed from rows', () {
      expect(card.rows.map((r) => r.name), [
        'Streamly',
        'Example Bank ••1234',
        'Musicly',
      ]);
      expect(card.totalMinor, 42400);
      expect(card.rows[1].kind, AnswerRowKind.bank);
    });

    test('due-this-week filter narrows rows and total', () {
      final week = card.filters[1];
      expect(card.rowsFor(week).length, 2);
      expect(card.totalMinorFor(week), 39900);
    });

    test('empty window is no card, not an empty table', () {
      expect(dueSoonCard(const [], now, days: 14), isNull);
    });

    test('due-this-week filter excludes rows already past', () {
      final stale = subscriptionsCard([
        const SubLine(
          key: 'old',
          merchant: 'Oldly',
          cadence: 'monthly',
          amountMinor: 1000,
          nextOn: '2026-12-01',
        ),
        const SubLine(
          key: 'soon',
          merchant: 'Streamly',
          cadence: 'monthly',
          amountMinor: 5900,
          nextOn: '2026-12-17',
        ),
      ], now)!;
      expect(stale.rowsFor(stale.filters[1]).map((r) => r.name), ['Streamly']);
      expect(stale.totalMinorFor(stale.filters[1]), 5900);
      // Follow-up chips must be questions the rules answer themselves.
      expect(stale.followUps, contains('What is due this week?'));
      expect(
        stale.followUps.any((f) => f.contains('cancel')),
        isFalse,
        reason: 'cancel wording falls through to the model',
      );
    });
  });

  group('ask history', () {
    test('title, subtitle, search, grouping', () {
      final r = AskChatRecord(
        id: '1',
        at: now,
        lines: const [
          (true, 'What is due this week?'),
          (false, 'AED 399 is due.\nDetails follow'),
        ],
      );
      expect(r.title, 'What is due this week?');
      expect(r.subtitle, 'AED 399 is due.');
      expect(r.matches('due'), isTrue);
      expect(r.matches('rent'), isFalse);
      expect(askHistoryGroup(now, now), 'Today');
      expect(
        askHistoryGroup(now.subtract(const Duration(days: 1)), now),
        'Yesterday',
      );
      // Within the last week: the weekday; then the month (#500).
      final mon = DateTime(2026, 12, 14, 9);
      expect(askHistoryGroup(DateTime(2026, 12, 11, 9), mon), 'Friday');
      expect(
        askHistoryGroup(DateTime(2026, 12, 2, 9), mon),
        'Earlier this month',
      );
      expect(askHistoryGroup(DateTime(2026, 11, 20, 9), mon), 'November');
      expect(askHistoryGroup(DateTime(2025, 11, 20, 9), mon), 'November 2025');
    });

    test('retention prunes old chats, delete removes one', () async {
      final kv = MemoryKvStore();
      final h = AskHistory(kv, clock: () => now);
      // Kept 12 months after last use (#500): eleven months old stays,
      // older than a year goes.
      await h.add(
        AskChatRecord(
          id: 'old',
          at: now.subtract(const Duration(days: 366)),
          lines: const [(true, 'old question')],
        ),
      );
      await h.add(
        AskChatRecord(
          id: 'eleven-months',
          at: now.subtract(const Duration(days: 335)),
          lines: const [(true, 'still here?')],
        ),
      );
      expect((await h.all()).map((c) => c.id), ['eleven-months']);
      await h.delete('eleven-months');
      await h.add(
        AskChatRecord(id: 'new', at: now, lines: const [(true, 'new?')]),
      );
      expect((await h.all()).map((c) => c.id), ['new']);
      expect(await h.delete('new'), isEmpty);
      expect(await h.all(), isEmpty);
    });

    test('put replaces a chat by id and moves it to the top', () async {
      final kv = MemoryKvStore();
      final h = AskHistory(kv, clock: () => now);
      await h.add(
        AskChatRecord(id: 'a', at: now, lines: const [(true, 'first?')]),
      );
      await h.add(
        AskChatRecord(id: 'b', at: now, lines: const [(true, 'second?')]),
      );
      await h.put(
        AskChatRecord(
          id: 'a',
          at: now.add(const Duration(minutes: 1)),
          lines: const [(true, 'first?'), (false, 'Answer.')],
        ),
      );
      final all = await h.all();
      expect(all.map((c) => c.id), ['a', 'b']);
      expect(all.first.subtitle, 'Answer.');
    });
  });

  group('structured remainder cards (synthetic)', () {
    test('subscriptions: monthly equivalents sum, flags in detail', () {
      final card = subscriptionsCard([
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
      ], now)!;
      // 59 + 1200/12 = 159 a month.
      expect(card.totalMinor, 15900);
      expect(card.rows.first.name, 'Gymly');
      expect(card.rows.first.detail, contains('price went up'));
      expect(card.rowsFor(card.filters[1]).map((r) => r.name), ['Streamly']);
      expect(subscriptionsCard(const [], now), isNull);
    });

    CreditCard fakeCard(String name, String issuer) => CreditCard(
      id: name,
      issuer: issuer,
      name: name,
      last4: '1234',
      network: CardNetwork.visa,
      gradient: const [Color(0xFF123456), Color(0xFF654321)],
      limit: 10000,
      balance: 0,
      dueDate: now,
      minDue: 0,
      rewardsLabel: '',
      rewardPoints: 0,
      rewardValueAed: 0,
      categoryRates: const {},
    );

    test('cashback: bank rows, issuer for BankMark, total summed', () {
      final card = cashbackCard([
        CardStanding(
          card: fakeCard('Example Cashback', 'Example Bank'),
          spend: 2000,
          share: 0.8,
          rewards: 50,
          count: 9,
        ),
        CardStanding(
          card: fakeCard('Other Card', 'Other Bank'),
          spend: 500,
          share: 0.2,
          rewards: 0,
          count: 2,
        ),
      ], now)!;
      expect(card.rows.length, 1);
      expect(card.rows.single.kind, AnswerRowKind.bank);
      expect(card.rows.single.issuer, 'Example Bank');
      expect(card.totalMinor, 5000);
      expect(card.confidence, contains('Estimate'));
    });

    test('best card: ranked, big number is top row never a sum', () {
      final card = bestCardCard(
        [
          const BestCardPick(name: 'Example Bank Dining', ratePct: 5),
          const BestCardPick(
            name: 'Other Bank Dining',
            ratePct: 2,
            hitsCap: true,
          ),
          const BestCardPick(name: 'Zero Bank', ratePct: 0),
        ],
        'Dining',
        now,
      )!;
      expect(card.rows.length, 2);
      expect(card.totalMinor, 500); // AED 5 back per AED 100, not 700
      expect(card.rows[1].detail, contains('near its monthly cap'));
    });

    test('spend by category: biggest first, budget detail, summed', () {
      final card = spendByCategoryCard([
        const BudgetLine(
          category: SpendCategory('dining', 'Dining'),
          planned: 800,
          spent: 900,
        ),
        const BudgetLine(
          category: SpendCategory('groceries', 'Groceries'),
          planned: 1500,
          spent: 600,
        ),
        const BudgetLine(
          category: SpendCategory('travel', 'Travel'),
          planned: 0,
          spent: 0,
        ),
      ], now)!;
      expect(card.rows.map((r) => r.name), ['Dining', 'Groceries']);
      expect(card.totalMinor, 150000);
      expect(card.rows.first.detail, contains('over its'));
      // The row mark is the real category, never a guessed Bills mark.
      expect(card.rows.map((r) => r.categoryId), ['dining', 'groceries']);
    });
  });
}
