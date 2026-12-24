import 'dart:async';

import '../../core/learning/learning_controller.dart';
import '../../core/source/payment_source_provider.dart';
import '../../data/learning_hooks.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/analytics/analytics.dart';
import '../../core/engine/habit_model.dart';
import '../../core/engine/review.dart';
import '../../core/engine/review_inbox.dart';
import '../../core/engine/superapps.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../categories/category_picker.dart';
import '../transactions/recategorise_sheet.dart';
import '../transactions/tx_detail_sheet.dart';
import 'review_state.dart';
import '../transactions/payment_amount.dart';

enum _Dir { right, left }

class _Done {
  const _Done(this.item, this.dir, {this.fixed});
  final ReviewItem item;
  final _Dir dir;

  /// Set when a duplicate was merged: the row that was removed.
  final String? fixed;
}

/// One thing at a time: a payment to check, a transfer to confirm, or two
/// rows that may be one payment. Swipe right when it looks right, left to fix
/// it. Nothing opens a popup except the category picker for a real fix.
class ReviewScreen extends ConsumerStatefulWidget {
  const ReviewScreen({super.key});

  @override
  ConsumerState<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends ConsumerState<ReviewScreen>
    with SingleTickerProviderStateMixin {
  /// Top card first. Null while loading.
  List<ReviewItem>? _stack;
  Map<String, Transaction> _txs = {};
  final _history = <_Done>[];

  late final AnimationController _anim = AnimationController(vsync: this);
  double _dx = 0;
  double _from = 0;
  double _to = 0;
  bool _busy = false;
  bool _crossed = false;

  static const _threshold = 96.0;

  @override
  void initState() {
    super.initState();
    _anim.addListener(() {
      setState(
        () => _dx = _from + (_to - _from) * Motion.curve.transform(_anim.value),
      );
    });
    _load();
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final q = await ref.read(reviewInboxProvider.future);
    final all = await ref.read(repositoryProvider).transactions();
    if (!mounted) return;
    setState(() {
      _txs = {for (final t in all) t.id: t};
      _stack = List.of(q);
    });
    if (q.isEmpty) _zero(quiet: true);
  }

  bool get _reduced => MediaQuery.disableAnimationsOf(context);

  Future<void> _move(double to, {Duration? duration}) async {
    final d = _reduced ? Duration.zero : (duration ?? Motion.base);
    _from = _dx;
    _to = to;
    if (d == Duration.zero) {
      setState(() => _dx = to);
      return;
    }
    _anim.duration = d;
    await _anim.forward(from: 0);
  }

  // ---- gestures --------------------------------------------------------------

  void _onDrag(DragUpdateDetails d) {
    if (_busy) return;
    setState(() => _dx += d.delta.dx);
    final over = _dx.abs() > _threshold;
    if (over && !_crossed) Haptics.tap();
    _crossed = over;
  }

  void _onDragEnd(DragEndDetails d) {
    if (_busy) return;
    final v = d.primaryVelocity ?? 0;
    final go = _dx.abs() > _threshold || v.abs() > 900;
    _crossed = false;
    if (!go) {
      _move(0, duration: Motion.fast);
      return;
    }
    final right = _dx != 0 ? _dx > 0 : v > 0;
    right ? swipeRight() : swipeLeft();
  }

  // ---- actions -----------------------------------------------------------------

  Transaction? _tx(ReviewItem i) =>
      i.txIds.isEmpty ? null : _txs[i.txIds.first];

  Future<void> swipeRight() async {
    final stack = _stack;
    if (_busy || stack == null || stack.isEmpty) return;
    _busy = true;
    final item = stack.first;
    Haptics.light();
    await _move(_width * 1.2);
    final repo = ref.read(repositoryProvider);
    String? removed;
    switch (item.kind) {
      case ReviewKind.transfer:
        await repo.resolveTransfer(item.txIds.first, isTransfer: true);
      case ReviewKind.duplicate:
        // Same payment: keep the first, drop the second.
        removed = item.txIds[1];
        await repo.deleteTransaction(removed);
        await repo.setReviewed([item.txIds.first], true);
      case ReviewKind.other:
        await item.onAccept?.call();
      case ReviewKind.category:
        final tx = _tx(item)!;
        await repo.setReviewed([tx.id], true);
        unawaited(
          recordConfirmedCategory(
            ref.read(learningControllerProvider),
            tx,
            tx.category,
          ),
        );
        unawaited(
          rememberCategoryChoice(
            ref.read(merchantMemoryProvider),
            tx,
            tx.category,
          ),
        );
    }
    ref.read(analyticsProvider).track(AnalyticsEvent.reviewSwiped('right'));
    _finish(item, _Dir.right, fixed: removed);
  }

  Future<void> swipeLeft() async {
    final stack = _stack;
    if (_busy || stack == null || stack.isEmpty) return;
    _busy = true;
    final item = stack.first;
    final repo = ref.read(repositoryProvider);
    switch (item.kind) {
      case ReviewKind.transfer:
        // One tap, no sheet: it was real spending after all.
        Haptics.light();
        await _move(-_width * 1.2);
        await repo.resolveTransfer(item.txIds.first, isTransfer: false);
      case ReviewKind.duplicate:
        // Two payments: remember it, and each is checked on its own next.
        Haptics.light();
        await _move(-_width * 1.2);
        await rememberDistinct(ref, item.txIds[0], item.txIds[1]);
        ref.invalidate(reviewInboxProvider);
        final q = await ref.read(reviewInboxProvider.future);
        if (!mounted) return;
        setState(() {
          // The two rows now come up one by one, in order.
          final known = {for (final i in _stack!) i.id};
          _stack!.removeAt(0);
          _stack!.insertAll(0, [
            for (final i in q)
              if (!known.contains(i.id) && i.txIds.any(item.txIds.contains)) i,
          ]);
          _history.add(_Done(item, _Dir.left));
          _dx = 0;
          _busy = false;
          _crossed = false;
        });
        ref.read(analyticsProvider).track(AnalyticsEvent.reviewSwiped('left'));
        return;
      case ReviewKind.other:
        Haptics.light();
        await _move(-_width * 1.2);
        await item.onReject?.call();
      case ReviewKind.category:
        final tx = _tx(item)!;
        // The card settles back while the choice is made, so nothing is lost
        // if it is dismissed.
        await _move(0, duration: Motion.fast);
        final fixed = await _fix(tx);
        if (!mounted) return;
        if (!fixed) {
          _busy = false;
          return;
        }
        await repo.setReviewed([tx.id], true);
        Haptics.light();
        await _move(-_width * 1.2);
    }
    ref.read(analyticsProvider).track(AnalyticsEvent.reviewSwiped('left'));
    _finish(item, _Dir.left);
  }

  /// One tap on a category chip: set it, learn it, and move on.
  Future<void> _chip(ReviewItem item, String slug, String first) async {
    final stack = _stack;
    final tx = _tx(item);
    if (_busy || stack == null || stack.isEmpty || tx == null) return;
    if (stack.first.id != item.id) return;
    _busy = true;
    final cat = SpendCategory.defaults.firstWhere(
      (c) => c.id == slug,
      orElse: () => SpendCategory.other,
    );
    Haptics.light();
    final repo = ref.read(repositoryProvider);
    await repo.recategorise(tx.id, cat);
    await repo.setReviewed([tx.id], true);
    unawaited(
      ref
          .read(merchantMemoryProvider)
          .bump(chipTaps: 1, topChipTaps: first == slug ? 1 : 0),
    );
    unawaited(
      rememberCategoryChoice(ref.read(merchantMemoryProvider), tx, cat),
    );
    unawaited(
      recordConfirmedCategory(ref.read(learningControllerProvider), tx, cat),
    );
    await _move(_width * 1.2);
    ref.read(analyticsProvider).track(AnalyticsEvent.reviewSwiped('right'));
    _finish(item, _Dir.right);
  }

  /// The existing category picker, then the scope sheet. False when the
  /// choice was dismissed or nothing changed.
  Future<bool> _fix(Transaction tx) async {
    final picked = await pickCategory(
      context,
      selected: tx.category,
      title: 'Fix category',
    );
    if (picked == null || picked == tx.category || !mounted) return false;
    if (await recategoriseWithScope(context, ref, tx: tx, to: picked))
      return true;
    final analytics = ref.read(analyticsProvider);
    await ref.read(repositoryProvider).recategorise(tx.id, picked);
    unawaited(
      recordConfirmedCategory(ref.read(learningControllerProvider), tx, picked),
    );
    unawaited(
      rememberCategoryChoice(
        ref.read(merchantMemoryProvider),
        tx,
        picked,
        fix: true,
      ),
    );
    analytics.track(
      AnalyticsEvent.transactionRecategorized(
        from: tx.category.name,
        to: picked.name,
      ),
    );
    return true;
  }

  void _finish(ReviewItem item, _Dir dir, {String? fixed}) {
    if (!mounted) return;
    setState(() {
      _stack!.removeWhere((t) => t.id == item.id);
      _history.add(_Done(item, dir, fixed: fixed));
      _dx = 0;
      _busy = false;
      _crossed = false;
    });
    invalidateLedger(ref);
    if (_stack!.isEmpty) _zero();
  }

  Future<void> _zero({bool quiet = false}) async {
    if (!quiet) {
      ref.read(analyticsProvider).track(AnalyticsEvent.reviewInboxZero);
      Haptics.success();
    }
    await ref.read(reviewDaysProvider.notifier).markToday();
  }

  Future<void> undo() async {
    if (_busy || _history.isEmpty) return;
    _busy = true;
    final last = _history.removeLast();
    Haptics.tap();
    final repo = ref.read(repositoryProvider);
    final item = last.item;
    switch (item.kind) {
      case ReviewKind.duplicate:
        if (last.fixed != null) await repo.restoreTransaction(last.fixed!);
        await forgetDistinct(ref, item.txIds[0], item.txIds[1]);
        await repo.setReviewed(item.txIds, false);
      case ReviewKind.other:
        await item.onUndo?.call();
      case ReviewKind.category:
      case ReviewKind.transfer:
        await repo.setReviewed(item.txIds, false);
    }
    // Fresh copies: a fix changed a category, an undo brought a row back.
    final all = await repo.transactions();
    if (!mounted) return;
    setState(() {
      _txs = {for (final t in all) t.id: t};
      if (item.kind == ReviewKind.duplicate) {
        // The two singles that were queued after "keep both" go back to one.
        _stack!.removeWhere(
          (i) =>
              i.kind != ReviewKind.duplicate &&
              i.txIds.any(item.txIds.contains),
        );
      }
      _stack!.insert(0, item);
      _dx = 0;
      _busy = false;
    });
    invalidateLedger(ref);
  }

  Future<void> _details() async {
    final stack = _stack;
    if (_busy || stack == null || stack.isEmpty) return;
    final item = stack.first;
    final tx = _tx(item);
    if (tx == null) return;
    await showPulseSheet<void>(
      context,
      full: true,
      builder: (_) => TxDetailSheet(tx: tx),
    );
    if (!mounted) return;
    // The sheet may have changed it; show what is true now.
    final all = await ref.read(repositoryProvider).transactions();
    if (!mounted) return;
    setState(() {
      _txs = {for (final t in all) t.id: t};
      final fresh = _txs[tx.id];
      final i = _stack!.indexWhere((t) => t.id == item.id);
      if (i < 0) return;
      // Changing the category in the sheet counts as having looked at it, and
      // deleting the row there clears the item.
      if (fresh == null ||
          (item.kind != ReviewKind.duplicate && fresh.reviewed)) {
        _stack!.removeAt(i);
      }
    });
    invalidateLedger(ref);
    if (_stack!.isEmpty) _zero();
  }

  ({String reject, String accept}) _labels(ReviewItem i) => switch (i.kind) {
    ReviewKind.transfer => (
      reject: 'Not a transfer',
      accept: 'Yes, a transfer',
    ),
    ReviewKind.duplicate => (reject: 'Keep both', accept: 'Same payment'),
    ReviewKind.other => (
      reject: i.rejectLabel ?? 'Not now',
      accept: i.acceptLabel ?? 'Yes',
    ),
    ReviewKind.category => (reject: 'Fix it', accept: 'Looks right'),
  };

  double get _width => MediaQuery.sizeOf(context).width;

  // ---- build ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final stack = _stack;
    final streak = ref.watch(reviewStreakProvider);
    final cards = ref.watch(myCardsProvider).value ?? const <CreditCard>[];
    final empty = stack != null && stack.isEmpty;
    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        child: Column(
          children: [
            _Header(
              left: stack?.length,
              canUndo: _history.isNotEmpty && !_busy,
              onClose: () => Navigator.of(context).maybePop(),
              onUndo: undo,
            ),
            Expanded(
              child: stack == null
                  ? const SizedBox.shrink()
                  : empty
                  ? _InboxZero(
                      streak: streak,
                      onDone: () => Navigator.of(context).maybePop(),
                    )
                  : _Stack(
                      stack: stack,
                      txs: _txs,
                      onChip: _chip,
                      dx: _dx,
                      threshold: _threshold,
                      cards: cards,
                      onDrag: _onDrag,
                      onDragEnd: _onDragEnd,
                      onTap: _details,
                    ),
            ),
            if (!empty && stack != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.md,
                  Space.gutter,
                  Space.xl,
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: PrimaryButton(
                            label: _labels(stack.first).reject,
                            secondary: true,
                            icon: Icons.arrow_back_rounded,
                            onPressed: swipeLeft,
                          ),
                        ),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: PrimaryButton(
                            label: _labels(stack.first).accept,
                            icon: Icons.check_rounded,
                            onPressed: swipeRight,
                          ),
                        ),
                      ],
                    ),
                    if (streakLabel(streak) != null) ...[
                      const SizedBox(height: Space.md),
                      Text(streakLabel(streak)!, style: context.tt.bodySmall),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.left,
    required this.canUndo,
    required this.onClose,
    required this.onUndo,
  });
  final int? left;
  final bool canUndo;
  final VoidCallback onClose;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, Space.gutter, 0),
      child: Row(
        children: [
          RoundIconButton(
            icon: Icons.close_rounded,
            label: 'Close',
            onTap: onClose,
          ),
          Expanded(
            child: Column(
              children: [
                Text('Review', style: context.tt.titleMedium),
                if (left != null && left! > 0)
                  Text('$left left', style: context.tt.bodySmall),
              ],
            ),
          ),
          SizedBox(
            width: 56,
            child: AnimatedOpacity(
              duration: Motion.fast,
              opacity: canUndo ? 1 : 0,
              child: IgnorePointer(
                ignoring: !canUndo,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: TextAction('Undo', color: c.accent, onTap: onUndo),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The card on top, with the next two resting behind it.
class _Stack extends StatelessWidget {
  const _Stack({
    required this.stack,
    required this.txs,
    required this.onChip,
    required this.dx,
    required this.threshold,
    required this.cards,
    required this.onDrag,
    required this.onDragEnd,
    required this.onTap,
  });
  final List<ReviewItem> stack;
  final Map<String, Transaction> txs;
  final Future<void> Function(ReviewItem, String, String) onChip;
  final double dx;
  final double threshold;
  final List<CreditCard> cards;
  final GestureDragUpdateCallback onDrag;
  final GestureDragEndCallback onDragEnd;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final progress = (dx.abs() / threshold).clamp(0.0, 1.0);
    final right = dx > 0;
    final item = stack.first;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.gutter,
        vertical: Space.lg,
      ),
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          for (var i = (stack.length > 3 ? 2 : stack.length - 1); i >= 1; i--)
            Positioned.fill(
              top: 12.0 * i - (progress * 12 * (i == 1 ? 1 : 0)),
              left: 10.0 * i - (progress * 10 * (i == 1 ? 1 : 0)),
              right: 10.0 * i - (progress * 10 * (i == 1 ? 1 : 0)),
              bottom: 0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: c.isDark ? c.surfaceElevated : c.surface,
                  borderRadius: BorderRadius.circular(Radii.lg + 4),
                  border: Border.all(color: c.border),
                ),
              ),
            ),
          Positioned.fill(
            bottom: 12,
            child: GestureDetector(
              key: const ValueKey('review-card'),
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: onDrag,
              onHorizontalDragEnd: onDragEnd,
              onTap: onTap,
              child: Transform.translate(
                offset: Offset(dx, 0),
                child: Transform.rotate(
                  angle: reduced ? 0 : dx / 2400,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: _CardFace(
                          item: item,
                          txs: txs,
                          cards: cards,
                          onChip: onChip,
                        ),
                      ),
                      if (dx != 0)
                        Positioned(
                          top: Space.lg,
                          left: right ? Space.lg : null,
                          right: right ? null : Space.lg,
                          child: Opacity(
                            opacity: progress,
                            child: _Hint(right: right, item: item),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Looks right" or "Fix it", fading in as the card moves.
class _Hint extends StatelessWidget {
  const _Hint({required this.right, required this.item});
  final bool right;
  final ReviewItem item;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final color = right ? c.accent : c.textSecondary;
    final text = switch (item.kind) {
      ReviewKind.transfer => right ? 'Yes, a transfer' : 'Not a transfer',
      ReviewKind.duplicate => right ? 'Same payment' : 'Keep both',
      ReviewKind.other =>
        right ? (item.acceptLabel ?? 'Yes') : (item.rejectLabel ?? 'Not now'),
      ReviewKind.category => right ? 'Looks right' : 'Fix it',
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          right ? Icons.check_rounded : Icons.edit_outlined,
          size: 18,
          color: color,
        ),
        const SizedBox(width: Space.xs),
        Text(text, style: context.tt.labelMedium!.copyWith(color: color)),
      ],
    );
  }
}

/// Picks the face for the kind of item on top.
class _CardFace extends StatelessWidget {
  const _CardFace({
    required this.item,
    required this.txs,
    required this.cards,
    required this.onChip,
  });
  final ReviewItem item;
  final Map<String, Transaction> txs;
  final List<CreditCard> cards;
  final Future<void> Function(ReviewItem, String, String) onChip;

  @override
  Widget build(BuildContext context) {
    switch (item.kind) {
      case ReviewKind.duplicate:
        final a = txs[item.txIds[0]], b = txs[item.txIds[1]];
        if (a == null || b == null) return const SizedBox.shrink();
        return _DuplicateFace(a: a, b: b);
      case ReviewKind.other:
        return _OtherFace(item: item);
      case ReviewKind.category:
      case ReviewKind.transfer:
        final tx = txs[item.txIds.first];
        if (tx == null) return const SizedBox.shrink();
        return _TxFace(
          tx: tx,
          cards: cards,
          onChip: (slug, first) => onChip(item, slug, first),
        );
    }
  }
}

/// Two rows that may be one payment, side by side.
class _DuplicateFace extends ConsumerWidget {
  const _DuplicateFace({required this.a, required this.b});
  final Transaction a;
  final Transaction b;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    // Each row's own source, by the one resolver (#512): two rows on
    // different cards say so instead of borrowing the first one's.
    final sa = sourceOfTx(ref, a).label, sb = sourceOfTx(ref, b).label;
    Widget row(Transaction t) => Padding(
      padding: const EdgeInsets.only(top: Space.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(t.source.icon, size: 18, color: c.textTertiary),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.merchant,
                  style: context.tt.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '${DateFormat('d MMM, HH:mm').format(t.date)} · ${t.source.label}',
                  style: context.tt.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return Semantics(
      label:
          'Possible duplicate: ${a.merchant} and ${b.merchant}, same amount. Swipe right if it is one payment, left to keep both.',
      child: Container(
        padding: const EdgeInsets.all(Space.xl),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(Radii.lg + 4),
          border: Border.all(color: c.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: Space.xl),
            Icon(Icons.content_copy_rounded, size: 40, color: c.accent),
            const SizedBox(height: Space.xl),
            Text('Same payment twice?', style: context.tt.headlineMedium),
            const SizedBox(height: Space.lg),
            AmountText(
              // In the payment's own currency (#583).
              paymentAmount(a).$1,
              currency: paymentAmount(a).$2,
              size: 44,
              weight: FontWeight.w700,
              decimals: true,
              signed: a.isIncome,
              color: a.isIncome ? c.positive : null,
              animate: false,
            ),
            const SizedBox(height: Space.lg),
            row(a),
            row(b),
            const Spacer(),
            _Line(
              icon: Icons.credit_card_rounded,
              text: sa == sb ? sa : '$sa / $sb',
            ),
            const _Line(
              icon: Icons.info_outline_rounded,
              text: 'If it is one payment, the second row is removed.',
            ),
          ],
        ),
      ),
    );
  }
}

/// A generic item from another feature: its words, its two taps.
class _OtherFace extends StatelessWidget {
  const _OtherFace({required this.item});
  final ReviewItem item;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Container(
      padding: const EdgeInsets.all(Space.xl),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Radii.lg + 4),
        border: Border.all(color: c.border),
      ),
      // Long words at a large text size scroll inside the card.
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (item.merchant != null) ...[
              // The shop's mark, as on its payment's sheet (#338).
              MerchantMark(
                merchant: item.merchant!,
                category: SpendCategory.other,
                size: 48,
              ),
              const SizedBox(height: Space.md),
            ] else
              const SizedBox(height: Space.xl),
            Text(item.title ?? 'Check this', style: context.tt.headlineMedium),
            if (item.subtitle != null) ...[
              const SizedBox(height: Space.sm),
              Text(item.subtitle!, style: context.tt.bodyMedium),
            ],
            if (item.amount > 0) ...[
              const SizedBox(height: Space.lg),
              AmountText(
                -item.amount,
                currency: item.currency,
                size: 44,
                weight: FontWeight.w700,
                decimals: true,
                animate: false,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TxFace extends ConsumerWidget {
  const _TxFace({required this.tx, required this.cards, required this.onChip});
  final Transaction tx;
  final List<CreditCard> cards;
  final void Function(String slug, String first) onChip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final note = rewardsNote(tx, cards);
    final sa = superAppFor(tx.merchant);
    final chips = tx.guess && sa != null
        ? chipsFor(
            tx.merchant,
            ranked: [
              for (final g
                  in ref
                      .read(merchantMemoryProvider)
                      .habits
                      .rank(
                        sa.key,
                        (tx.amount * 100).round(),
                        dubaiHour(tx.date),
                      ))
                g.category,
            ],
          )
        : const <String>[];
    return Semantics(
      label: tx.isOwnTransfer
          ? '${tx.merchant}, a payment between your own accounts. Swipe right to confirm, left if it was spending.'
          : '${tx.merchant}, ${tx.category.label}. Swipe right if it looks right, left to fix it.',
      child: Container(
        padding: const EdgeInsets.all(Space.xl),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(Radii.lg + 4),
          border: Border.all(color: c.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: Space.xl),
            MerchantMark.forTx(tx, size: 48),
            const SizedBox(height: Space.xl),
            Text(
              tx.merchant,
              style: context.tt.headlineMedium,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: Space.xs),
            Text(
              DateFormat('EEEE d MMMM, HH:mm').format(tx.date),
              style: context.tt.bodyMedium,
            ),
            const SizedBox(height: Space.lg),
            AmountText(
              // In the payment's own currency (#583).
              paymentAmount(tx).$1,
              currency: paymentAmount(tx).$2,
              size: 44,
              weight: FontWeight.w700,
              decimals: true,
              signed: tx.isIncome,
              color: tx.isIncome ? c.positive : null,
              animate: false,
            ),
            const SizedBox(height: Space.lg),
            if (chips.isNotEmpty)
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.xs,
                children: [
                  for (final slug in chips)
                    ActionChip(
                      key: ValueKey('chip-$slug'),
                      label: Text(
                        SpendCategory.defaults
                            .firstWhere(
                              (x) => x.id == slug,
                              orElse: () => SpendCategory.other,
                            )
                            .label,
                      ),
                      onPressed: () => onChip(slug, chips.first),
                    ),
                ],
              )
            else if (!tx.isOwnTransfer)
              Pill(
                tx.category.label,
                leading: CategoryIcon(tx.category, size: 18),
              ),
            const Spacer(),
            _Line(
              icon: Icons.credit_card_rounded,
              text: sourceOfTx(ref, tx).label,
            ),
            if (note != null) _Line(icon: Icons.stars_rounded, text: note),
            _Line(
              icon: tx.source.icon,
              text: tx.source.automatic
                  ? 'Came from ${tx.source.label}'
                  : 'Added by you',
            ),
            if (tx.isOwnTransfer)
              _Line(
                icon: Icons.swap_horiz_rounded,
                text: tx.transferKind == 'card_bill'
                    ? 'Looks like a card bill payment. Not counted as spending.'
                    : 'Looks like money moving between your own accounts. Not counted as spending.',
              )
            else if (tx.confidence < 0.5)
              _Line(
                icon: Icons.help_outline_rounded,
                text: 'Pulse is not sure about this category',
              ),
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.sm),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: context.pc.textTertiary),
        const SizedBox(width: Space.sm),
        Expanded(child: Text(text, style: context.tt.bodyMedium)),
      ],
    ),
  );
}

/// Nothing left. Quiet on purpose: no confetti, no score.
class _InboxZero extends StatelessWidget {
  const _InboxZero({required this.streak, required this.onDone});
  final int streak;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final label = streakLabel(streak);
    return Center(
      child: SingleChildScrollView(
        child: EmptyState(
          icon: Icons.check_circle_outline_rounded,
          title: 'Inbox zero',
          message: label == null
              ? 'Everything has been looked at.'
              : 'Everything has been looked at.\n$label.',
          action: PrimaryButton(
            label: 'Done',
            secondary: true,
            expand: false,
            onPressed: onDone,
          ),
        ),
      ),
    );
  }
}
