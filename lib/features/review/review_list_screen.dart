import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/analytics/analytics.dart';
import '../../core/engine/review.dart';
import '../../core/engine/review_inbox.dart';
import '../../core/learning/learning_controller.dart';
import '../../core/router/router.dart';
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
    final total = checks.length + decisions.length;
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
                  : total == 0
                  ? _Zero(
                      streak: streakLabel(streak),
                      onDone: () => Navigator.of(context).maybePop(),
                    )
                  : ListView(
                      padding: const EdgeInsets.only(bottom: Space.xl),
                      children: [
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
            leading: CategoryIcon.well(tx.category),
            title: tx.merchant,
            subtitle: DateFormat('d MMM, HH:mm').format(tx.date),
            trailing: Text(
              Money.aed(tx.signed, sign: true),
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
    final amount = first == null ? '' : Money.aed(first.amount);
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
            Text(title, style: context.tt.titleSmall),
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
