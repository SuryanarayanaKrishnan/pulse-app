import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/flex_budget.dart';
import '../../core/engine/spend_pace.dart';
import '../../core/router/router.dart';
import '../../core/utils/app_clock.dart';
import '../../core/icons/category_tint.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/home_currency_providers.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/why_number.dart' show countsAsSpend;
import 'budget_charts.dart';
import 'cashflow_sankey.dart';
import '../tour/tour_progress.dart';

/// The Budget charts: spend by category on the tab, the rest on Charts.
enum BudgetChart {
  category('category', 'Spend by category', 'By category'),
  trend('trend', 'Month trend', 'Over time'),
  pace('pace', 'Pace through the month', 'Pace'),
  flow('flow', 'Where the money flows', 'Money flow'),
  forecast('forecast', 'Cash-flow forecast', 'Forecast');

  const BudgetChart(this.key, this.title, this.short);
  final String key;
  final String title;
  final String short;

  /// Natural height of the page body at normal text size.
  double get height => switch (this) {
    category => 290,
    trend => 330,
    flow => 400,
    forecast => 350,
    pace => 330,
  };
}

const budgetChartPageKey = 'budget.chart_page';

/// Which chart was picked last, remembered on this device. Falls back to
/// spend by category.
class BudgetChartPageController extends Notifier<({bool loaded, String key})> {
  @override
  ({bool loaded, String key}) build() {
    _load();
    return (loaded: false, key: BudgetChart.category.key);
  }

  Future<void> _load() async {
    var key = BudgetChart.category.key;
    try {
      final v = await ref.read(tourKvProvider).read(budgetChartPageKey);
      if (v != null && BudgetChart.values.any((c) => c.key == v)) key = v;
    } catch (_) {}
    if (ref.mounted) state = (loaded: true, key: key);
  }

  Future<void> set(BudgetChart c) async {
    state = (loaded: true, key: c.key);
    try {
      await ref.read(tourKvProvider).write(budgetChartPageKey, c.key);
    } catch (_) {}
  }
}

final budgetChartPageProvider =
    NotifierProvider<BudgetChartPageController, ({bool loaded, String key})>(
      BudgetChartPageController.new,
    );

/// The Budget charts, one at a time, picked from a row of labelled chips
/// above the chart. Every view is named and one tap away: no swiping, no
/// dots to guess at.
class BudgetChartPager extends ConsumerWidget {
  const BudgetChartPager(this.o, {super.key});
  final BudgetOverview o;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Flex vs fixed lives on Plan details with the rest of the flex view.
    const charts = BudgetChart.values;
    final key = ref.watch(budgetChartPageProvider).key;
    final current = charts.firstWhere(
      (ch) => ch.key == key,
      orElse: () => BudgetChart.category,
    );
    final body = switch (current) {
      BudgetChart.category => _CategoryDonut(
        o,
        currency: ref.watch(homeCurrencyProvider).code,
      ),
      BudgetChart.trend => const CategoryTrendSection(showHeader: false),
      BudgetChart.flow => const CashflowSankeySection(showHeader: false),
      BudgetChart.forecast => const CashflowSection(showHeader: false),
      BudgetChart.pace => _SpendPace(o),
    };
    return Padding(
      padding: const EdgeInsets.only(top: Space.md, bottom: Space.lg),
      child: Column(
        key: const Key('chart_pager'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Semantics(
              header: true,
              child: Text(
                current.title,
                key: const Key('chart_title'),
                style: context.tt.titleMedium,
              ),
            ),
          ),
          const SizedBox(height: Space.sm),
          // One scrolling row, like the Reports span pills: wrapping the
          // five chips onto two rows pushed the chart down and read as
          // two separate controls (#440). The next chip peeks at the edge,
          // so the sideways scroll is discoverable.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Row(
              key: const Key('chart_chips'),
              children: [
                for (final (i, ch) in charts.indexed) ...[
                  if (i > 0) const SizedBox(width: Space.sm),
                  Pill(
                    ch.short,
                    key: Key('chart-chip-${ch.key}'),
                    selected: ch == current,
                    onTap: () =>
                        ref.read(budgetChartPageProvider.notifier).set(ch),
                  ),
                ],
              ],
            ),
          ),
          AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : Motion.base,
            child: KeyedSubtree(
              key: Key('chart_page_${current.key}'),
              child: Padding(
                padding: const EdgeInsets.only(top: Space.sm),
                child: body,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Spent by category as a donut, with the biggest ones listed beside it.
class _CategoryDonut extends StatefulWidget {
  const _CategoryDonut(this.o, {this.currency = 'AED'});
  final BudgetOverview o;

  /// The home currency the figures are in (#579).
  final String currency;
  @override
  State<_CategoryDonut> createState() => _CategoryDonutState();
}

class _CategoryDonutState extends State<_CategoryDonut> {
  int? _sel;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final o = widget.o;
    String money(num v) => Money.fmt(v, widget.currency, decimals: false);
    final lines = [
      for (final l in o.lines)
        if (l.spent > 0) l,
    ]..sort((a, b) => b.spent.compareTo(a.spent));
    if (lines.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(Space.gutter),
        child: Text(
          'No spending yet this month.',
          style: context.tt.bodyMedium!.copyWith(color: c.textSecondary),
        ),
      );
    }
    final total = lines.fold<double>(0, (a, l) => a + l.spent);
    final top = lines.take(5).toList();
    final rest = total - top.fold<double>(0, (a, l) => a + l.spent);
    // Each category wears its own palette colour; if two shown here share
    // one, the smaller takes the next free colour so no two slices match.
    final tints = distinctCategoryColors([
      for (final l in top) l.category.id,
    ], dark: c.isDark);
    final slices = [
      for (final l in top)
        ChartSlice(l.category.label, l.spent, tints[l.category.id]!),
      if (rest > 0) ChartSlice('Other', rest, c.seriesOther),
    ];
    final sel = (_sel != null && _sel! < slices.length) ? _sel : null;
    final shown = sel == null ? null : slices[sel];
    final line = (sel != null && sel < top.length) ? top[sel] : null;
    final donut = Semantics(
      label:
          'Spend by category, ${money(total)} in total. Tap a slice for its amount.',
      child: DonutChart(
        key: const Key('category_donut'),
        slices: slices,
        size: 128,
        thickness: 16,
        selected: sel,
        onSelect: (i) => setState(() => _sel = i),
        center: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                shown?.label ?? 'Spent',
                key: const Key('donut_centre_label'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.tt.labelSmall,
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  money(shown?.value ?? total),
                  style: PulseTheme.amount(c.textPrimary),
                ),
              ),
              if (shown != null)
                Text(
                  '${(shown.value / total * 100).round()}%',
                  style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
                ),
            ],
          ),
        ),
      ),
    );
    final legend = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < slices.length; i++)
          _LegendRow(
            currency: widget.currency,
            key: ValueKey('donut_row_$i'),
            slice: slices[i],
            total: total,
            selected: sel == i,
            dim: sel != null && sel != i,
            planned: i < top.length ? top[i].planned : null,
            onTap: () => setState(() => _sel = sel == i ? null : i),
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              donut,
              const SizedBox(width: Space.md),
              Expanded(child: legend),
            ],
          ),
          if (line != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextAction(
                'See ${line.category.label.toLowerCase()} payments',
                key: const Key('donut_see_payments'),
                onTap: () => context.push(
                  '${Routes.activity}?category=${line.category.id}',
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    super.key,
    required this.slice,
    required this.total,
    required this.selected,
    required this.dim,
    required this.onTap,
    this.planned,
    this.currency = 'AED',
  });
  final String currency;
  final ChartSlice slice;
  final double total;
  final bool selected;
  final bool dim;
  final double? planned;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final share = total <= 0 ? 0.0 : slice.value / total;
    final over = planned != null && planned! > 0 && slice.value > planned!;
    return Pressable(
      onTap: onTap,
      child: Opacity(
        opacity: dim ? 0.5 : 1,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Dot(slice.color),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Text(
                      slice.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.tt.bodyMedium!.copyWith(
                        fontWeight: selected ? FontWeight.w600 : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: Space.xs),
                  // The amount takes only the width it needs (shrinking a
                  // very large figure), so the name keeps the rest: a fixed
                  // share here cut "Transport & Fuel" to "Transpo…".
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 104),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        Money.fmt(slice.value, currency, decimals: false),
                        maxLines: 1,
                        style: PulseTheme.amount(c.textPrimary, size: 14),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: share.clamp(0.0, 1.0),
                  minHeight: 4,
                  backgroundColor: c.surfaceElevated,
                  valueColor: AlwaysStoppedAnimation(
                    over ? c.negative : slice.color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// This month so far against last month by the same day, and against an even
/// pace through the budget.
class _SpendPace extends ConsumerWidget {
  const _SpendPace(this.o);
  final BudgetOverview o;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final txs = ref.watch(transactionsProvider).value;
    if (txs == null) return const SizedBox(height: 120);
    final ccy = ref.watch(homeCurrencyProvider).code;
    final today = AppClock.now();
    final pace = spendPace(
      [
        for (final t in txs)
          if (countsAsSpend(t)) (date: t.date, amount: t.spendAmount),
      ],
      today,
      monthlyBudget: o.planned,
      payday: ref.watch(payCycleProvider).value?.payday ?? 1,
    );
    if (!pace.drawable) {
      return Padding(
        padding: const EdgeInsets.all(Space.gutter),
        child: Text(
          'The pace line appears from the second day of the month.',
          style: context.tt.bodyMedium!.copyWith(color: c.textSecondary),
        ),
      );
    }
    final diff = pace.vsLastMonth;
    final head = pace.lastMonthSameDay <= 0
        ? 'No spending last month to compare with.'
        : diff.abs() < 1
        ? 'Level with last month by day ${pace.days}.'
        : diff > 0
        ? '${Money.fmt(diff, ccy, decimals: false)} more than last month by day ${pace.days}.'
        : '${Money.fmt(-diff, ccy, decimals: false)} less than last month by day ${pace.days}.';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            head,
            key: const Key('pace_headline'),
            style: context.tt.bodyMedium,
          ),
          const SizedBox(height: Space.md),
          InspectLineChart(
            key: const Key('pace_chart'),
            format: (v) => Money.fmt(v, ccy, decimals: false),
            labels: [
              for (var d = 1; d <= pace.days; d++)
                (d == 1 || d % 5 == 0 || d == pace.days) ? '$d' : '',
            ],
            title: (i) => 'Day ${i + 1}',
            height: 160,
            series: [
              ChartSeries('This month', pace.thisMonth, c.seriesAt(0)),
              ChartSeries('Last month', pace.lastMonth, c.seriesOther),
              // A target line, not a warning: plain ink, dashed.
              if (pace.budget.isNotEmpty)
                ChartSeries(
                  'Budget pace',
                  pace.budget,
                  c.textSecondary,
                  dashed: true,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// How the plan splits between fixed bills, flexible spending and the
/// non-monthly set-asides: spent against planned, per group.
class FlexVsFixedChart extends ConsumerWidget {
  const FlexVsFixedChart({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final plan = ref.watch(budgetPlanProvider).value;
    if (plan == null || plan.rows.isEmpty) return const SizedBox.shrink();
    final ccy = ref.watch(homeCurrencyProvider).code;
    final colors = {
      BudgetGroup.fixed: c.seriesAt(0),
      BudgetGroup.flexible: c.seriesAt(1),
      BudgetGroup.nonMonthly: c.seriesAt(2),
    };
    int spent(BudgetGroup g) =>
        plan.inGroup(g).fold(0, (a, r) => a + r.spentMinor);
    int planned(BudgetGroup g) =>
        plan.inGroup(g).fold(0, (a, r) => a + r.plannedMinor);
    final totalSpent =
        spent(BudgetGroup.fixed) +
        spent(BudgetGroup.flexible) +
        spent(BudgetGroup.nonMonthly);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
      child: Column(
        key: const Key('flex_vs_fixed'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            label: 'Share of spending by group',
            child: StackedBar(
              height: 14,
              slices: [
                for (final g in BudgetGroup.values)
                  if (spent(g) > 0)
                    ChartSlice(g.label, spent(g) / 100, colors[g]!),
              ],
            ),
          ),
          const SizedBox(height: Space.md),
          if (totalSpent == 0)
            Text(
              'Nothing spent against the plan yet.',
              style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
            ),
          for (final g in BudgetGroup.values)
            if (plan.inGroup(g).isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.xs),
                child: Row(
                  children: [
                    Dot(colors[g]!),
                    const SizedBox(width: Space.sm),
                    Expanded(
                      child: Text(g.label, style: context.tt.bodyMedium),
                    ),
                    Flexible(
                      child: Text(
                        '${Money.fmt(spent(g) / 100, ccy, decimals: false)} of ${Money.fmt(planned(g) / 100, ccy, decimals: false)}',
                        textAlign: TextAlign.end,
                        style: context.tt.bodySmall!.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
