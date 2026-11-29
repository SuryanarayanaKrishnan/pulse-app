import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/subscriptions.dart' show SubRadar;
import 'package:pulse/data/recurring_providers.dart' show subRadarProvider;
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/review/review_screen.dart';

/// Duplicates, transfers and super-app chips all clear in one list.
void main() {
  late MockPulseRepository repo;
  late MemoryKvStore kv;

  Transaction tx(
    String id,
    String merchant,
    DateTime d, {
    double amount = 77.5,
    bool guess = false,
    double conf = 0.8,
    String? transfer,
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
    guess: guess,
    transferKind: transfer,
    excluded: transfer != null,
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
    // Everything already looked at, so only the seeded rows are waiting.
    for (final x in await repo.transactions()) {
      await repo.setReviewed([x.id], true);
    }
    for (final s in seed) {
      repo.seedTransaction(s);
    }
    kv = MemoryKvStore();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          subRadarProvider.overrideWith((ref) async => const SubRadar([])),
          kvStoreProvider.overrideWithValue(kv),
        ],
        child: MaterialApp(theme: PulseTheme.light, home: const ReviewScreen()),
      ),
    );
    await t.pumpAndSettle();
  }

  final base = DateTime(2026, 11, 28, 12);

  testWidgets('a possible duplicate comes first; Same payment removes one', (
    t,
  ) async {
    await pump(t, [
      tx('a', 'Carrefour', base),
      tx('b', 'Carrefour', base.add(const Duration(minutes: 2))),
      tx('big', 'Shop', base, amount: 9000, conf: 0.9),
    ]);
    expect(find.text('Same payment twice?'), findsOneWidget);
    expect(find.text('Same payment'), findsOneWidget);
    await t.tap(find.text('Same payment'));
    await t.pumpAndSettle();
    final ids = [for (final x in await repo.transactions()) x.id];
    expect(ids.contains('a') != ids.contains('b'), isTrue);
    // No popup: the next card is just there.
    expect(find.text('Shop'), findsWidgets);
  });

  testWidgets('Keep both remembers it and each row is checked on its own', (
    t,
  ) async {
    await pump(t, [
      tx('a', 'Carrefour', base),
      tx('b', 'Carrefour', base.add(const Duration(minutes: 2))),
    ]);
    await t.tap(find.text('Keep both'));
    await t.pumpAndSettle();
    expect(find.text('Same payment twice?'), findsNothing);
    expect(find.text('Looks right'), findsOneWidget);
    expect((await repo.transactions()).where((x) => x.id == 'a'), isNotEmpty);
    expect((await repo.transactions()).where((x) => x.id == 'b'), isNotEmpty);
    expect(kv.data['review.distinct_pairs'], 'a|b');
  });

  testWidgets('Undo after Same payment brings the row back', (t) async {
    await pump(t, [
      tx('a', 'Carrefour', base),
      tx('b', 'Carrefour', base.add(const Duration(minutes: 2))),
    ]);
    await t.tap(find.text('Same payment'));
    await t.pumpAndSettle();
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    final ids = [for (final x in await repo.transactions()) x.id];
    expect(ids, containsAll(['a', 'b']));
    expect(find.text('Same payment twice?'), findsOneWidget);
  });

  testWidgets('a super-app guess shows one-tap chips that clear the card', (
    t,
  ) async {
    await pump(t, [tx('n', 'NOON.COM', base, guess: true, conf: 0.3)]);
    final chip = find.byKey(const ValueKey('chip-groceries'));
    expect(chip, findsOneWidget);
    await t.tap(chip);
    await t.pumpAndSettle();
    final n = (await repo.transactions()).firstWhere((x) => x.id == 'n');
    expect(n.reviewed, isTrue);
    expect(find.text('Inbox zero'), findsOneWidget);
  });

  testWidgets('transfers and duplicates share one count', (t) async {
    await pump(t, [
      tx('a', 'Carrefour', base),
      tx('b', 'Carrefour', base.add(const Duration(minutes: 2))),
      tx('bill', 'Tabby', base, amount: 500, transfer: 'card_bill', conf: 0.2),
    ]);
    expect(find.text('2 left'), findsOneWidget);
  });
}
