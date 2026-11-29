import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../capture/providers.dart';
import '../../core/engine/dates.dart';
import '../../core/engine/review.dart';
import '../../core/engine/review_inbox.dart';
import '../../data/capture_health_providers.dart';
import '../../data/models.dart';
import '../../core/engine/recurring_plan.dart' show RecChoice;
import '../../core/engine/subscriptions.dart';
import '../../data/providers.dart';
import '../../data/recurring_providers.dart';
import '../recurring/subscriptions_list.dart' show flagText;
import '../../data/statements.dart';

/// Now, as a function so tests can move the clock.
final reviewClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

const _kvKey = 'review.zero_days';

const _distinctKey = 'review.distinct_pairs';

/// Everything waiting for a tap, in the order to show it: possible duplicate
/// payments first, then category checks and own-account transfers.
final reviewInboxProvider = FutureProvider<List<ReviewItem>>((ref) async {
  final txs = await ref.watch(transactionsProvider.future);
  final kv = ref.read(kvStoreProvider);
  final distinct = decodeDistinct(await kv.read(_distinctKey));
  final pairs = findPossibleDuplicates([
    for (final t in txs)
      DupCandidate(
        id: t.id,
        merchant: t.merchant,
        amountMinor: (t.amount * 100).round(),
        isIncome: t.isIncome,
        cardId: t.cardId,
        date: t.date,
        source: t.source.name,
        reviewed: t.reviewed,
        confidence: t.confidence,
        skip: t.isOwnTransfer || t.pendingHold || t.excluded,
      ),
  ], distinct: distinct);
  final radar = await ref.watch(subRadarProvider.future);
  final choices = ref.read(recurringChoicesProvider.notifier);
  // Read up front: the provider rebuilds once a choice is saved, after which
  // this ref can no longer be used.
  final reschedule = ref.read(rescheduleSubscriptionRemindersProvider);
  Future<void> decide(SubItem i, RecChoice? v) async {
    await choices.chooseKey(i.key, i.merchant, v, cadence: i.cadence);
    await reschedule();
  }

  // Cards whose capture went quiet: one item each, until the person says it
  // is fixed or snoozes it.
  final health = ref.watch(captureHealthProvider);
  final cards = ref.watch(myCardsProvider).value ?? const <CreditCard>[];
  final clock = ref.read(captureHealthClockProvider);
  final quiet = <ReviewItem>[];
  for (final card in cards) {
    final h = health[card.id];
    if (h == null || !h.needsAttention) continue;
    if (await captureWarningSnoozed(kv, card.id, clock())) continue;
    Future<void> later(int days) async {
      await snoozeCaptureWarning(
        kv,
        card.id,
        clock().add(Duration(days: days)),
      );
      ref.invalidateSelf();
    }

    quiet.add(
      ReviewItem(
        id: 'cap:${card.id}',
        kind: ReviewKind.other,
        amount: 0,
        confidence: 0.3,
        date: h.lastSeen ?? clock(),
        title: '${card.issuer} ${card.name} stopped capturing',
        subtitle: h.hint,
        acceptLabel: 'Fixed, check again',
        rejectLabel: 'Remind me in a week',
        onAccept: () => later(2),
        onReject: () => later(7),
        onUndo: () async {
          await clearCaptureSnooze(kv, card.id);
          ref.invalidateSelf();
        },
      ),
    );
  }

  final byId = {for (final t in txs) t.id: t};
  final fromStatements = await ref.watch(statementReviewItemsProvider.future);
  final inPair = {for (final p in pairs) ...p};
  return orderInbox([
    ...quiet,
    ...fromStatements,
    for (final p in pairs)
      ReviewItem(
        id: 'dup:${pairKey(p[0], p[1])}',
        kind: ReviewKind.duplicate,
        txIds: p,
        amount: byId[p[0]]!.amount,
        date: byId[p[0]]!.date,
      ),
    for (final i in radar.items)
      if (!i.confirmed && (i.needsLook || i.flags.contains(SubFlag.newSub)))
        ReviewItem(
          id: 'sub:${i.key}',
          kind: ReviewKind.other,
          amount: i.amountMinor / 100,
          confidence: 0.4,
          date: _at(i.candidate?.lastOn ?? i.series!.lastChargeOn),
          title: i.merchant,
          subtitle: flagText(i),
          acceptLabel: 'Keep, remind me',
          rejectLabel: 'Not a subscription',
          onAccept: () => decide(i, RecChoice.confirmed),
          onReject: () => decide(i, RecChoice.ignored),
          onUndo: () => decide(i, null),
        ),
    for (final t in txs)
      if (!t.reviewed && !inPair.contains(t.id))
        ReviewItem(
          id: 'tx:${t.id}',
          kind: t.isOwnTransfer ? ReviewKind.transfer : ReviewKind.category,
          txIds: [t.id],
          amount: t.amount,
          confidence: t.confidence,
          date: t.date,
        ),
  ]);
});

/// Remembers that two rows are two payments, so they are not offered again.
Future<void> rememberDistinct(WidgetRef ref, String a, String b) async {
  final kv = ref.read(kvStoreProvider);
  final cur = decodeDistinct(await kv.read(_distinctKey))..add(pairKey(a, b));
  await kv.write(_distinctKey, encodeDistinct(cur));
}

Future<void> forgetDistinct(WidgetRef ref, String a, String b) async {
  final kv = ref.read(kvStoreProvider);
  final cur = decodeDistinct(await kv.read(_distinctKey))
    ..remove(pairKey(a, b));
  await kv.write(_distinctKey, encodeDistinct(cur));
}

/// How many things are waiting.
final reviewCountProvider = Provider<AsyncValue<int>>(
  (ref) => ref.watch(reviewInboxProvider).whenData((q) => q.length),
);

/// Days the inbox reached zero. Kept on this device only.
class ReviewDaysController extends AsyncNotifier<Set<CalDate>> {
  @override
  Future<Set<CalDate>> build() async =>
      decodeZeroDays(await ref.read(kvStoreProvider).read(_kvKey));

  CalDate get _today => toDubaiDate(ref.read(reviewClockProvider)());

  /// Today counts as an inbox-zero day.
  Future<void> markToday() async {
    final days = withInboxZero(await future, _today);
    state = AsyncData(days);
    await ref.read(kvStoreProvider).write(_kvKey, encodeZeroDays(days));
  }
}

final reviewDaysProvider =
    AsyncNotifierProvider<ReviewDaysController, Set<CalDate>>(
      ReviewDaysController.new,
    );

/// The current streak, in days.
final reviewStreakProvider = Provider<int>((ref) {
  final days = ref.watch(reviewDaysProvider).value;
  if (days == null) return 0;
  return reviewStreak(days, toDubaiDate(ref.watch(reviewClockProvider)()));
});

/// A calm one-liner about what the card earns, or null when it earns nothing
/// worth saying (cash, a bank account, income).
String? rewardsNote(Transaction tx, List<CreditCard> cards) {
  if (tx.isIncome) return null;
  final card = cards.where((c) => c.id == tx.cardId).firstOrNull;
  if (card == null) return null;
  final rate = card.categoryRates[tx.category] ?? card.baseRate;
  if (rate <= 0) return null;
  final earned = tx.amount * rate / 100;
  final amount = earned >= 10
      ? earned.toStringAsFixed(0)
      : earned.toStringAsFixed(2);
  return 'Earns about AED $amount on ${card.name} (${_pct(rate)})';
}

String _pct(double r) =>
    '${r == r.roundToDouble() ? r.toStringAsFixed(0) : r.toStringAsFixed(1)}%';

DateTime _at(CalDate d) => DateTime(d.year, d.month, d.day, 12);

/// How far back a statement still asks questions.
const statementReviewDays = 100;

/// What a recent statement says about the ledger that needs one tap: a
/// captured payment the bank does not list (keep it or remove it) and a pair
/// that looks like one purchase seen twice. Purchases the statement had to add
/// are already in the ledger and reach the inbox like any other new payment.
final statementReviewItemsProvider = FutureProvider<List<ReviewItem>>((
  ref,
) async {
  // Rebuilds whenever the ledger changes, so a fixed item disappears.
  final txs = await ref.watch(transactionsProvider.future);
  final repo = ref.watch(repositoryProvider);
  final List<Statement> statements;
  try {
    statements = await ref.watch(statementsProvider.future);
  } on Object {
    return const [];
  }
  final now = ref.read(reviewClockProvider)();
  final byId = {for (final t in txs) t.id: t};
  final out = <ReviewItem>[];
  final seen = <String>{};
  for (final st in statements) {
    final end = st.periodEnd;
    if (st.state != CloseState.matched &&
        st.state != CloseState.mismatch &&
        st.state != CloseState.imported) {
      continue;
    }
    if (st.accountId == null ||
        end == null ||
        now.difference(end).inDays > statementReviewDays) {
      continue;
    }
    final Reconciliation r;
    try {
      r = await repo.reconciliation(st.id);
    } on Object {
      continue;
    }
    final bank = st.accountLabel;
    final mergedCaptured = {for (final m in r.merges) m.captured.transactionId};
    for (final m in r.merges) {
      final cap = byId[m.captured.transactionId], row = m.statementLine;
      if (cap == null || row.transactionId == null) continue;
      final id = 'stmt:merge:${cap.id}';
      if (!seen.add(id)) continue;
      final before = (cap.amount * 100).round();
      var merged = false;
      out.add(
        ReviewItem(
          id: id,
          kind: ReviewKind.other,
          txIds: [cap.id],
          amount: row.amount,
          confidence: 0.6,
          date: m.captured.date,
          title: 'Same purchase as on your $bank statement?',
          subtitle:
              'You captured ${cap.merchant} for AED ${cap.amount.toStringAsFixed(2)}. '
              'The statement lists ${row.description} for '
              'AED ${row.amount.toStringAsFixed(2)}.',
          acceptLabel: 'Same purchase',
          rejectLabel: 'Keep both',
          onAccept: () async {
            await repo.mergeStatementDuplicate(
              capturedId: cap.id,
              statementRowId: row.transactionId!,
            );
            merged = true;
          },
          onReject: () => repo.keepCapturedTransaction(cap.id),
          onUndo: () async {
            // Either answer can be taken back: a merge restores the row it
            // removed, "keep both" lifts the mark.
            if (merged) {
              await repo.undoStatementMerge(
                capturedId: cap.id,
                statementRowId: row.transactionId!,
                previousAmountMinor: before,
              );
            }
            await repo.keepCapturedTransaction(cap.id, keep: false);
          },
        ),
      );
    }
    for (final l in r.capturedOnly) {
      final id = l.transactionId;
      if (id == null || mergedCaptured.contains(id)) continue;
      final tx = byId[id];
      if (tx == null || !seen.add('stmt:extra:$id')) continue;
      out.add(
        ReviewItem(
          id: 'stmt:extra:$id',
          kind: ReviewKind.other,
          txIds: [id],
          amount: tx.amount,
          confidence: 0.6,
          date: tx.date,
          title: 'Not on your $bank statement',
          subtitle:
              '${tx.merchant} on ${l.date.day}/${l.date.month}. Is it a real '
              'payment, or a duplicate or a cancelled one?',
          acceptLabel: 'Real, keep it',
          rejectLabel: 'Remove it',
          onAccept: () => repo.keepCapturedTransaction(id),
          onReject: () => repo.deleteTransaction(id),
          onUndo: () async {
            await repo.restoreTransaction(id);
            await repo.keepCapturedTransaction(id, keep: false);
          },
        ),
      );
    }
  }
  return out;
});
