import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/flex_budget.dart' show BudgetGroup, monthKeyFor;
import '../../core/icons/category_tint.dart';
import '../../core/router/router.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/home_currency_providers.dart';
import '../../data/insights.dart' show SafeToSpend;
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/safe_reason.dart';
import '../home/home_sheets.dart' show SafeToSpendSheet;
import '../why/why_sheet.dart';
import 'flex_budget_section.dart' show openMoveMoney;

/// How one budget line is doing. Plain words, three states, so the tab can
/// say "2 over, 1 close, 6 on track" and nothing more complicated.
enum LineStatus {
  over('Over'),
  close('Close'),
  onTrack('On track');

  const LineStatus(this.label);
  final String label;

  /// Same thresholds as [PulseColors.forProgress]: close from 85%.
  static LineStatus of(BudgetLine l) =>
      l.progress > 1 ? over : (l.progress >= 0.85 ? close : onTrack);
}

/// How far off its set amount a bill may land and still count as paid.
double billSlack(double planned) => (planned * 0.02).clamp(5.0, 50.0);

/// A bill is never "close": it is paid, due, or more than it should be.
LineStatus billStatus(BudgetLine l) =>
    l.spent > l.planned + billSlack(l.planned)
    ? LineStatus.over
    : LineStatus.onTrack;

/// The one-line verdict under the big number. Pace-aware: half the budget
/// gone a quarter of the way in reads as "spending fast", not "on track".
({String text, Color color}) budgetVerdict(
  BuildContext context,
  BudgetOverview o,
) {
  final c = context.pc;
  if (o.planned == 0)
    return (text: 'No budget set yet', color: c.textSecondary);
  if (o.remaining < 0) return (text: 'Over budget', color: c.negative);
  if (o.progress >= 0.85)
    return (text: 'Close to your limit', color: c.warning);
  final dim = o.daysInMonth <= 0 ? 30 : o.daysInMonth;
  final gone = ((dim - o.daysLeft) / dim).clamp(0.0, 1.0);
  if (o.progress > gone + 0.15) {
    return (text: 'Spending a little fast', color: c.warning);
  }
  return (text: 'On track', color: c.positive);
}

/// The top of Budget: what is left (or over), how much was spent of how much,
/// and what that means per day.
///
/// "Left to spend" is Home's number ([safe]), worked out once and opened in
/// the same sheet (#724). What the plan itself has left is a second figure
/// under it, named for what it is. Over budget, or with no budget, the card
/// is about the plan alone; tap the number for every payment in it.
class BudgetSummaryCard extends ConsumerWidget {
  const BudgetSummaryCard(this.o, {super.key, this.safe});
  final BudgetOverview o;

  /// Null when it could not be worked out: only the plan is shown then.
  final SafeToSpend? safe;

  // The hero number sits in Pulse's forest-green card, the same family as
  // Home's; the verdict and pace read their colours from the card.
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Figures in the home currency (#579).
    final ccy = ref.watch(homeCurrencyProvider).code;
    return ForestCard(
      key: const Key('budget_hero_surface'),
      padding: const EdgeInsets.symmetric(vertical: Space.lg + 2),
      child: Builder(builder: (context) => _body(context, ccy)),
    );
  }

  Widget _body(BuildContext context, String ccy) {
    String money(num v) => Money.fmt(v, ccy, decimals: false);
    final c = context.pc;
    final noBudget = o.planned == 0;
    final over = !noBudget && o.remaining < 0;
    final free = noBudget || over || !(safe?.known ?? false) ? null : safe;
    // Nothing left to spend: why, instead of "On track" beside AED 0.
    final gone = free == null ? null : safeUsedUpLine(free);
    final v = gone == null
        ? budgetVerdict(context, o)
        : (text: gone, color: c.warning);
    final planLeft = money(o.remaining);
    final perDay = free?.today ?? o.safePerDay;
    final days = '${o.daysLeft} ${o.daysLeft == 1 ? 'day' : 'days'} left';
    // Rollout (calm ledger, living pulse): the one hero number sits on a
    // verdict-tinted grouped surface, so Budget reads at a glance and the
    // colour means money state — nothing else on the tab competes with it.
    return HeroNumber(
      key: const Key('budget_summary'),
      label: noBudget
          ? 'Spent this month'
          : over
          ? 'Over budget by'
          : (free == null ? 'Left in your plan' : 'Left to spend'),
      value: noBudget ? o.spent : (free?.available ?? o.remaining.abs()),
      currency: ccy,
      color: over ? c.negative : (gone == null ? null : c.warning),
      onTap: free == null
          ? () => showWhySpent(context, o.spent)
          : () => showPulseSheet<void>(
              context,
              builder: (_) => SafeToSpendSheet(free),
            ),
      caption: noBudget ? days : null,
      footer: noBudget
          ? Padding(
              // Spending but no budget: building one is the first thing to
              // do, so both ways in sit right under the number.
              padding: const EdgeInsets.only(top: Space.md),
              child: Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  PrimaryButton(
                    key: const Key('budget_set_one'),
                    label: 'Build my budget',
                    icon: Icons.auto_awesome_outlined,
                    expand: false,
                    onPressed: () => context.push(Routes.budgetSetup),
                  ),
                  PrimaryButton(
                    key: const Key('budget_import_top'),
                    label: 'Import my sheet',
                    icon: Icons.upload_file_outlined,
                    secondary: true,
                    expand: false,
                    onPressed: () => context.push(Routes.budgetImport),
                  ),
                ],
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Two figures that read the same are one figure.
                if (free != null && planLeft != money(free.available))
                  Padding(
                    padding: const EdgeInsets.only(top: Space.xs),
                    child: Text(
                      'Left in your plan: $planLeft',
                      key: const Key('budget_plan_left'),
                      style: context.tt.bodyMedium!.copyWith(
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                Pressable(
                  key: const Key('budget_spent_why'),
                  onTap: () => showWhySpent(context, o.spent),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: Space.xs),
                    child: Text(
                      '${money(o.spent)} spent of ${money(o.planned)} · $days',
                      style: context.tt.bodyMedium,
                    ),
                  ),
                ),
                const SizedBox(height: Space.xs),
                _PaceMeter(o, color: v.color),
                // Over: the label already says so; no second "Over budget".
                if (!over) const SizedBox(height: Space.md),
                if (!over)
                  Row(
                    children: [
                      Dot(v.color),
                      const SizedBox(width: Space.sm),
                      Expanded(
                        child: Text(
                          v.text,
                          key: const Key('budget_verdict'),
                          style: context.tt.bodyMedium!.copyWith(
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                      if (o.daysLeft > 0 && gone == null) ...[
                        const SizedBox(width: Space.sm),
                        // Flexible so a large per-day amount at large
                        // text wraps instead of overflowing the hero.
                        Flexible(
                          child: Text(
                            '${money(perDay)} a day',
                            key: const Key('budget_per_day'),
                            textAlign: TextAlign.right,
                            style: context.tt.bodyMedium!.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
              ],
            ),
    );
  }
}

/// Spending progress against time: the fill is money gone, the tick is how
/// much of the month is gone. Fill past the tick = spending fast, readable
/// without doing maths. Words underneath say the same for everyone.
class _PaceMeter extends StatelessWidget {
  const _PaceMeter(this.o, {required this.color});
  final BudgetOverview o;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final dim = o.daysInMonth <= 0 ? 30 : o.daysInMonth;
    final gone = ((dim - o.daysLeft) / dim).clamp(0.0, 1.0);
    final spentPct = (o.progress * 100).round();
    final gonePct = (gone * 100).round();
    return Semantics(
      container: true,
      label:
          '$spentPct percent of budget spent, '
          '$gonePct percent of the month gone',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, box) => Stack(
                clipBehavior: Clip.none,
                children: [
                  Meter(value: o.progress, color: color, height: 8),
                  Positioned(
                    left: (box.maxWidth * gone - 1).clamp(
                      0.0,
                      box.maxWidth - 2,
                    ),
                    top: -3,
                    child: Container(
                      key: const Key('budget_pace_tick'),
                      width: 2,
                      height: 14,
                      decoration: BoxDecoration(
                        color: c.textPrimary,
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Space.sm),
            Text(
              '$spentPct% spent · $gonePct% of the month gone',
              key: const Key('budget_pace_words'),
              style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// Categories as one plain list: over first, then close, then the rest, each
/// with a bar and what is left. Bills sit apart with Paid / Due, and spending
/// with no budget is called out so the total above makes sense.
class BudgetCategoryList extends ConsumerStatefulWidget {
  const BudgetCategoryList(this.o, {super.key});
  final BudgetOverview o;
  @override
  ConsumerState<BudgetCategoryList> createState() => _ListState();
}

class _ListState extends ConsumerState<BudgetCategoryList> {
  LineStatus? _only;

  @override
  Widget build(BuildContext context) {
    final o = widget.o;
    final plan = ref.watch(budgetPlanProvider).value;
    final cats = ref.watch(categoriesProvider).value ?? SpendCategory.defaults;
    bool isBill(BudgetLine l) =>
        plan?.row(l.category.id)?.group == BudgetGroup.fixed;
    final budgeted = [
      for (final l in o.lines)
        if (l.planned > 0) l,
    ];
    final unbudgeted = [
      for (final l in o.lines)
        if (l.planned == 0 && l.spent > 0) l,
    ]..sort((a, b) => b.spent.compareTo(a.spent));
    final spending = [
      for (final l in budgeted)
        if (!isBill(l)) l,
    ]..sort((a, b) => b.progress.compareTo(a.progress));
    final bills = [
      for (final l in budgeted)
        if (isBill(l)) l,
    ]..sort((a, b) => b.planned.compareTo(a.planned));
    LineStatus st(BudgetLine l) => isBill(l) ? billStatus(l) : LineStatus.of(l);
    final count = {
      for (final s in LineStatus.values)
        s: budgeted.where((l) => st(l) == s).length,
    };
    bool shown(BudgetLine l) => _only == null || st(l) == _only;
    final unTotal = unbudgeted.fold<double>(0, (a, l) => a + l.spent);
    // Moving money only makes sense on this month's plan.
    final canCover =
        plan != null &&
        plan.month == monthKeyFor(ref.watch(budgetMonthProvider));
    return Column(
      key: const Key('budget_list'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (budgeted.isNotEmpty) ...[
          SectionHeader(
            'Categories',
            action: 'Edit',
            onAction: () => context.push(Routes.categories),
          ),
          const SizedBox(height: Space.md),
          _StatusTiles(
            count: count,
            selected: _only,
            onTap: (s) => setState(() => _only = _only == s ? null : s),
          ),
          if (_only != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.gutter,
                Space.sm,
                Space.gutter,
                0,
              ),
              child: Text(
                'Showing ${_only!.label.toLowerCase()} only · tap again to show all',
                key: const Key('budget_filter_hint'),
                style: context.tt.bodySmall!.copyWith(
                  color: context.pc.textSecondary,
                ),
              ),
            ),
          const SizedBox(height: Space.sm),
          if (_only != null && !budgeted.any(shown))
            Padding(
              padding: const EdgeInsets.all(Space.gutter),
              child: Text(
                'Nothing here right now.',
                style: context.tt.bodyMedium!.copyWith(
                  color: context.pc.textSecondary,
                ),
              ),
            ),
          RowGroup(
            key: const Key('budget_spending'),
            indent: _CategoryMark.size + Space.md,
            children: [
              for (final l in spending)
                if (shown(l))
                  _LineRow(
                    l,
                    onCover: canCover && LineStatus.of(l) == LineStatus.over
                        ? () => openMoveMoney(
                            context,
                            ref,
                            plan,
                            cats,
                            ref.read(budgetMonthProvider),
                            to: l.category.id,
                          )
                        : null,
                  ),
            ],
          ),
          if (bills.any(shown)) ...[
            const SectionHeader('Bills'),
            RowGroup(
              key: const Key('budget_bills'),
              indent: _CategoryMark.size + Space.md,
              children: [
                for (final l in bills)
                  if (shown(l)) _BillRow(l),
              ],
            ),
          ],
        ],
        if (unbudgeted.isNotEmpty && _only == null) ...[
          SectionHeader(
            'Not in your budget',
            action: 'Set amounts',
            onAction: () => context.push(Routes.categories),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.xs,
              Space.gutter,
              Space.sm,
            ),
            child: Text(
              '${_money(ref, unTotal)} spent in categories with no amount set.',
              key: const Key('budget_unbudgeted_note'),
              style: context.tt.bodySmall!.copyWith(
                color: context.pc.textSecondary,
              ),
            ),
          ),
          RowGroup(
            key: const Key('budget_unbudgeted'),
            indent: _CategoryMark.size + Space.md,
            children: [
              for (final l in unbudgeted)
                ListRow(
                  key: Key('line_${l.category.id}'),
                  leading: _CategoryMark(l.category),
                  title: l.category.label,
                  subtitle: 'No budget',
                  onTap: () =>
                      showWhySpent(context, l.spent, category: l.category),
                  trailing: Text(
                    _money(ref, l.spent),
                    style: PulseTheme.amount(context.pc.textPrimary, size: 15),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Three counts that double as a filter: tap "Over" to see only those.
class _StatusTiles extends StatelessWidget {
  const _StatusTiles({
    required this.count,
    required this.selected,
    required this.onTap,
  });
  final Map<LineStatus, int> count;
  final LineStatus? selected;
  final ValueChanged<LineStatus> onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    Color tone(LineStatus s) => switch (s) {
      LineStatus.over => c.negative,
      LineStatus.close => c.warning,
      LineStatus.onTrack => c.positive,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
      child: Row(
        children: [
          for (final s in LineStatus.values) ...[
            if (s != LineStatus.over) const SizedBox(width: Space.sm),
            Expanded(
              child: Semantics(
                button: true,
                selected: selected == s,
                label: '${count[s]} ${s.label}. Tap to show only these.',
                child: SurfaceCard(
                  key: Key('budget_status_${s.name}'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: Space.md,
                    vertical: Space.md,
                  ),
                  color: selected == s
                      ? Color.alphaBlend(
                          tone(s).withValues(alpha: c.isDark ? 0.18 : 0.10),
                          c.surface,
                        )
                      : null,
                  borderColor: selected == s ? tone(s) : null,
                  onTap: () => onTap(s),
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${count[s]}',
                          style: PulseTheme.amount(
                            count[s] == 0 ? c.textTertiary : tone(s),
                            size: 22,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          s.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.tt.bodySmall!.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The category's own glyph (or monogram when it has none) in its colour on
/// a tinted disc. The old 32pt well at 11% tint read as an empty pale
/// circle in light and dark screenshots, so the mark is bigger, the glyph
/// is filled, and the tint/border carry the category colour clearly.
class _CategoryMark extends StatelessWidget {
  const _CategoryMark(this.category);
  final SpendCategory category;
  static const double size = 40;

  @override
  Widget build(BuildContext context) {
    final dark = context.pc.isDark;
    final tint = categoryTint(categoryTokenFor(category.id), dark: dark);
    final label = category.label.trim();
    return Container(
      key: ValueKey('budget_category_mark_${category.id}'),
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: dark ? 0.24 : 0.16),
        shape: BoxShape.circle,
        border: Border.all(color: tint.withValues(alpha: dark ? 0.55 : 0.4)),
      ),
      child: hasOwnGlyph(category)
          ? CategoryIcon(category, size: 24, filled: true, color: tint)
          : Text(
              label.isEmpty ? '?' : label[0].toUpperCase(),
              style: context.tt.titleMedium?.copyWith(
                color: tint,
                fontWeight: FontWeight.w700,
              ),
            ),
    );
  }
}

/// Name and what is left on top, a bar, then "AED 741 of 1,600". Tap for the
/// payments behind it. An over line offers "Cover it" to move money in.
class _LineRow extends ConsumerWidget {
  const _LineRow(this.l, {this.onCover});
  final BudgetLine l;
  final VoidCallback? onCover;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final s = LineStatus.of(l);
    final tone = switch (s) {
      LineStatus.over => c.negative,
      LineStatus.close => c.warning,
      LineStatus.onTrack => c.positive,
    };
    final left = l.planned - l.spent;
    return Pressable(
      key: Key('line_${l.category.id}'),
      onTap: () => showWhySpent(context, l.spent, category: l.category),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CategoryMark(l.category),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l.category.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.tt.bodyLarge,
                        ),
                      ),
                      const SizedBox(width: Space.sm),
                      // Cap and scale the amount down instead of letting
                      // it push the row past the edge at large text: the
                      // 40pt category mark leaves this column 268pt at
                      // 360px wide, and "AED … over" at 1.5x text is
                      // wider than that on its own. At normal text the
                      // amount is under the cap and renders untouched.
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 160),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(
                            s == LineStatus.over
                                ? '${_money(ref, -left)} over'
                                : '${_money(ref, left)} left',
                            softWrap: false,
                            style: PulseTheme.amount(
                              s == LineStatus.over ? c.negative : c.textPrimary,
                              size: 15,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.sm),
                  Meter(value: l.progress, color: tone, height: 6),
                  const SizedBox(height: Space.xs),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_money(ref, l.spent)} of ${Money.number(l.planned)} · ${(l.progress * 100).round()}%',
                          style: context.tt.bodySmall!.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                      if (onCover != null)
                        OutlineAction(
                          'Cover it',
                          key: Key('cover_line_${l.category.id}'),
                          semanticLabel: 'Cover ${l.category.label}',
                          onTap: onCover,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A bill: Paid, part paid, or still due, at its set amount.
class _BillRow extends ConsumerWidget {
  const _BillRow(this.l);
  final BudgetLine l;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    // A bill paid within a few dirhams of its set amount is paid: "AED 1 due"
    // on a 400 bill is rounding, not a bill.
    final slack = billSlack(l.planned);
    final paid = l.spent >= l.planned - slack;
    final over = l.spent > l.planned + slack;
    final String status;
    final Color tone;
    if (over) {
      status = '${_money(ref, l.spent - l.planned)} more';
      tone = c.negative;
    } else if (paid) {
      status = 'Paid';
      tone = c.positive;
    } else if (l.spent > 0) {
      status = '${_money(ref, l.planned - l.spent)} due';
      tone = c.textPrimary;
    } else {
      status = 'Due';
      tone = c.textPrimary;
    }
    return ListRow(
      key: Key('bill_${l.category.id}'),
      leading: _CategoryMark(l.category),
      title: l.category.label,
      subtitle: over
          ? '${_money(ref, l.spent)} paid, ${Money.number(l.planned)} set'
          : '${_money(ref, l.planned)} a month',
      onTap: () => showWhySpent(context, l.spent, category: l.category),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (paid && !over) ...[
            Icon(Icons.check_circle_rounded, size: 16, color: tone),
            const SizedBox(width: 4),
          ],
          Text(status, style: PulseTheme.amount(tone, size: 15)),
        ],
      ),
    );
  }
}

/// A whole amount in the home currency (#579); exactly `Money.aed` for AED.
String _money(WidgetRef ref, num v) =>
    Money.fmt(v, ref.watch(homeCurrencyProvider).code, decimals: false);
