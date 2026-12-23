import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../capture/providers.dart';
import '../../core/ai/ai_review.dart';
import '../../core/ai/ai_review_providers.dart';
import '../../core/ai/local_model.dart';
import '../../core/engine/dates.dart';
import '../../core/engine/dedupe.dart'
    show AlertMarker, alertMarkerFor, identicalAlertKey;
import '../../core/engine/review.dart';
import '../../core/engine/review_inbox.dart';
import '../../core/source/payment_source.dart' show cardSourceName;
import '../../data/capture_health_providers.dart';
import '../../data/models.dart';
import '../../core/engine/recurring_plan.dart' show RecChoice;
import '../../core/engine/subscriptions.dart';
import '../../data/home_currency_providers.dart';
import '../../data/providers.dart';
import '../../data/recurring_providers.dart';
import '../recurring/subscriptions_list.dart' show flagText;
import '../../core/utils/money.dart';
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
  final identical = await _identicalAlerts(ref);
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
        identicalAlerts: identical[t.id] ?? const {},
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

  final byId = {for (final t in txs) t.id: t};
  final fromStatements = await ref.watch(statementReviewItemsProvider.future);
  final quiet = await ref.watch(captureReviewItemsProvider.future);
  final inPair = {for (final p in pairs) ...p};
  // Moves the on-device AI made, each with a way to put it back.
  final aiMoves = [
    for (final c in await ref.watch(aiOpenChangesProvider.future))
      if (byId.containsKey(c.txId)) c,
  ];
  final aiMoved = {for (final c in aiMoves) c.txId};
  final reviewer = AiReviewer(
    model: FakeLocalModel(), // only keep() and putBack() are used here
    repo: ref.read(repositoryProvider),
    log: ref.read(aiChangeLogProvider),
    memory: ref.read(aiMemoryProvider),
  );
  final container = ref.container;
  Future<void> aiDone(Future<void> Function() f) async {
    await f();
    container.invalidate(aiOpenChangesProvider);
    invalidateLedgerIn(container);
  }

  final repo = ref.read(repositoryProvider);
  Future<void> answered(Future<void> Function() f) async {
    await f();
    invalidateLedgerIn(container);
  }

  // "Are these two the same money?" once per pair, asked on the debit (#701).
  final moves = [
    for (final t in txs)
      if (!t.isIncome && byId[t.maybeLinkedTo] != null) (t, byId[t.maybeLinkedTo]!),
  ];
  final inMove = {
    for (final (a, b) in moves) ...[a.id, b.id],
  };
  // A bill payment that fits two cards' bills (#703).
  final whichCard = [
    for (final t in txs)
      if (t.maybePays.length == 2 && !t.reviewed) t,
  ];
  final asked = {...inMove, for (final t in whichCard) t.id};
  final cardNames = whichCard.isEmpty
      ? const <String, String>{}
      : {
          for (final c in await ref.read(myCardsProvider.future))
            c.id: cardSourceName(c),
        };

  return orderInbox([
    for (final (out, into) in moves)
      ReviewItem(
        id: 'move:${out.id}|${into.id}',
        kind: ReviewKind.other,
        txIds: [out.id, into.id],
        amount: out.shownAmount,
        currency: out.shownCurrency,
        confidence: 0.3,
        date: out.date,
        title: 'Is this the same money?',
        subtitle: moveQuestion(out, into),
        acceptLabel: 'Same money',
        rejectLabel: 'Not the same',
        onAccept: () => answered(
          () => repo.resolveMovePair(out.id, into.id, same: true),
        ),
        onReject: () => answered(
          () => repo.resolveMovePair(out.id, into.id, same: false),
        ),
        onUndo: () => answered(
          () => repo.resolveMovePair(out.id, into.id, same: null),
        ),
      ),
    for (final t in whichCard)
      if (cardNames[t.maybePays[0]] != null &&
          cardNames[t.maybePays[1]] != null)
        ReviewItem(
          id: 'pays:${t.id}',
          kind: ReviewKind.other,
          txIds: [t.id],
          amount: t.shownAmount,
          currency: t.shownCurrency,
          confidence: 0.3,
          date: t.date,
          title: 'Which card did this pay?',
          subtitle: 'Both cards have a bill of this amount.',
          acceptLabel: cardNames[t.maybePays[0]]!,
          rejectLabel: cardNames[t.maybePays[1]]!,
          onAccept: () => answered(() async {
            await repo.setBillPaymentCard(t.id, t.maybePays[0]);
            await repo.setReviewed([t.id], true);
          }),
          onReject: () => answered(() async {
            await repo.setBillPaymentCard(t.id, t.maybePays[1]);
            await repo.setReviewed([t.id], true);
          }),
        ),
    for (final c in aiMoves)
      ReviewItem(
        id: 'ai:${c.id}',
        kind: ReviewKind.other,
        txIds: [c.txId],
        // In the currency the payment is shown in (#635).
        amount: byId[c.txId]!.shownAmount,
        currency: byId[c.txId]!.shownCurrency,
        confidence: 0.5,
        date: byId[c.txId]!.date,
        title: '${c.merchant}: AI moved it to ${c.toLabel}',
        subtitle: 'It was ${c.fromLabel}. Checked on this phone.',
        acceptLabel: 'Looks right',
        rejectLabel: 'Move it back',
        onAccept: () => aiDone(() => reviewer.keep(c)),
        onReject: () => aiDone(() => reviewer.putBack(c)),
      ),
    ...quiet,
    ...fromStatements,
    for (final p in pairs)
      ReviewItem(
        id: 'dup:${pairKey(p[0], p[1])}',
        kind: ReviewKind.duplicate,
        txIds: p,
        amount: byId[p[0]]!.shownAmount,
        currency: byId[p[0]]!.shownCurrency,
        date: byId[p[0]]!.date,
      ),
    for (final i in radar.items)
      if (!i.confirmed && (i.needsLook || i.flags.contains(SubFlag.newSub)))
        ReviewItem(
          id: 'sub:${i.key}',
          kind: ReviewKind.other,
          amount: i.amountMinor / 100,
          currency: ref.read(homeCurrencyProvider).code,
          confidence: 0.4,
          date: _at(i.candidate?.lastOn ?? i.series!.lastChargeOn),
          title: i.merchant,
          merchant: i.merchant,
          subtitle: flagText(i, ref.read(homeCurrencyProvider).code),
          acceptLabel: 'Keep, remind me',
          rejectLabel: 'Not a subscription',
          onAccept: () => decide(i, RecChoice.confirmed),
          onReject: () => decide(i, RecChoice.ignored),
          onUndo: () => decide(i, null),
        ),
    for (final t in txs)
      if (!t.reviewed &&
          !inPair.contains(t.id) &&
          !aiMoved.contains(t.id) &&
          !asked.contains(t.id))
        ReviewItem(
          id: 'tx:${t.id}',
          kind: t.isOwnTransfer ? ReviewKind.transfer : ReviewKind.category,
          txIds: [t.id],
          amount: t.shownAmount,
          currency: t.shownCurrency,
          confidence: t.confidence,
          date: t.date,
        ),
  ]);
});

/// Both sides of a possible move, in words: "AED 10,000.00 left Mashreq, and
/// ₹2,28,500.00 reached HDFC Bank. That is ₹22.85 for each dirham."
String moveQuestion(Transaction out, Transaction into) {
  final a = Money.fmt(out.shownAmount, out.shownCurrency);
  final b = Money.fmt(into.shownAmount, into.shownCurrency);
  final said = '$a left ${out.accountLabel}, and $b reached '
      '${into.accountLabel}.';
  if (out.shownCurrency == into.shownCurrency || out.shownAmount == 0) {
    final fee = out.shownAmount - into.shownAmount;
    return fee > 0.004
        ? '$said The difference is ${Money.fmt(fee, out.shownCurrency)}.'
        : said;
  }
  final rate = into.shownAmount / out.shownAmount;
  return '$said That is ${Money.fmt(rate, into.shownCurrency)} '
      'for each ${Money.fmt(1, out.shownCurrency, decimals: false)}.';
}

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
  // Messages nothing could read and receipts due for review wait in the
  // same list, so they count too. Receipts still inside their hold window
  // do not: nothing is asked of the person yet.
  (ref) => ref
      .watch(reviewInboxProvider)
      .whenData(
        (q) =>
            q.length +
            (ref.watch(unreadMessagesProvider).value?.length ?? 0) +
            (ref.watch(heldReceiptsDueProvider).value?.length ?? 0),
      ),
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
  return 'Earns about AED $amount on ${cardSourceName(card)} (${_pct(rate)})';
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
          amount: tx.shownAmount,
          currency: tx.shownCurrency,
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

/// Word-identical alert hashes per transaction, from the on-device raw
/// ingests (never synced). Only recent rows: an identical repeat older than
/// a week is left to the statement check, and the raw text itself is hashed
/// here and never leaves this function.
Future<Map<String, Map<String, AlertMarker>>> _identicalAlerts(Ref ref) async {
  final db = ref.read(localDatabaseProvider);
  if (db == null) return const {};
  final since = ref
      .read(reviewClockProvider)()
      .subtract(const Duration(days: 8));
  final rows =
      await (db.select(db.rawIngests)
            ..where(
              (r) =>
                  r.transactionId.isNotNull() &
                  r.createdAt.isBiggerThanValue(since),
            )
            ..orderBy([(r) => OrderingTerm.desc(r.createdAt)])
            ..limit(2000))
          .get();
  final out = <String, Map<String, AlertMarker>>{};
  for (final r in rows) {
    try {
      final p = jsonDecode(r.payload) as Map;
      final text = '${p['raw_text'] ?? ''}';
      final key = identicalAlertKey(
        channel: r.channel,
        sender: p['sender'] as String?,
        text: text,
      );
      if (key == null) continue;
      (out[r.transactionId!] ??= {})[key] = alertMarkerFor(text);
    } on Object {
      continue;
    }
  }
  return out;
}
