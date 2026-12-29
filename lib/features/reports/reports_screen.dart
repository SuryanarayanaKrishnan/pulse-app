import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/analytics/analytics.dart';
import '../../core/engine/dates.dart';
import '../../core/engine/month_review.dart';
import '../../core/engine/nw_history.dart';
import '../../core/engine/pay_cycle.dart';
import '../../core/engine/spend_report.dart';
import '../../core/household/household_engine.dart' as hh;
import '../../core/icons/category_tint.dart';
import '../../core/router/router.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/budget_plan_service.dart';
import '../../data/home_currency_providers.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/recurring_providers.dart';
import '../../household/household_providers.dart';
import '../household/joint_views.dart' show JointMoney;
import 'treemap_view.dart';

enum ReportView { category, member }

final _reviewBudgetProvider = FutureProvider.family<BudgetPlanView, CalDate>(
  (ref, m) =>
      ref.watch(budgetPlanServiceProvider).view(DateTime(m.year, m.month)),
);

class _ViewNotifier extends Notifier<ReportView> {
  @override
  ReportView build() => ReportView.category;
  void set(ReportView v) => state = v;
}

final reportViewProvider = NotifierProvider<_ViewNotifier, ReportView>(
  _ViewNotifier.new,
);

/// Reports: where the money went, as a treemap you can tap into. By category
/// always; by member when you are in a household. Month or a longer range.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  String? _selected;
  String? _reported;

  void _report(ReportView v) {
    if (_reported == v.name) return;
    _reported = v.name;
    // After the frame: the screen is built, then this is noted once a view.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted)
        ref.read(analyticsProvider).track(AnalyticsEvent.reportViewed(v.name));
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final joint = ref.watch(jointDataProvider).value;
    final requested = ref.watch(reportViewProvider);
    final view = joint == null ? ReportView.category : requested;
    _report(view);
    final span = ref.watch(reportSpanProvider);
    final end = ref.watch(reportEndProvider);
    final today = ref.watch(recurringTodayProvider);
    final payday = ref.watch(payCycleProvider).value?.payday ?? 1;
    final range = span == ReportSpan.month
        ? ReportRange.month(end, payday: payday)
        : ReportRange.lastMonths(end, span.months, payday: payday);
    final rows = ref.watch(spendRowsProvider);
    final cats = ref.watch(categoriesProvider).value ?? SpendCategory.defaults;
    String catLabel(String id) =>
        cats.where((x) => x.id == id).firstOrNull?.label ??
        SpendCategory.byId(id)?.label ??
        'Other';

    List<SpendSlice> slices = const [];
    List<SpendSlice> before = const [];
    String Function(String) labelOf = catLabel;
    if (view == ReportView.category) {
      final all = rows.value ?? const <SpendRow>[];
      slices = spendByCategory(all, range);
      before = spendByCategory(all, range.previous);
    } else if (joint != null) {
      DateTime utc(CalDate d) => DateTime.utc(d.year, d.month, d.day);
      // Shared payments are kept in AED; shown in the home currency (#639).
      final jm = JointMoney(ref.watch(homeMoneyProvider));
      List<SpendSlice> memberSlices(ReportRange r) => [
        for (final m in hh.spendByMember(
          joint.txs,
          from: utc(r.start),
          to: utc(r.end).add(const Duration(days: 1)),
          me: joint.me,
          shareMine: joint.shareMine,
        ))
          SpendSlice(m.owner, jm.minor(m.spentMinor), m.count),
      ];
      slices = memberSlices(range);
      before = memberSlices(range.previous);
      labelOf = joint.nameOf;
    }
    final shown = view == ReportView.category ? foldSmall(slices) : slices;
    // Spending by category is in the home currency (#583), and so is the
    // member view: the household's shared payments, kept in AED, are
    // converted (#639; AED when there is no rate).
    final ccy = view == ReportView.member
        ? JointMoney(ref.watch(homeMoneyProvider)).currency
        : ref.watch(homeCurrencyProvider).code;
    final total = slices.fold(0, (a, s) => a + s.totalMinor);
    final prevTotal = before.fold(0, (a, s) => a + s.totalMinor);
    final sel = shown.where((s) => s.id == _selected).firstOrNull;
    final label = switch (span) {
      ReportSpan.month when payday > 1 =>
        '${DateFormat('d MMM').format(DateTime(range.start.year, range.start.month, range.start.day))} – ${DateFormat('d MMM').format(DateTime(range.end.year, range.end.month, range.end.day))}',
      ReportSpan.month => DateFormat(
        'MMMM y',
      ).format(DateTime(end.year, end.month)),
      _ =>
        '${DateFormat('MMM y').format(DateTime(range.start.year, range.start.month))} to ${DateFormat('MMM y').format(DateTime(end.year, end.month))}',
    };
    final cur = payCycleOn(today, payday).start;
    final base = cur.year * 12 + cur.month - 1;
    final idx = end.year * 12 + end.month - 1;
    CalDate at(int i) => CalDate(i ~/ 12, i % 12 + 1, 1);

    // Categories wear their own colour (the same as on Budget); members
    // take the palette in order. The treemap and its rows share them.
    final tints = view == ReportView.category
        ? distinctCategoryColors([for (final s in shown) s.id], dark: c.isDark)
        : distinctColors([
            for (final (i, s) in shown.indexed) (s.id, i),
          ], dark: c.isDark);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => context.popOrHome(Routes.budget),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 80),
        children: [
          ScreenHeader(
            span == ReportSpan.month ? 'Monthly review' : 'Reports',
            subtitle: span == ReportSpan.month
                ? 'Your month in one screen'
                : 'Where the money went',
          ),
          if (joint != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.gutter,
                0,
                Space.gutter,
                Space.md,
              ),
              child: Segmented<ReportView>(
                segments: const {
                  ReportView.category: 'By category',
                  ReportView.member: 'By member',
                },
                value: view,
                onChanged: (v) {
                  setState(() => _selected = null);
                  ref.read(reportViewProvider.notifier).set(v);
                },
              ),
            ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Row(
              key: const Key('report_spans'),
              children: [
                for (final s in ReportSpan.values) ...[
                  Pill(
                    s.label,
                    selected: s == span,
                    onTap: () {
                      setState(() => _selected = null);
                      ref.read(reportSpanProvider.notifier).set(s);
                    },
                  ),
                  const SizedBox(width: Space.sm),
                ],
              ],
            ),
          ),
          _ReportMonthBar(
            label: label,
            canBack: idx > base - 24,
            canFwd: idx < base,
            onBack: () => ref.read(reportEndProvider.notifier).set(at(idx - 1)),
            onFwd: () => ref.read(reportEndProvider.notifier).set(at(idx + 1)),
          ),
          const SizedBox(height: Space.sm),
          HeroNumber(
            label: view == ReportView.member ? 'Household spent' : 'Spent',
            value: total / 100,
            currency: ccy,
            caption: prevTotal == 0
                ? null
                : '${total >= prevTotal ? '+' : '-'}${((total - prevTotal).abs() / prevTotal * 100).round()}% vs the period before',
            captionColor: total > prevTotal ? c.warning : c.positive,
          ),
          if (span == ReportSpan.month && view == ReportView.category)
            _MonthReviewCard(
              month: CalDate(end.year, end.month, 1),
              payday: payday,
            ),
          if (rows.isLoading && view == ReportView.category)
            const SkeletonList(rows: 3)
          else if (shown.isEmpty)
            EmptyState(
              icon: Icons.grid_view_rounded,
              title: 'Nothing spent in this period',
              message: view == ReportView.member
                  ? 'Members appear here once they share payments with the household.'
                  : 'Pick another month, or a longer range.',
              action: view == ReportView.category && span == ReportSpan.month
                  ? PrimaryButton(
                      label: 'See last 3 months',
                      key: const Key('reports_empty_3m'),
                      expand: false,
                      onPressed: () {
                        setState(() => _selected = null);
                        ref
                            .read(reportSpanProvider.notifier)
                            .set(ReportSpan.m3);
                      },
                    )
                  : null,
            )
          else ...[
            const SectionHeader('Where it went'),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.gutter,
                Space.sm,
                Space.gutter,
                0,
              ),
              child: TreemapView(
                entries: [
                  for (final s in shown)
                    TreemapEntry(
                      s.id,
                      labelOf(s.id),
                      s.totalMinor.toDouble(),
                      Money.fmt(s.totalMinor / 100, ccy, decimals: false),
                    ),
                ],
                colors: tints,
                selectedId: _selected,
                onSelect: (id) => setState(() => _selected = id),
              ),
            ),
            if (sel != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.md,
                  Space.gutter,
                  0,
                ),
                child: SurfaceCard(
                  key: const Key('report_selected'),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(labelOf(sel.id), style: context.tt.titleSmall),
                            Text(
                              '${Money.fmt(sel.totalMinor / 100, ccy, decimals: false)} · '
                              '${(sel.totalMinor / total * 100).round()}% · ${sel.count} ${sel.count == 1 ? 'payment' : 'payments'}',
                              style: context.tt.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      if (view == ReportView.category &&
                          !(sel.id == 'other' && shown.length < slices.length))
                        TextAction(
                          'See payments',
                          onTap: () => context.push(
                            '${Routes.activity}?category=${sel.id}',
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: Space.lg),
            RowGroup(
              key: const Key('report_rows'),
              children: [
                for (final s in shown)
                  ListRow(
                    key: Key('report_row_${s.id}'),
                    dense: true,
                    title: labelOf(s.id),
                    // The tile's colour, so each row reads as its key.
                    leading: Dot(tints[s.id] ?? c.seriesOther, size: 10),
                    subtitle:
                        '${(s.totalMinor / total * 100).round()}% of spend',
                    onTap: () => setState(() => _selected = s.id),
                    trailing: Text(
                      Money.fmt(s.totalMinor / 100, ccy, decimals: false),
                      style: PulseTheme.amount(c.textPrimary, size: 15),
                    ),
                  ),
              ],
            ),
            if (view == ReportView.member)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.md,
                  Space.gutter,
                  0,
                ),
                child: Text(
                  'Only what each member shares with the household. Private payments are never counted.',
                  style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _ReportMonthBar extends StatelessWidget {
  const _ReportMonthBar({
    required this.label,
    required this.canBack,
    required this.canFwd,
    required this.onBack,
    required this.onFwd,
  });
  final String label;
  final bool canBack, canFwd;
  final VoidCallback onBack, onFwd;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    Widget arrow(IconData icon, String l, bool on, VoidCallback f) => Semantics(
      button: true,
      enabled: on,
      label: l,
      child: Pressable(
        onTap: on ? f : null,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(
            icon,
            size: 22,
            color: on ? c.textPrimary : c.textTertiary.withValues(alpha: 0.4),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.gutter - 8,
        vertical: Space.xs,
      ),
      child: Row(
        key: const Key('report_month_bar'),
        children: [
          arrow(Icons.chevron_left_rounded, 'Earlier', canBack, onBack),
          Expanded(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: context.tt.titleSmall,
            ),
          ),
          arrow(Icons.chevron_right_rounded, 'Later', canFwd, onFwd),
        ],
      ),
    );
  }
}

String _signed(int minor, String currency) =>
    '${minor < 0 ? '-' : '+'}${Money.fmt(minor.abs() / 100, currency, decimals: false)}';

/// The review rows under the month's total: cashback earned, cashback missed
/// by using another card, spend against plan, and net worth change. A row
/// appears only when there is data behind it.
class _MonthReviewCard extends ConsumerStatefulWidget {
  const _MonthReviewCard({required this.month, this.payday = 1});
  final CalDate month;
  final int payday;

  @override
  ConsumerState<_MonthReviewCard> createState() => _MonthReviewCardState();
}

class _MonthReviewCardState extends ConsumerState<_MonthReviewCard> {
  bool _showMissed = false;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final month = widget.month;
    final review =
        ref.watch(monthReviewProvider(month)).value ?? MonthReview.empty;
    final plan = ref.watch(_reviewBudgetProvider(month)).value;
    final history = ref.watch(netWorthHistoryProvider).value;
    final today = ref.watch(recurringTodayProvider);

    NwChange? nw;
    if (history != null && history.length >= 2) {
      final cycle = payCycleStartingIn(month.year, month.month, widget.payday);
      final endDay = cycle.end;
      final upTo = endDay < today ? endDay : today;
      final sorted = [...history]..sort((a, b) => a.date.compareTo(b.date));
      final start = sorted.where((p) => p.date < cycle.start).lastOrNull;
      final from =
          start ?? sorted.where((p) => p.date >= cycle.start).firstOrNull;
      final to = sorted.where((p) => p.date <= upTo).lastOrNull;
      if (from != null && to != null && to.date > from.date) {
        nw = changeOver([from, to]);
      }
    }

    // The biggest misses, and the rest as "Other", so the lines add up to the
    // total above them (#733).
    final missedShown = review.missed.take(5).toList();
    final missedRest =
        review.missedMinor -
        missedShown.fold<int>(0, (a, m) => a + m.missedMinor);
    final missedLines = Money.wholeLines([
      for (final m in missedShown) m.missedMinor / 100,
      if (missedRest > 0) missedRest / 100,
    ]);

    final planned = plan?.plannedMinor ?? 0;
    // Card lines are in the cards' billing currency (#581); the budget and
    // total worth lines in the home currency (#583).
    final cardCcy = review.currency;
    final ccy = ref.watch(homeCurrencyProvider).code;
    final rows = <Widget>[
      if (review.hasCards)
        ListRow(
          key: const Key('review_earned'),
          dense: true,
          title: 'Cashback earned',
          subtitle: review.estimated
              ? 'Per statement cycle. Estimate, from unverified card terms'
              : 'Per card statement cycle',
          trailing: Text(
            Money.fmt(review.earnedMinor / 100, cardCcy, decimals: false),
            style: PulseTheme.amount(c.positive, size: 15),
          ),
        ),
      if (review.checked > 0)
        ListRow(
          key: const Key('review_missed'),
          dense: true,
          title: 'Lost by using the wrong card',
          subtitle: review.missedMinor == 0
              ? 'Right card every time'
              : '${review.missed.length} payment${review.missed.length == 1 ? '' : 's'} had a better card',
          onTap: review.missed.isEmpty
              ? null
              : () => setState(() => _showMissed = !_showMissed),
          trailing: Text(
            review.missedMinor == 0
                ? 'None'
                : Money.fmt(review.missedMinor / 100, cardCcy, decimals: false),
            style: PulseTheme.amount(
              review.missedMinor == 0 ? c.positive : c.warning,
              size: 15,
            ),
          ),
        ),
      if (_showMissed)
        for (final (i, m) in missedShown.indexed)
          ListRow(
            key: Key('review_missed_${m.date.toIso()}_${m.spendMinor}'),
            dense: true,
            leading: MerchantMark(
              merchant: m.merchant,
              category: SpendCategory.other,
            ),
            title: m.merchant.isEmpty ? 'Payment' : m.merchant,
            subtitle: 'Use ${m.bestTitle} instead of ${m.paidTitle}',
            trailing: Text(
              Money.fmt(missedLines[i], cardCcy, decimals: false),
              style: PulseTheme.amount(c.textSecondary, size: 14),
            ),
          ),
      if (_showMissed && missedRest > 0)
        ListRow(
          key: const Key('review_missed_rest'),
          dense: true,
          title: 'Other',
          subtitle:
              '${review.missed.length - missedShown.length} more payment'
              '${review.missed.length - missedShown.length == 1 ? '' : 's'}',
          trailing: Text(
            Money.fmt(missedLines.last, cardCcy, decimals: false),
            style: PulseTheme.amount(c.textSecondary, size: 14),
          ),
        ),
      if (plan != null && planned > 0)
        ListRow(
          key: const Key('review_budget'),
          dense: true,
          title: 'Spent against your budget',
          subtitle:
              '${(plan.spentMinor / planned * 100).round()}% of ${Money.fmt(planned / 100, ccy, decimals: false)} planned',
          trailing: Text(
            Money.fmt(plan.spentMinor / 100, ccy, decimals: false),
            style: PulseTheme.amount(
              plan.spentMinor > planned ? c.warning : c.textPrimary,
              size: 15,
            ),
          ),
        ),
      if (nw != null)
        ListRow(
          key: const Key('review_networth'),
          dense: true,
          title: 'Total worth',
          subtitle: nw.pct == 0
              ? null
              : '${nw.deltaMinor >= 0 ? '+' : '-'}${nw.pct.abs().toStringAsFixed(1)}% this month',
          trailing: Text(
            _signed(nw.deltaMinor, ccy),
            style: PulseTheme.amount(
              nw.deltaMinor >= 0 ? c.positive : c.warning,
              size: 15,
            ),
          ),
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Space.md),
      child: RowGroup(key: const Key('month_review'), children: rows),
    );
  }
}
