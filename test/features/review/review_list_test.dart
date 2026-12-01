import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/engine/subscriptions.dart' show SubRadar;
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/recurring_providers.dart' show subRadarProvider;
import 'package:pulse/features/review/review_list_screen.dart';

/// One list: accept everything that looks right, decide the rest in place.
void main() {
  late MockPulseRepository repo;

  Transaction tx(
    String id,
    String merchant,
    DateTime d, {
    double amount = 77.5,
    double conf = 0.8,
  }) => Transaction(
    id: id,
    merchant: merchant,
    amount: amount,
    category: SpendCategory.groceries,
    date: d,
    source: TxSource.sms,
    cardId: 'dup-card',
    accountLabel: 'Test ····9999',
    reviewed: false,
    confidence: conf,
  );

  Future<void> pump(WidgetTester t, List<Transaction> seed) async {
    PulseTheme.useGoogleFonts = false;
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (c) async => null,
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    repo = MockPulseRepository(latency: Duration.zero);
    for (final x in await repo.transactions()) {
      await repo.setReviewed([x.id], true);
    }
    for (final s in seed) {
      repo.seedTransaction(s);
    }
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          subRadarProvider.overrideWith((ref) async => const SubRadar([])),
          kvStoreProvider.overrideWithValue(MemoryKvStore()),
        ],
        child: MaterialApp(
          theme: PulseTheme.light,
          home: const ReviewListScreen(),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  final base = DateTime(2026, 11, 28, 12);

  testWidgets('every waiting payment is one row; Accept all clears them', (
    t,
  ) async {
    await pump(t, [
      tx('a', 'Carrefour', base),
      tx('b', 'Spinneys', base.add(const Duration(days: 1)), amount: 40),
      tx('c', 'Lulu', base.add(const Duration(days: 2)), amount: 12),
    ]);
    expect(find.text('3 to check'), findsOneWidget);
    expect(find.text('Carrefour'), findsOneWidget);
    expect(find.text('Accept all 3'), findsOneWidget);
    await t.tap(find.byKey(const Key('review-accept-all')));
    await t.pumpAndSettle();
    final all = await repo.transactions();
    expect(all.where((x) => !x.reviewed), isEmpty);
    expect(find.text('All caught up'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
  });

  testWidgets('Undo after Accept all puts them back', (t) async {
    await pump(t, [
      tx('a', 'Carrefour', base),
      tx('b', 'Spinneys', base.add(const Duration(days: 1)), amount: 40),
    ]);
    await t.tap(find.byKey(const Key('review-accept-all')));
    await t.pumpAndSettle();
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect((await repo.transactions()).where((x) => !x.reviewed).length, 2);
    expect(find.text('2 to check'), findsOneWidget);
  });

  testWidgets('the check on one row accepts only that row', (t) async {
    await pump(t, [
      tx('a', 'Carrefour', base),
      tx('b', 'Spinneys', base.add(const Duration(days: 1)), amount: 40),
    ]);
    await t.tap(find.byKey(const ValueKey('review-ok-a')));
    await t.pumpAndSettle();
    final all = {for (final x in await repo.transactions()) x.id: x};
    expect(all['a']!.reviewed, isTrue);
    expect(all['b']!.reviewed, isFalse);
    expect(find.text('1 to check'), findsOneWidget);
    // One left: no "Accept all" for a single row.
    expect(find.byKey(const Key('review-accept-all')), findsNothing);
  });

  testWidgets('a possible duplicate has its own two buttons in the list', (
    t,
  ) async {
    await pump(t, [
      tx('a', 'Carrefour', base),
      tx('b', 'Carrefour', base.add(const Duration(minutes: 2))),
    ]);
    expect(find.text('Needs your call'), findsOneWidget);
    await t.tap(find.text('Same payment'));
    await t.pumpAndSettle();
    final ids = [for (final x in await repo.transactions()) x.id];
    expect(ids.contains('a') != ids.contains('b'), isTrue);
  });

  testWidgets('an empty inbox says so', (t) async {
    await pump(t, const []);
    expect(find.text('All caught up'), findsOneWidget);
    expect(find.byKey(const Key('review-accept-all')), findsNothing);
  });
}
