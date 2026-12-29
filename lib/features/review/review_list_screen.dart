import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/analytics/analytics.dart';
import '../../core/engine/receipts/receipt_category.dart';
import '../../core/engine/receipts/receipt_inbox.dart';
import '../../core/engine/review.dart';
import '../../core/engine/review_inbox.dart';
import '../../core/engine/types.dart';
import '../../core/engine/unread_message.dart';
import '../../core/learning/learning_controller.dart';
import '../../core/router/router.dart';
import '../../core/source/payment_source_provider.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/learning_hooks.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../categories/category_picker.dart';
import '../transactions/recategorise_sheet.dart';
import '../transactions/tx_detail_sheet.dart';
import 'review_state.dart';
import '../transactions/payment_amount.dart';

/// Everything waiting for a look, in one list. Payments with a category that
/// looks right are accepted together with one tap; anything that needs a
/// decision (a possible duplicate, a transfer, a statement question) has its
/// own two buttons on its row. The swipe-through stack stays one tap away.
class ReviewListScreen extends ConsumerStatefulWidget {
  const ReviewListScreen({super.key});
  @override
  ConsumerState<ReviewListScreen> createState() => _ReviewListScreenState();
}

class _ReviewListScreenState extends ConsumerState<ReviewListScreen> {
  bool _busy = false;

  Future<void> _afterChange() async {
    invalidateLedger(ref);
    final left = await ref.read(reviewInboxProvider.future);
    if (left.isEmpty && mounted) {
      ref.read(analyticsProvider).track(AnalyticsEvent.reviewInboxZero);
      Haptics.success();
      await ref.read(reviewDaysProvider.notifier).markToday();
    }
  }

  Future<void> _learn(
    Transaction tx,
    SpendCategory cat, {
    bool fix = false,
  }) async {
    unawaited(
      recordConfirmedCategory(ref.read(learningControllerProvider), tx, cat),
    );
    unawaited(
      rememberCategoryChoice(
        ref.read(merchantMemoryProvider),
        tx,
        cat,
        fix: fix,
      ),
    );
  }

  Future<void> _accept(Transaction tx) async {
    if (_busy) return;
    _busy = true;
    Haptics.light();
    try {
      await ref.read(repositoryProvider).setReviewed([tx.id], true);
      await _learn(tx, tx.category);
      ref.read(analyticsProvider).track(AnalyticsEvent.reviewSwiped('right'));
      await _afterChange();
    } finally {
      _busy = false;
    }
  }

  Future<void> _acceptAll(List<Transaction> txs) async {
    if (_busy || txs.isEmpty) return;
    _busy = true;
    Haptics.success();
    final ids = [for (final t in txs) t.id];
    try {
      await ref.read(repositoryProvider).setReviewed(ids, true);
      for (final t in txs) {
        await _learn(t, t.category);
      }
      ref.read(analyticsProvider).track(AnalyticsEvent.reviewSwiped('right'));
      if (!mounted) return;
      final repo = ref.read(repositoryProvider);
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            // An action would keep it up for good (and queue every later
            // note behind it): let it go like any other.
            persist: false,
            content: Text('Accepted ${ids.length}'),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () async {
                await repo.setReviewed(ids, false);
                if (mounted) invalidateLedger(ref);
              },
            ),
          ),
        );
      await _afterChange();
    } finally {
      _busy = false;
    }
  }

  Future<void> _changeCategory(Transaction tx) async {
    if (_busy) return;
    final picked = await pickCategory(
      context,
      selected: tx.category,
      title: 'Category',
    );
    if (picked == null || !mounted) return;
    _busy = true;
    try {
      final repo = ref.read(repositoryProvider);
      if (picked != tx.category) {
        final scoped = await recategoriseWithScope(
          context,
          ref,
          tx: tx,
          to: picked,
        );
        if (!scoped) await repo.recategorise(tx.id, picked);
        await _learn(tx, picked, fix: true);
      }
      await repo.setReviewed([tx.id], true);
      await _afterChange();
    } finally {
      _busy = false;
    }
  }

  Future<void> _decide(ReviewItem item, {required bool accept}) async {
    if (_busy) return;
    _busy = true;
    Haptics.light();
    try {
      final repo = ref.read(repositoryProvider);
      switch (item.kind) {
        case ReviewKind.transfer:
          await repo.resolveTransfer(item.txIds.first, isTransfer: accept);
        case ReviewKind.duplicate:
          if (accept) {
            await repo.deleteTransaction(item.txIds[1]);
            await repo.setReviewed([item.txIds.first], true);
          } else {
            await rememberDistinct(ref, item.txIds[0], item.txIds[1]);
          }
        case ReviewKind.other:
          await (accept ? item.onAccept : item.onReject)?.call();
        case ReviewKind.category:
          break;
      }
      ref
          .read(analyticsProvider)
          .track(AnalyticsEvent.reviewSwiped(accept ? 'right' : 'left'));
      ref.invalidate(reviewInboxProvider);
      await _afterChange();
    } finally {
      _busy = false;
    }
  }

  /// One tap: books the message with its best guess (amount, currency,
  /// direction, card digits). The statement check settles it later.
  Future<void> _addUnread(UnreadMessage u) async {
    final g = u.guess;
    final p = ref.read(ingestPipelineProvider);
    if (g == null || p == null || _busy) return;
    _busy = true;
    Haptics.light();
    try {
      await p.addUnread(
        u.id,
        amountMinor: g.amountMinor,
        currency: g.currency,
        direction: g.direction,
        last4: g.last4,
      );
      ref.invalidate(unreadMessagesProvider);
      ref.invalidate(reviewInboxProvider);
      await _afterChange();
    } finally {
      _busy = false;
    }
  }

  Future<void> _dismissUnread(UnreadMessage u) async {
    final p = ref.read(ingestPipelineProvider);
    if (p == null) return;
    await p.dismissUnread(u.id);
    ref.invalidate(unreadMessagesProvider);
  }

  /// A held receipt was linked or dismissed: refresh the receipt queues and
  /// the ledger (a link adds notes/category to the charge; amounts never
  /// change), then let the usual inbox-zero check run only if no receipt is
  /// still due.
  Future<void> _afterReceiptChange(String message) async {
    ref.invalidate(heldReceiptsDueProvider);
    ref.invalidate(receiptsWaitingProvider);
    invalidateLedger(ref);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(persist: false, content: Text(message)));
    final left = await ref.read(heldReceiptsDueProvider.future);
    if (left.isEmpty) await _afterChange();
  }

  /// The person picked which charge a held receipt belongs to. Linking only
  /// enriches that charge; it never creates or re-counts spend.
  Future<void> _linkReceipt(HeldReceipt held, Transaction tx) async {
    final svc = ref.read(receiptServiceProvider);
    if (svc == null || _busy) return;
    _busy = true;
    Haptics.light();
    try {
      final ok = await svc.linkManually(held.receipt.messageId, tx.id);
      await _afterReceiptChange(
        ok
            ? 'Receipt linked. The amount has not changed.'
            : 'That charge already has a receipt.',
      );
    } finally {
      _busy = false;
    }
  }

  /// The person said they paid a receipt Pulse asked about: it becomes a
  /// payment, marked as from the shop's receipt email.
  Future<void> _addReceipt(HeldReceipt held) async {
    final svc = ref.read(receiptServiceProvider);
    if (svc == null || _busy) return;
    _busy = true;
    Haptics.light();
    try {
      final ok = await svc.addHeld(held.receipt.messageId);
      await _afterReceiptChange(
        ok
            ? 'Added as a payment from the receipt email.'
            : 'Could not add this receipt.',
      );
    } finally {
      _busy = false;
    }
  }

  Future<void> _dismissReceipt(HeldReceipt held) async {
    final svc = ref.read(receiptServiceProvider);
    if (svc == null || _busy) return;
    _busy = true;
    Haptics.light();
    try {
      await svc.dismiss(held.receipt.messageId);
      await _afterReceiptChange('Receipt dismissed. No payment was changed.');
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final inbox = ref.watch(reviewInboxProvider);
    final txs = ref.watch(transactionsProvider).value ?? const <Transaction>[];
    final byId = {for (final t in txs) t.id: t};
    final streak = ref.watch(reviewStreakProvider);
    final items = inbox.value;
    final checks = <(ReviewItem, Transaction)>[];
    final decisions = <ReviewItem>[];
    for (final i in items ?? const <ReviewItem>[]) {
      final tx = i.txIds.isEmpty ? null : byId[i.txIds.first];
      if (i.kind == ReviewKind.category && tx != null) {
        checks.add((i, tx));
      } else if (i.kind != ReviewKind.category) {
        decisions.add(i);
      }
    }
    final unread =
        ref.watch(unreadMessagesProvider).value ?? const <UnreadMessage>[];
    final heldDue =
        ref.watch(heldReceiptsDueProvider).value ?? const <HeldReceipt>[];
    final receiptsWaiting = ref.watch(receiptsWaitingProvider).value ?? 0;
    final total =
        checks.length + decisions.length + unread.length + heldDue.length;
    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.md,
                Space.sm,
                Space.gutter,
                0,
              ),
              child: Row(
                children: [
                  RoundIconButton(
                    icon: Icons.close_rounded,
                    label: 'Close',
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Text('Review', style: context.tt.titleMedium),
                        if (total > 0)
                          Text('$total to check', style: context.tt.bodySmall),
                      ],
                    ),
                  ),
                  TextAction(
                    'Swipe',
                    key: const Key('review-swipe-instead'),
                    onTap: () => context.push(Routes.reviewStack),
                  ),
                ],
              ),
            ),
            Expanded(
              child: items == null
                  ? const SizedBox.shrink()
                  : total == 0 && receiptsWaiting == 0
                  ? _Zero(
                      streak: streakLabel(streak),
                      onDone: () => Navigator.of(context).maybePop(),
                    )
                  : ListView(
                      padding: const EdgeInsets.only(bottom: Space.xl),
                      children: [
                        if (unread.isNotEmpty) ...[
                          const _Heading("Couldn't read, tap to review"),
                          for (final u in unread)
                            _UnreadRow(
                              key: ValueKey('review-unread-${u.id}'),
                              u,
                              onAdd: () => _addUnread(u),
                              onDismiss: () => _dismissUnread(u),
                            ),
                        ],
                        if (heldDue.isNotEmpty) ...[
                          const _Heading('Receipts with no matching charge'),
                          for (final h in heldDue)
                            _HeldReceiptRow(
                              key: ValueKey(
                                'review-receipt-${h.receipt.messageId}',
                              ),
                              h,
                              byId,
                              onLink: (tx) => _linkReceipt(h, tx),
                              onAdd: () => _addReceipt(h),
                              onDismiss: () => _dismissReceipt(h),
                            ),
                        ],
                        if (decisions.isNotEmpty) ...[
                          const _Heading('Needs your call'),
                          for (final d in decisions)
                            _DecisionRow(
                              d,
                              byId,
                              onAccept: () => _decide(d, accept: true),
                              onReject: () => _decide(d, accept: false),
                            ),
                        ],
                        if (checks.isNotEmpty) ...[
                          _Heading(
                            decisions.isEmpty
                                ? 'New payments'
                                : 'New payments, category looks right?',
                          ),
                          for (final (i, tx) in checks)
                            _CheckRow(
                              key: ValueKey('review-row-${i.id}'),
                              tx,
                              onAccept: () => _accept(tx),
                              onChange: () => _changeCategory(tx),
                              onOpen: () => showPulseSheet<void>(
                                context,
                                full: true,
                                builder: (_) => TxDetailSheet(tx: tx),
                              ),
                            ),
                        ],
                        if (receiptsWaiting > 0) ...[
                          const _Heading('Still waiting for a charge'),
                          _ReceiptsWaitingNote(receiptsWaiting),
                        ],
                      ],
                    ),
            ),
            if (checks.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.md,
                  Space.gutter,
                  Space.lg,
                ),
                child: PrimaryButton(
                  key: const Key('review-accept-all'),
                  label: 'Accept all ${checks.length}',
                  icon: Icons.done_all_rounded,
                  onPressed: () => _acceptAll([for (final (_, t) in checks) t]),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      Space.gutter,
      Space.lg,
      Space.gutter,
      Space.xs,
    ),
    child: Text(
      text,
      style: context.tt.labelLarge!.copyWith(color: context.pc.textSecondary),
    ),
  );
}

/// A new payment: what it is, the category Pulse chose, and one tap to accept.
class _CheckRow extends StatelessWidget {
  const _CheckRow(
    this.tx, {
    super.key,
    required this.onAccept,
    required this.onChange,
    required this.onOpen,
  });
  final Transaction tx;
  final VoidCallback onAccept;
  final VoidCallback onChange;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
      child: Column(
        children: [
          ListRow(
            leading: MerchantMark.forTx(tx),
            title: tx.merchant,
            subtitle: DateFormat('d MMM, HH:mm').format(tx.date),
            trailing: Text(
              paymentAmountText(tx, sign: true),
              style: PulseTheme.amount(
                tx.isIncome ? c.positive : c.textPrimary,
              ),
            ),
            onTap: onOpen,
          ),
          Padding(
            padding: const EdgeInsets.only(
              left: ListRow.leadingInset,
              bottom: Space.sm,
            ),
            child: Row(
              children: [
                Flexible(
                  child: ActionChip(
                    key: ValueKey('review-cat-${tx.id}'),
                    avatar: const Icon(Icons.expand_more_rounded, size: 18),
                    label: Text(
                      tx.category.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onPressed: onChange,
                  ),
                ),
                const Spacer(),
                IconButton(
                  key: ValueKey('review-ok-${tx.id}'),
                  tooltip: 'Looks right',
                  icon: Icon(
                    Icons.check_circle_outline_rounded,
                    color: c.accent,
                  ),
                  onPressed: onAccept,
                ),
              ],
            ),
          ),
          const Hairline(indent: ListRow.leadingInset),
        ],
      ),
    );
  }
}

/// A duplicate, a transfer or a statement question, with its two answers.
class _DecisionRow extends StatelessWidget {
  const _DecisionRow(
    this.item,
    this.byId, {
    required this.onAccept,
    required this.onReject,
  });
  final ReviewItem item;
  final Map<String, Transaction> byId;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final first = item.txIds.isEmpty ? null : byId[item.txIds.first];
    final merchant = first?.merchant ?? 'A payment';
    final amount = first == null ? '' : paymentAmountPlain(first);
    final (title, sub, yes, no) = switch (item.kind) {
      ReviewKind.transfer => (
        '$merchant, $amount',
        'Looks like money moved between your own accounts.',
        'Yes, a transfer',
        'Not a transfer',
      ),
      ReviewKind.duplicate => (
        '$merchant, $amount',
        'Seems to appear twice. Is it one payment?',
        'Same payment',
        'Keep both',
      ),
      _ => (
        item.title ?? merchant,
        item.subtitle ?? '',
        item.acceptLabel ?? 'Yes',
        item.rejectLabel ?? 'Not now',
      ),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.gutter,
        vertical: Space.sm,
      ),
      child: SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // The shop's mark, as on every payment row (#338).
                if (item.merchant != null) ...[
                  MerchantMark(
                    merchant: item.merchant!,
                    category: SpendCategory.other,
                  ),
                  const SizedBox(width: Space.md),
                ] else if (first != null) ...[
                  MerchantMark.forTx(first),
                  const SizedBox(width: Space.md),
                ],
                Expanded(child: Text(title, style: context.tt.titleSmall)),
              ],
            ),
            if (sub.isNotEmpty) ...[
              const SizedBox(height: Space.xs),
              Text(sub, style: context.tt.bodySmall),
            ],
            const SizedBox(height: Space.md),
            if (yes.length > 13 || no.length > 13) ...[
              PrimaryButton(label: yes, onPressed: onAccept),
              const SizedBox(height: Space.sm),
              PrimaryButton(label: no, secondary: true, onPressed: onReject),
            ] else
              Row(
                children: [
                  Expanded(
                    child: PrimaryButton(
                      label: no,
                      secondary: true,
                      onPressed: onReject,
                    ),
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: PrimaryButton(label: yes, onPressed: onAccept),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// A bank or wallet message nothing could read: what it says, the best
/// guess, and one tap to add it (or set it aside).
class _UnreadRow extends StatelessWidget {
  const _UnreadRow(
    this.u, {
    super.key,
    required this.onAdd,
    required this.onDismiss,
  });
  final UnreadMessage u;
  final VoidCallback onAdd;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final g = u.guess;
    final amount = g == null
        ? null
        // In its own currency; AED reads exactly as before (#583).
        : Money.fmt(g.amountMinor / 100, g.currency);
    final verb = g?.direction == Direction.credit ? 'in' : 'spent';
    final from = u.sender == null ? '' : '${u.sender}, ';
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.gutter,
        vertical: Space.sm,
      ),
      child: SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              amount == null ? 'A message about money' : '$amount $verb?',
              style: context.tt.titleSmall,
            ),
            const SizedBox(height: Space.xs),
            Text(
              '$from${DateFormat('d MMM, HH:mm').format(u.receivedAt.toLocal())}',
              style: context.tt.bodySmall,
            ),
            const SizedBox(height: Space.xs),
            Text(
              u.text,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: context.tt.bodySmall,
            ),
            const SizedBox(height: Space.md),
            Row(
              children: [
                Expanded(
                  child: PrimaryButton(
                    key: ValueKey('review-unread-skip-${u.id}'),
                    label: 'Not a payment',
                    secondary: true,
                    onPressed: onDismiss,
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: PrimaryButton(
                    key: ValueKey('review-unread-add-${u.id}'),
                    label: 'Add it',
                    onPressed: g == null ? null : onAdd,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A receipt email whose card charge never arrived (or fitted two charges
/// equally well). It is honest about the money: not counted anywhere until
/// the person adds it or links it to a charge, and linking never changes an
/// amount. "Did you pay this?": Add books it as a payment from the receipt
/// email, Not mine drops the receipt and touches no payment. With candidate
/// charges the person can instead pick the one it belongs to.
class _HeldReceiptRow extends StatelessWidget {
  const _HeldReceiptRow(
    this.held,
    this.byId, {
    super.key,
    required this.onLink,
    required this.onAdd,
    required this.onDismiss,
  });
  final HeldReceipt held;
  final Map<String, Transaction> byId;
  final ValueChanged<Transaction> onLink;
  final VoidCallback onAdd;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final r = held.receipt;
    final name = (r.venue?.isNotEmpty ?? false) ? r.venue! : r.merchantName;
    final shown = r.totalMinor == null
        ? 'No amount on receipt'
        // In its own currency; AED reads exactly as before (#583).
        : Money.fmt(r.totalMinor! / 100, r.currency);
    // A refund email (#511) waits for the money coming back to the card.
    final amount = r.isRefund && r.totalMinor != null ? '+$shown' : shown;
    final when = DateFormat('d MMM, HH:mm').format(r.when.toLocal());
    final via = name == r.merchantName ? '' : ' via ${r.merchantName}';
    final card = r.cardLast4 == null ? '' : ' · card ····${r.cardLast4}';
    final category =
        SpendCategory.byId(categoryFromReceipt(r)) ??
        (r.dining ? SpendCategory.dining : SpendCategory.shopping);
    final candidates = [
      for (final id in held.ambiguousWith)
        if (byId[id] != null) byId[id]!,
    ];
    // A purchase with a total can be added as a payment in one tap.
    final canAdd = r.hasAmount && !r.isRefund;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.gutter,
        vertical: Space.sm,
      ),
      child: SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                MerchantMark(merchant: name, category: category, size: 40),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: context.tt.titleSmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$when$via$card',
                        style: context.tt.bodySmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Space.md),
                Flexible(
                  child: Text(
                    amount,
                    style: PulseTheme.amount(c.textPrimary),
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.md),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.receipt_long_rounded, size: 18, color: c.warning),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    candidates.isEmpty
                        ? r.isRefund
                              ? 'Refund email with no matching card credit '
                                    'yet, so it is not counted in your '
                                    'spending.'
                              : canAdd
                              ? 'No matching charge yet. Did you pay this? '
                                    'It is not counted in your spending '
                                    'until you add it.'
                              : 'No matching charge yet, so this receipt is not '
                                    'counted in your spending.'
                        : held.ask
                        ? 'Did you pay this? A charge of the same amount '
                              'may be it, so it is not counted yet. Pick '
                              'the charge, or add it as a new payment.'
                        : 'This receipt fits more than one charge, so it is '
                              'not counted yet. Pick the charge it belongs to.',
                    style: context.tt.bodySmall,
                  ),
                ),
              ],
            ),
            if (candidates.isNotEmpty) ...[
              const SizedBox(height: Space.md),
              for (final tx in candidates) ...[
                _ReceiptCandidate(
                  key: ValueKey('review-receipt-link-${r.messageId}-${tx.id}'),
                  tx,
                  onTap: () => onLink(tx),
                ),
                const SizedBox(height: Space.sm),
              ],
            ] else
              const SizedBox(height: Space.md),
            if (canAdd && (candidates.isEmpty || held.ask)) ...[
              PrimaryButton(
                key: ValueKey('review-receipt-add-${r.messageId}'),
                label: 'Add payment',
                onPressed: onAdd,
              ),
              const SizedBox(height: Space.sm),
            ],
            PrimaryButton(
              key: ValueKey('review-receipt-dismiss-${r.messageId}'),
              label: canAdd ? 'Not mine' : 'Dismiss receipt',
              secondary: true,
              onPressed: onDismiss,
            ),
          ],
        ),
      ),
    );
  }
}

/// One charge a held receipt could belong to: tap to link. At least 52pt
/// tall so the pick is an easy, accessible target.
class _ReceiptCandidate extends ConsumerWidget {
  const _ReceiptCandidate(this.tx, {super.key, required this.onTap});
  final Transaction tx;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final when = DateFormat('d MMM, HH:mm').format(tx.date);
    return Semantics(
      button: true,
      label:
          'Link this receipt to ${tx.merchant}, ${paymentAmountPlain(tx)}, $when',
      child: Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(
            horizontal: Space.md,
            vertical: Space.sm,
          ),
          decoration: BoxDecoration(
            color: c.surfaceElevated,
            borderRadius: BorderRadius.circular(Radii.md),
          ),
          child: Row(
            children: [
              MerchantMark.forTx(tx),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      tx.merchant,
                      style: context.tt.titleSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '$when · ${sourceOfTx(ref, tx).label}',
                      style: context.tt.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.md),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    paymentAmountPlain(tx),
                    style: PulseTheme.amount(c.textPrimary),
                  ),
                  Text(
                    'Link',
                    style: context.tt.labelLarge!.copyWith(color: c.accent),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Receipts still inside their hold window: nothing to decide yet, but the
/// person can see they exist and that they are not counted.
class _ReceiptsWaitingNote extends StatelessWidget {
  const _ReceiptsWaitingNote(this.count);
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.gutter,
        vertical: Space.sm,
      ),
      child: SurfaceCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.schedule_rounded, size: 20, color: c.accent),
            const SizedBox(width: Space.md),
            Expanded(
              child: Text(
                count == 1
                    ? '1 receipt is waiting for its card charge. It is not '
                          'counted yet: if no charge arrives, Pulse adds it '
                          'from the receipt or asks you here.'
                    : '$count receipts are waiting for their card charges. '
                          'They are not counted yet: if no charge arrives, '
                          'Pulse adds them from the receipts or asks you '
                          'here.',
                style: context.tt.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Zero extends StatelessWidget {
  const _Zero({required this.streak, required this.onDone});
  final String? streak;
  final VoidCallback onDone;
  @override
  Widget build(BuildContext context) => EmptyState(
    icon: Icons.check_rounded,
    title: 'All caught up',
    message: streak ?? 'Nothing is waiting for you.',
    action: PrimaryButton(label: 'Done', expand: false, onPressed: onDone),
  );
}
