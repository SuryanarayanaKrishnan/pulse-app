import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/engine/activity_kind.dart';
import '../../core/router/router.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/theme/tokens.dart';
import '../../core/engine/dates.dart' show toDubaiDate;
import '../../core/utils/app_clock.dart';
import '../../core/utils/text_scale.dart' show kToolbarMaxTextScale;
import '../../data/daily_recap.dart' show spendByDay;
import '../../core/widgets/widgets.dart';
import '../../data/home_currency_providers.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../categories/category_picker.dart';
import '../home/dashboard/top_merchants.dart';
import 'spending_calendar.dart';
import 'paid_with.dart';
import 'tx_detail_sheet.dart';
import 'tx_tile.dart';

/// Drill-down list of all transactions (reached from Home and Budget).
class ActivityScreen extends ConsumerStatefulWidget {
  const ActivityScreen({
    super.key,
    this.initialCategory,
    this.initialKind,
    this.initialQuery,
    this.calendar = false,
  });
  final String? initialCategory;

  /// Opens filtered to one kind of money movement ([ActivityKind.name]).
  final String? initialKind;

  /// Opens with the search filled in, e.g. one merchant's payments.
  final String? initialQuery;

  /// Open on the month calendar instead of the list.
  final bool calendar;
  @override
  ConsumerState<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends ConsumerState<ActivityScreen> {
  late final _search = TextEditingController(text: widget.initialQuery);
  late String? _catId = widget.initialCategory;
  bool _manualOnly = false;
  late ActivityKind? _kind = ActivityKind.byName(widget.initialKind);
  late bool _calendar = widget.calendar;

  /// Picking several payments to set their card, change their category or
  /// delete them at once. Null when not picking.
  Set<String>? _picked;

  void _togglePick(String id) => setState(() {
    final p = _picked ??= <String>{};
    if (!p.remove(id)) p.add(id);
  });

  Future<void> _setCardForPicked(List<Transaction> all) async {
    final ids = _picked?.toList() ?? const <String>[];
    if (ids.isEmpty) return;
    final id = await pickPaidWith(context, count: ids.length);
    if (id == null || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final n = await ref.read(repositoryProvider).setPaymentsCard(ids, id);
      invalidateLedger(ref);
      ref.invalidate(myCardsProvider);
      Haptics.success();
      if (mounted) setState(() => _picked = null);
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            '${n == 1 ? '1 payment' : '$n payments'} now on '
            '${paidWithLabel(ref, id)}',
          ),
        ),
      );
    } on Object {
      messenger?.showSnackBar(
        const SnackBar(content: Text('Could not change the card. Try again.')),
      );
    }
  }

  String _count(int n) => n == 1 ? '1 payment' : '$n payments';

  /// Deletes every picked payment, with Undo.
  Future<void> _deletePicked(List<Transaction> all) async {
    final ids = _picked?.toList() ?? const <String>[];
    if (ids.isEmpty) return;
    final ok = await confirmAction(
      context,
      title: 'Delete ${_count(ids.length)}?',
      message: 'They are removed from your totals and budgets.',
      cancel: 'Keep',
      confirm: 'Delete',
      confirmKey: const Key('activity_bulk_delete_confirm'),
    );
    if (ok != true || !mounted) return;
    final repo = ref.read(repositoryProvider);
    final container = ProviderScope.containerOf(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final done = <String>[];
    try {
      for (final id in ids) {
        await repo.deleteTransaction(id);
        done.add(id);
      }
    } on Object {
      messenger?.showSnackBar(
        const SnackBar(content: Text('Could not delete those payments.')),
      );
    }
    invalidateLedger(ref);
    if (done.isEmpty) return;
    Haptics.success();
    if (mounted) setState(() => _picked = null);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          persist: false,
          content: Text('${_count(done.length)} deleted'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              for (final id in done) {
                await repo.restoreTransaction(id);
              }
              invalidateLedgerIn(container);
            },
          ),
        ),
      );
  }

  /// Puts every picked payment in one category, with Undo.
  Future<void> _recategorisePicked(List<Transaction> all) async {
    final ids = _picked?.toSet() ?? const <String>{};
    if (ids.isEmpty) return;
    final picked = [
      for (final t in all)
        if (ids.contains(t.id)) t,
    ];
    final to = await pickCategory(
      context,
      title: 'Category for ${_count(picked.length)}',
    );
    if (to == null || !mounted) return;
    final repo = ref.read(repositoryProvider);
    final container = ProviderScope.containerOf(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final changed = <Transaction>[];
    try {
      for (final t in picked) {
        if (t.category.id == to.id) continue;
        await repo.recategorise(t.id, to);
        changed.add(t);
      }
    } on Object {
      messenger?.showSnackBar(
        const SnackBar(content: Text('Could not change the category.')),
      );
    }
    invalidateLedger(ref);
    Haptics.success();
    if (mounted) setState(() => _picked = null);
    if (changed.isEmpty) return;
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          persist: false,
          content: Text('${_count(changed.length)} now in ${to.label}'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              for (final t in changed) {
                await repo.recategorise(
                  t.id,
                  t.category,
                  byYou: t.categoryByYou,
                );
              }
              await repo.setReviewed([
                for (final t in changed)
                  if (!t.reviewed) t.id,
              ], false);
              invalidateLedgerIn(container);
            },
          ),
        ),
      );
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _dayLabel(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return DateFormat('EEEE d MMMM').format(d);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final txs = ref.watch(transactionsProvider);
    final all = txs.value ?? const <Transaction>[];
    // Only categories that actually occur, in the default order.
    final cats = ref.watch(categoriesProvider).value ?? SpendCategory.defaults;
    final used = {for (final t in all) t.category};
    final chips = [
      for (final x in cats)
        if (used.contains(x)) x,
    ];
    // Spent, Bills, Moved, Money in: only the kinds this ledger has.
    final usedKinds = {for (final t in all) activityKindOf(t)};
    // Known-empty only once loaded, so the chrome does not flash away
    // while the first read is in flight.
    final knownEmpty = txs.value != null && all.isEmpty;
    final kinds = [
      for (final k in ActivityKind.values)
        if (usedKinds.contains(k)) k,
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _picked == null
              ? 'Activity'
              : (_picked!.isEmpty
                    ? 'Pick payments'
                    : '${_picked!.length} picked'),
        ),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => _picked != null
              ? setState(() => _picked = null)
              : context.popOrHome(),
        ),
        actions: [
          if (!_calendar && !knownEmpty)
            // In step with the title and List/Calendar at large text, not
            // twice their size against the edge (#695): the label and the
            // button's padding both follow the toolbar's cap.
            MediaQuery.withClampedTextScaling(
              maxScaleFactor: kToolbarMaxTextScale,
              child: TextButton(
                key: const Key('activity_pick_toggle'),
                onPressed: () => setState(
                  () => _picked = _picked == null ? <String>{} : null,
                ),
                child: Text(_picked == null ? 'Select' : 'Cancel'),
              ),
            ),
        ],
      ),
      bottomNavigationBar: _picked == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.sm,
                  Space.gutter,
                  Space.sm,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: PrimaryButton(
                            key: const Key('activity_bulk_category'),
                            label: 'Category',
                            secondary: true,
                            onPressed: _picked!.isEmpty
                                ? null
                                : () => _recategorisePicked(all),
                          ),
                        ),
                        const SizedBox(width: Space.sm),
                        Expanded(
                          child: PrimaryButton(
                            key: const Key('activity_bulk_delete'),
                            label: 'Delete',
                            secondary: true,
                            destructive: true,
                            onPressed: _picked!.isEmpty
                                ? null
                                : () => _deletePicked(all),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: Space.sm),
                    PrimaryButton(
                      key: const Key('activity_set_card'),
                      label: _picked!.isEmpty
                          ? 'Pick payments to set their card'
                          : 'Set card for ${_picked!.length}',
                      onPressed: _picked!.isEmpty
                          ? null
                          : () => _setCardForPicked(all),
                    ),
                  ],
                ),
              ),
            ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              0,
              Space.gutter,
              Space.sm,
            ),
            child: Segmented<bool>(
              key: const Key('activity_view_toggle'),
              segments: const {false: 'List', true: 'Calendar'},
              value: _calendar,
              onChanged: (v) => setState(() => _calendar = v),
            ),
          ),
          if (!knownEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
              child: TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Search',
                  prefixIcon: Icon(Icons.search_rounded, color: c.textTertiary),
                ),
              ),
            ),
            SizedBox(
              height: 60,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.gutter,
                  // 60 - 2 x 8 leaves the pills their full 44pt height.
                  vertical: Space.sm,
                ),
                children: [
                  Pill(
                    'All',
                    selected: _catId == null && !_manualOnly && _kind == null,
                    onTap: () => setState(() {
                      _catId = null;
                      _manualOnly = false;
                      _kind = null;
                    }),
                  ),
                  for (final k in kinds) ...[
                    const SizedBox(width: Space.sm),
                    Pill(
                      k.label,
                      key: Key('activity_kind_${k.name}'),
                      selected: _kind == k,
                      onTap: () =>
                          setState(() => _kind = _kind == k ? null : k),
                    ),
                  ],
                  const SizedBox(width: Space.sm),
                  Pill(
                    'Manual',
                    selected: _manualOnly,
                    onTap: () => setState(() => _manualOnly = !_manualOnly),
                  ),
                  for (final cat in chips) ...[
                    const SizedBox(width: Space.sm),
                    Pill(
                      cat.label,
                      selected: _catId == cat.id,
                      onTap: () => setState(
                        () => _catId = _catId == cat.id ? null : cat.id,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          Expanded(
            child: AsyncView<List<Transaction>>(
              value: txs,
              onRetry: () => ref.invalidate(transactionsProvider),
              builder: (list) {
                final q = _search.text.trim().toLowerCase();
                final f = list.where((t) {
                  if (_catId != null && t.category.id != _catId) return false;
                  if (_manualOnly && t.source.automatic) return false;
                  if (_kind != null && activityKindOf(t) != _kind) {
                    return false;
                  }
                  return q.isEmpty || t.merchant.toLowerCase().contains(q);
                }).toList();
                if (list.isEmpty) {
                  // A brand-new ledger: welcome the user rather than blame a filter.
                  return const EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: 'Your spending will show up here',
                    message:
                        'Card alerts, bank texts and statements land here on their own. '
                        'Spent cash? Add it with the Add button on Home or Budget.',
                  );
                }
                if (f.isEmpty) {
                  return const EmptyState(
                    icon: Icons.search_rounded,
                    title: 'No transactions',
                    message: 'Try a different search or filter.',
                  );
                }
                if (_calendar) return SpendingCalendar(transactions: f);
                final groups = <String, List<Transaction>>{};
                for (final t in f) {
                  groups.putIfAbsent(_dayLabel(t.date), () => []).add(t);
                }
                return ListView(
                  padding: const EdgeInsets.only(bottom: Space.xxxl),
                  children: [
                    // The month so far and the last two weeks, in the same
                    // forest card as Home's number. It scrolls away with the
                    // list.
                    _ActivityHero(list),
                    // "Where you spent most" (#338): this month's biggest
                    // merchants; a tap filters the list to one, a second
                    // tap clears it. Only while no other filter is on, so
                    // it never fights a category or kind.
                    if (_picked == null &&
                        _catId == null &&
                        !_manualOnly &&
                        _kind == null)
                      _ActivityTopMerchants(
                        query: _search.text.trim(),
                        onTap: (m) => setState(() {
                          final same =
                              _search.text.trim().toLowerCase() ==
                              m.merchant.toLowerCase();
                          _search.text = same ? '' : m.merchant;
                        }),
                      ),
                    for (final e in groups.entries) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          Space.gutter,
                          Space.lg,
                          Space.gutter,
                          0,
                        ),
                        child: _DayHeader(e.key, e.value),
                      ),
                      RowGroup(
                        indent: ListRow.leadingInset,
                        children: [
                          for (final t in e.value)
                            TxTile(
                              t,
                              selected: _picked?.contains(t.id),
                              onLongPress: () => _togglePick(t.id),
                              onTap: _picked != null
                                  ? () => _togglePick(t.id)
                                  : () => showPulseSheet<void>(
                                      context,
                                      builder: (_) => TxDetailSheet(tx: t),
                                    ),
                            ),
                        ],
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// How wide [text] is drawn on one line in [style] at the person's text
/// size.
double _width(BuildContext context, String text, TextStyle style) {
  final tp = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final w = tp.width;
  tp.dispose();
  return w;
}

/// One Activity day: the date on the left, the day's net on the right,
/// the way Monzo/Revolut/Copilot head each day. The total follows the
/// active search/filter, so filtering to Groceries answers "what did
/// groceries cost that day" without mental arithmetic. A day whose
/// lines are all excluded/moved/held shows no total rather than a
/// misleading AED 0. At large text the date wraps and the total moves
/// under it rather than cutting the date short (#695).
class _DayHeader extends ConsumerWidget {
  const _DayHeader(this.label, this.txs);
  final String label;
  final List<Transaction> txs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hm = ref.watch(homeMoneyProvider);
    final c = context.pc;
    final net = activityNet(txs);
    final show = net.abs() >= 0.005;
    return Semantics(
      header: true,
      label: show
          ? '$label, ${hm.fmt(net.abs())} ${net > 0 ? 'in' : 'out'}'
          : label,
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, box) {
            final labelStyle = context.tt.bodySmall!;
            final totalText = hm.fmt(net, sign: true);
            final totalStyle = labelStyle.copyWith(
              color: net > 0 ? c.positive : c.textSecondary,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            );
            final maxTotal = MediaQuery.sizeOf(context).width * 0.62;
            // An extreme day net scales down to its share of the row
            // instead of overflowing it; ordinary totals are untouched.
            final total = ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxTotal),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  totalText,
                  maxLines: 1,
                  key: Key('activity_day_total_$label'),
                  style: totalStyle,
                ),
              ),
            );
            // The date is what the header says, so it is never cut to
            // "Monday 21 D..." (#695). It sits beside the money when it fits
            // there on one line; otherwise the money goes on the line under
            // it, so the date reads in full and no word is split.
            final beside =
                !show ||
                _width(context, label, labelStyle) +
                        12 +
                        math.min(
                          _width(context, totalText, totalStyle),
                          maxTotal,
                        ) <=
                    box.maxWidth;
            final date = Text(label, style: labelStyle);
            if (!beside) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  date,
                  Align(alignment: Alignment.centerRight, child: total),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: date),
                if (show) ...[const SizedBox(width: 12), total],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Activity's "Where you spent most": up to six of this month's biggest
/// merchants in a sideways row. Hidden while a search that is not one of
/// them is typed, so it never sits over an unrelated result.
class _ActivityTopMerchants extends ConsumerWidget {
  const _ActivityTopMerchants({required this.query, required this.onTap});
  final String query;
  final void Function(MerchantTotal m) onTap;

  static const _count = 6;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final merchants = ref.watch(budgetProvider).value?.topMerchants;
    if (merchants == null || !TopMerchantTiles.hasEnough(merchants)) {
      return const SizedBox.shrink();
    }
    final q = query.toLowerCase();
    final top = TopMerchantTiles.topOf(merchants, _count);
    if (q.isNotEmpty && !top.any((m) => m.merchant.toLowerCase() == q)) {
      return const SizedBox.shrink();
    }
    return TopMerchantTiles(
      merchants,
      count: _count,
      selected: q.isEmpty ? null : query,
      onTap: onTap,
      keyPrefix: 'activity_top_merchant_',
      sectionKey: const Key('activity_top_merchants'),
      currency: ref.watch(homeCurrencyProvider).code,
    );
  }
}

/// Activity's summary: spent this month, and the last 14 days as bars with
/// today's in white. Same spend rule as the Budget.
class _ActivityHero extends ConsumerWidget {
  const _ActivityHero(this.all);
  final List<Transaction> all;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spent = ref.watch(budgetProvider).value?.spent;
    final today = toDubaiDate(AppClock.now());
    final days = spendByDay(all, today: today);
    return Padding(
      padding: const EdgeInsets.only(top: Space.sm),
      child: ForestCard(
        key: const Key('activity_hero'),
        padding: const EdgeInsets.fromLTRB(
          Space.gutter,
          Space.lg,
          Space.gutter,
          Space.md,
        ),
        child: Builder(
          builder: (context) {
            final c = context.pc;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (spent != null) ...[
                  Text(
                    'Spent this month',
                    style: context.tt.bodyMedium?.copyWith(
                      color: c.accent,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: SplitAmount(
                      spent,
                      size: 34,
                      color: c.textPrimary,
                      currencyColor: c.accent,
                      // The budget's total, in the home currency (#583).
                      currencyCode: ref.watch(homeCurrencyProvider).code,
                    ),
                  ),
                  const SizedBox(height: Space.md),
                ],
                SpendBars(
                  days: days,
                  today: today,
                  pace: 0,
                  currency: ref.watch(homeCurrencyProvider).code,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
