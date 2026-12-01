import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/capture_health_providers.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/review/review_state.dart';

final _now = DateTime(2026, 11, 29, 12);

Transaction _tx(int daysAgo, String card, {int i = 0}) => Transaction(
  id: '$card-$daysAgo-$i',
  merchant: 'Shop',
  amount: 20,
  category: SpendCategory.groceries,
  date: DateTime(2026, 11, 29).subtract(Duration(days: daysAgo)),
  source: TxSource.sms,
  cardId: card,
  accountLabel: 'x',
  reviewed: true,
);

Future<(ProviderContainer, MemoryKvStore)> _container(
  List<Transaction> txs,
) async {
  final repo = MockPulseRepository(latency: Duration.zero, now: _now);
  final cards = await repo.myCards();
  final kv = MemoryKvStore();
  final c = ProviderContainer(
    overrides: [
      repositoryProvider.overrideWithValue(repo),
      kvStoreProvider.overrideWithValue(kv),
      captureHealthClockProvider.overrideWithValue(() => _now),
      transactionsProvider.overrideWith((ref) async => txs),
      myCardsProvider.overrideWith((ref) async => cards),
    ],
  );
  addTearDown(c.dispose);
  await c.read(myCardsProvider.future);
  await c.read(transactionsProvider.future);
  return (c, kv);
}

// A daily SMS card that went quiet 9 days ago.
List<Transaction> _quiet(String card) => [
  for (var i = 0; i < 10; i++) _tx(9 + i, card, i: i),
];

void main() {
  test('a quiet card is one amber item in the inbox, snoozable', () async {
    final repo = MockPulseRepository(latency: Duration.zero, now: _now);
    final id = (await repo.myCards()).first.id;
    final (c, _) = await _container(_quiet(id));
    expect(c.read(captureHealthProvider)[id]!.needsAttention, isTrue);

    var items = await c.read(reviewInboxProvider.future);
    final cap = items.where((i) => i.id == 'cap:$id').toList();
    expect(cap, hasLength(1));
    expect(cap.single.subtitle, contains('is forwarding still on?'));
    expect(cap.single.title, contains('stopped capturing'));

    await cap.single.onReject!();
    items = await c.read(reviewInboxProvider.future);
    expect(items.where((i) => i.id == 'cap:$id'), isEmpty);
    // Still amber on the card: only the inbox item is snoozed.
    expect(c.read(captureHealthProvider)[id]!.needsAttention, isTrue);

    await c.read(captureSnoozeProvider.notifier).clear(id);
    items = await c.read(reviewInboxProvider.future);
    expect(items.where((i) => i.id == 'cap:$id'), hasLength(1));
  });

  test('a healthy card adds nothing to the inbox', () async {
    final repo = MockPulseRepository(latency: Duration.zero, now: _now);
    final id = (await repo.myCards()).first.id;
    final (c, _) = await _container([
      for (var i = 0; i < 10; i++) _tx(1 + i, id, i: i),
    ]);
    final items = await c.read(reviewInboxProvider.future);
    expect(items.where((i) => i.id.startsWith('cap:')), isEmpty);
  });

  testWidgets('the badge shows an amber dot only for a quiet card', (t) async {
    PulseTheme.useGoogleFonts = false;
    final repo = MockPulseRepository(latency: Duration.zero, now: _now);
    final cards = await repo.myCards();
    final quiet = cards.first.id;
    final fine = cards.last.id;
    Widget app(String id) => ProviderScope(
      overrides: [
        captureHealthClockProvider.overrideWithValue(() => _now),
        myCardsProvider.overrideWith((ref) async => cards),
        transactionsProvider.overrideWith(
          (ref) async => [
            ..._quiet(quiet),
            for (var i = 0; i < 10; i++) _tx(1 + i, fine, i: i),
          ],
        ),
      ],
      child: MaterialApp(
        theme: PulseTheme.light,
        home: Scaffold(
          body: CaptureDotBadge(
            cardId: id,
            child: const SizedBox(width: 100, height: 60),
          ),
        ),
      ),
    );
    await t.pumpWidget(app(quiet));
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('capture_dot_badge')), findsOneWidget);
    await t.pumpWidget(app(fine));
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('capture_dot_badge')), findsNothing);
  });
}
