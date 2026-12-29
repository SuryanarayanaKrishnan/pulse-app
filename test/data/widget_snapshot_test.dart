import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/home_widget_sync.dart';
import 'package:pulse/data/insights.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/widget_snapshot.dart';

CreditCard card(String id, {required double owed, required DateTime due}) =>
    CreditCard(
      id: id,
      issuer: 'FAB',
      name: id,
      last4: '0000',
      network: CardNetwork.visa,
      gradient: const [Color(0xFF000000), Color(0xFF111111)],
      limit: 10000,
      balance: owed,
      dueDate: due,
      minDue: 0,
      rewardsLabel: 'Cashback',
      rewardPoints: 0,
      rewardValueAed: 0,
      categoryRates: const {},
      statementBalance: owed,
    );

final now = DateTime(2026, 12, 12, 9, 5);
final safe = computeSafeToSpend(
  cash: 50000,
  budgetLeft: 3000,
  bills: 500,
  cardDues: 0,
  goals: 500,
  daysLeft: 10,
);

void main() {
  test('shows the number, the next bill and up to three picks', () {
    final s = buildWidgetSnapshot(
      safe: safe,
      cards: [
        card('Cashback', owed: 2350, due: DateTime(2027, 1, 5)),
        card('Later', owed: 900, due: DateTime(2027, 1, 20)),
        card('Paid', owed: 0, due: DateTime(2026, 12, 14)),
      ],
      best: const [
        ('Groceries', BestCardPick(name: 'ENBD Go4it', ratePct: 5)),
        ('Dining', BestCardPick(name: 'FAB Cashback', ratePct: 4.5)),
        ('Fuel', null),
        ('Travel', BestCardPick(name: 'Mashreq', ratePct: 2)),
        ('Online', BestCardPick(name: 'Extra', ratePct: 1)),
      ],
      now: now,
    );
    expect(s.hidden, isFalse);
    expect(s.amount, 'AED 200');
    expect(s.caption, '10 days to month end');
    expect(s.dueLine, 'Next card bill: FAB Cashback, AED 2,350 on 5 Jan');
    expect(s.picks, [
      'Groceries: ENBD Go4it, 5%',
      'Dining: FAB Cashback, 4.5%',
      'Travel: Mashreq, 2%',
    ]);
    expect(s.updated, 'Updated 09:05');
  });

  test('bills due the same day are added up', () {
    final s = buildWidgetSnapshot(
      safe: safe,
      cards: [
        card('A', owed: 1000, due: DateTime(2026, 12, 13)),
        card('B', owed: 500, due: DateTime(2026, 12, 13)),
      ],
      best: const [],
      now: now,
    );
    expect(s.dueLine, 'Next card bill: 2 cards, AED 1,500 tomorrow');
  });

  test('a lock hides every amount and card', () {
    final s = buildWidgetSnapshot(
      safe: safe,
      cards: [card('A', owed: 1000, due: DateTime(2026, 12, 13))],
      best: const [('Groceries', BestCardPick(name: 'X', ratePct: 5))],
      now: now,
      locked: true,
    );
    final json = jsonEncode(s.toJson());
    expect(s.hidden, isTrue);
    expect(json, isNot(contains('AED')));
    expect(json, isNot(contains('FAB')));
    expect(s.caption, contains('Open Pulse'));
  });

  test('never shows a negative number', () {
    final broke = computeSafeToSpend(
      cash: 100,
      budgetLeft: 100,
      bills: 900,
      cardDues: 0,
      goals: 0,
      daysLeft: 3,
    );
    final s = buildWidgetSnapshot(
      safe: broke,
      cards: const [],
      best: const [],
      now: now,
    );
    expect(s.amount, 'AED 0');
    expect(s.dueLine, isEmpty);
  });

  test('an amount Pulse cannot know is left out, not shown as 0 (#728)', () {
    final s = buildWidgetSnapshot(
      safe: computeSafeToSpend(
        cash: double.infinity,
        budgetLeft: double.infinity,
        bills: 0,
        cardDues: 0,
        goals: 0,
        daysLeft: 20,
      ),
      cards: const [],
      best: const [],
      now: now,
    );
    expect(s.hidden, isFalse);
    expect(s.amount, '');
    expect(s.caption, 'Open Pulse to set up today’s number');
  });

  group('bridge', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('pulse/home_widget');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('sends a snapshot once and skips repeats', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (c) async {
        calls.add(c);
        return null;
      });
      final bridge = HomeWidgetBridge();
      final s = buildWidgetSnapshot(
        safe: safe,
        cards: const [],
        best: const [],
        now: now,
      );
      expect(await bridge.publish(s), isTrue);
      expect(await bridge.publish(s), isFalse);
      expect(calls.single.method, 'update');
      final body = jsonDecode(calls.single.arguments as String) as Map;
      expect(body['amount'], 'AED 200');
      expect(body['v'], 1);
    });

    test('a platform without a widget is not an error', () async {
      final bridge = HomeWidgetBridge();
      final s = buildWidgetSnapshot(
        safe: safe,
        cards: const [],
        best: const [],
        now: now,
      );
      expect(await bridge.publish(s), isFalse);
    });
    test('the app keeps the widget in step with the number', () async {
      final sent = <Map<String, Object?>>[];
      messenger.setMockMethodCallHandler(channel, (c) async {
        sent.add(jsonDecode(c.arguments as String) as Map<String, Object?>);
        return null;
      });
      final container = ProviderContainer(
        overrides: [
          safeToSpendProvider.overrideWith((_) async => safe),
          myCardsProvider.overrideWith(
            (_) async => [
              card('Cashback', owed: 2350, due: DateTime(2027, 1, 5)),
            ],
          ),
          bestByCategoryProvider.overrideWith(
            (_) async => const [
              (
                SpendCategory.groceries,
                'Groceries',
                BestCardPick(name: 'ENBD Go4it', ratePct: 5),
              ),
            ],
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(homeWidgetSyncProvider);
      await container.read(safeToSpendProvider.future);
      await container.read(myCardsProvider.future);
      await container.read(bestByCategoryProvider.future);
      await pumpEventQueue();
      expect(sent, isNotEmpty);
      expect(sent.last['amount'], 'AED 200');
      expect(sent.last['picks'], ['Groceries: ENBD Go4it, 5%']);
      expect(sent.last['dueLine'], contains('AED 2,350'));
    });
  });
}
