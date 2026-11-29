import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/engine/review_inbox.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/statements.dart';
import 'package:pulse/features/review/review_state.dart';

class _Repo extends MockPulseRepository {
  _Repo() : super(latency: Duration.zero);
  final calls = <String>[];
  late Reconciliation recon;

  @override
  Future<List<Statement>> statements() async => [
    Statement(
      id: 's1',
      institution: 'enbd',
      accountId: 'acc',
      accountLabel: 'Emirates NBD',
      parse: ParseStatus.parsed,
      recon: ReconStatus.matched,
      periodStart: DateTime(2026, 10, 24),
      periodEnd: DateTime(2026, 11, 23),
    ),
  ];

  @override
  Future<Reconciliation> reconciliation(String id) async => recon;

  @override
  Future<void> keepCapturedTransaction(String id, {bool keep = true}) async =>
      calls.add('${keep ? 'keep' : 'unkeep'} $id');

  @override
  Future<void> deleteTransaction(String id) async => calls.add('delete $id');

  @override
  Future<void> restoreTransaction(String id) async => calls.add('restore $id');

  @override
  Future<void> mergeStatementDuplicate({
    required String capturedId,
    required String statementRowId,
  }) async => calls.add('merge $capturedId $statementRowId');

  @override
  Future<void> undoStatementMerge({
    required String capturedId,
    required String statementRowId,
    required int previousAmountMinor,
  }) async =>
      calls.add('unmerge $capturedId $statementRowId $previousAmountMinor');
}

Transaction _tx(String id, String merchant, double amount, {int day = 12}) =>
    Transaction(
      id: id,
      merchant: merchant,
      amount: amount,
      category: SpendCategory.shopping,
      date: DateTime(2026, 11, day, 10),
      source: TxSource.sms,
      cardId: 'enbd-sky',
      accountLabel: 'ENBD',
      reviewed: true,
    );

void main() {
  late _Repo repo;
  late ProviderContainer c;

  Future<List<ReviewItem>> items() async {
    c = ProviderContainer(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        kvStoreProvider.overrideWithValue(MemoryKvStore()),
        reviewClockProvider.overrideWithValue(() => DateTime(2026, 11, 29)),
      ],
    );
    addTearDown(c.dispose);
    return c.read(statementReviewItemsProvider.future);
  }

  setUp(() {
    repo = _Repo()
      ..seedTransaction(_tx('ghost', 'Ghost Shop', 777))
      ..seedTransaction(_tx('amz', 'Amazon', 100, day: 11))
      ..seedTransaction(_tx('amzrow', 'AMAZON.AE', 103));
    repo.recon = Reconciliation(
      statementId: 's1',
      status: ReconStatus.matched,
      capturedOnly: [
        ReconLine(
          date: DateTime(2026, 11, 12),
          description: 'Ghost Shop',
          amount: 777,
          transactionId: 'ghost',
        ),
        ReconLine(
          date: DateTime(2026, 11, 11),
          description: 'Amazon',
          amount: 100,
          transactionId: 'amz',
        ),
      ],
      merges: [
        ReconMerge(
          statementLine: ReconLine(
            date: DateTime(2026, 11, 12),
            description: 'AMAZON.AE',
            amount: 103,
            transactionId: 'amzrow',
          ),
          captured: ReconLine(
            date: DateTime(2026, 11, 11),
            description: 'Amazon',
            amount: 100,
            transactionId: 'amz',
          ),
          why: 'Amount differs slightly',
        ),
      ],
    );
  });

  test('extras and likely duplicates become inbox items, once each', () async {
    final q = await items();
    expect(q.map((i) => i.id), ['stmt:merge:amz', 'stmt:extra:ghost']);
    expect(q.every((i) => i.kind == ReviewKind.other), isTrue);
    expect(q.last.title, 'Not on your Emirates NBD statement');
  });

  test('an extra: keep it, or remove it and undo', () async {
    final extra = (await items()).last;
    await extra.onAccept!();
    await extra.onReject!();
    await extra.onUndo!();
    expect(repo.calls, [
      'keep ghost',
      'delete ghost',
      'restore ghost',
      'unkeep ghost',
    ]);
  });

  test('a likely duplicate: merge and undo, or keep both', () async {
    final dup = (await items()).first;
    await dup.onAccept!();
    await dup.onUndo!();
    await dup.onReject!();
    expect(repo.calls, [
      'merge amz amzrow',
      'unmerge amz amzrow 10000',
      'unkeep amz',
      'keep amz',
    ]);
  });

  test('old statements and unmatched accounts ask nothing', () async {
    final old = ProviderContainer(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        kvStoreProvider.overrideWithValue(MemoryKvStore()),
        reviewClockProvider.overrideWithValue(() => DateTime(2027, 6, 1)),
      ],
    );
    addTearDown(old.dispose);
    expect(await old.read(statementReviewItemsProvider.future), isEmpty);
  });

  test('they reach the one review inbox', () async {
    final c2 = ProviderContainer(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        kvStoreProvider.overrideWithValue(MemoryKvStore()),
        reviewClockProvider.overrideWithValue(() => DateTime(2026, 11, 29)),
      ],
    );
    addTearDown(c2.dispose);
    final q = await c2.read(reviewInboxProvider.future);
    expect(
      q.map((i) => i.id),
      containsAll(['stmt:merge:amz', 'stmt:extra:ghost']),
    );
  });
}
