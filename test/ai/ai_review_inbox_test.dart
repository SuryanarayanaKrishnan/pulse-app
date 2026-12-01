import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/ai/ai_memory.dart';
import 'package:pulse/core/ai/ai_review.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/review/review_state.dart';

/// What the person sees in Review after the AI moved something.
void main() {
  late MockPulseRepository repo;
  late MemoryKvStore kv;
  late ProviderContainer c;
  late Transaction tx;
  late SpendCategory from, to;

  setUp(() async {
    repo = MockPulseRepository(latency: Duration.zero);
    kv = MemoryKvStore();
    c = ProviderContainer(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        kvStoreProvider.overrideWithValue(kv),
      ],
    );
    addTearDown(c.dispose);
    final cats = await repo.categories();
    final all = (await repo.transactionsPage(limit: 200)).items;
    tx = all.firstWhere((t) => !t.isIncome && !t.isOwnTransfer);
    from = tx.category;
    to = cats.firstWhere((x) => x.id != from.id && x.id != 'other');
    await repo.recategorise(tx.id, to);
    await AiChangeLog(kv).add(
      AiChange(
        id: 'c1',
        txId: tx.id,
        merchant: tx.merchant,
        fromId: from.id,
        fromLabel: from.label,
        toId: to.id,
        toLabel: to.label,
        at: DateTime(2026, 12, 1),
      ),
    );
  });

  test('the AI move shows once in the inbox, with both answers', () async {
    final inbox = await c.read(reviewInboxProvider.future);
    final mine = inbox.where((i) => i.id == 'ai:c1').toList();
    expect(mine, hasLength(1));
    expect(mine.single.title, contains(to.label));
    expect(mine.single.rejectLabel, 'Move it back');
    // Not also listed as a plain "check the category" row.
    expect(inbox.where((i) => i.id == 'tx:${tx.id}'), isEmpty);
  });

  test('Looks right confirms it and clears the row', () async {
    final item = (await c.read(reviewInboxProvider.future))
        .firstWhere((i) => i.id == 'ai:c1');
    await item.onAccept!();
    final inbox = await c.read(reviewInboxProvider.future);
    expect(inbox.where((i) => i.id == 'ai:c1'), isEmpty);
    expect(await AiChangeLog(kv).open(), isEmpty);
    final now = (await repo.transactionsPage(limit: 200)).items
        .firstWhere((t) => t.id == tx.id);
    expect(now.category.id, to.id);
  });

  test(
    'Move it back restores the category and remembers the correction',
    () async {
      final item = (await c.read(reviewInboxProvider.future))
          .firstWhere((i) => i.id == 'ai:c1');
      await item.onReject!();
      final now = (await repo.transactionsPage(limit: 200)).items
          .firstWhere((t) => t.id == tx.id);
      expect(now.category.id, from.id);
      expect(
        (await AiMemory(kv).all()).any((m) => m.kind == MemoryKind.correction),
        isTrue,
      );
      final inbox = await c.read(reviewInboxProvider.future);
      expect(inbox.where((i) => i.id == 'ai:c1'), isEmpty);
    },
  );
}
