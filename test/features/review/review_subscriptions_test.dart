import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/review_inbox.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/recurring_providers.dart';
import 'package:pulse/features/review/review_state.dart';

Transaction tx(String id, String m, double amt, DateTime d) => Transaction(
  id: id,
  merchant: m,
  amount: amt,
  category: SpendCategory.groceries,
  date: d,
  source: TxSource.sms,
  cardId: 'c1',
  accountLabel: 'Test ····9999',
  reviewed: true,
);

void main() {
  test('a trial that turned paid waits in the inbox until answered', () async {
    final c = ProviderContainer(
      overrides: [
        repositoryProvider.overrideWithValue(
          MockPulseRepository(latency: Duration.zero),
        ),
        kvStoreProvider.overrideWithValue(MemoryKvStore()),
        recurringTodayProvider.overrideWithValue(const CalDate(2026, 11, 20)),
        transactionsProvider.overrideWith(
          (ref) async => [
            tx('a', 'Netflix', 1, DateTime(2026, 10, 24, 9)),
            tx('b', 'Netflix', 45, DateTime(2026, 11, 14, 9)),
          ],
        ),
        myCardsProvider.overrideWith((ref) async => []),
      ],
    );
    addTearDown(c.dispose);
    List<ReviewItem> subs() => [
      for (final i in c.read(reviewInboxProvider).value ?? <ReviewItem>[])
        if (i.id.startsWith('sub:')) i,
    ];
    await c.read(reviewInboxProvider.future);
    expect(subs(), hasLength(1));
    expect(subs().single.title?.toLowerCase(), contains('netflix'));
    expect(subs().single.subtitle, contains('Trial ended'));

    await subs().single.onAccept!();
    await c.read(reviewInboxProvider.future);
    expect(subs(), isEmpty);
    // Still in the Subscriptions list, now confirmed.
    expect(
      (await c.read(subRadarProvider.future)).items.single.confirmed,
      isTrue,
    );

    await c
        .read(recurringChoicesProvider.notifier)
        .chooseKey('netflix', 'Netflix', null);
    await c.read(reviewInboxProvider.future);
    expect(subs(), hasLength(1));
    await subs().single.onReject!();
    await c.read(reviewInboxProvider.future);
    expect(subs(), isEmpty);
    expect((await c.read(subRadarProvider.future)).items, isEmpty);
  });
}
