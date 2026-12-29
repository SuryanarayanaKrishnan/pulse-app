import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/plural.dart';
import '../../../core/router/router.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/text_scale.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/card_util.dart';
import '../../../data/insights.dart' show SafeToSpend;
import '../../../data/home_currency_providers.dart';
import '../../../data/models.dart';
import '../../../core/utils/app_clock.dart';
import '../../../data/net_worth_change.dart';
import '../../../data/providers.dart';
import '../../../data/safe_reason.dart';
import '../../../data/splits_util.dart';
import '../../cards/card_glance_section.dart';
import '../../transactions/tx_detail_sheet.dart';
import '../../transactions/tx_tile.dart';
import '../../tour/tab_tip.dart';
import '../../tour/tour_progress.dart';
import '../../goals/contribution_sheet.dart';
import '../../goals/goal_widgets.dart';
import '../../goals/goals_screen.dart';
import '../../budgets/overrun_section.dart';
import '../../cards/best_moves_strip.dart';
import '../../cards/cap_watch_card.dart';
import '../../net_worth/wealth_screen.dart' show showNetWorthWhy;
import '../../onboarding/setup_screen.dart' show openSetupStep;
import '../../onboarding/setup_steps.dart' show SetupStep;
import '../../why/why_sheet.dart';
import '../../../data/why_number.dart';
import '../home_extras.dart';
import '../home_sheets.dart';
import '../home_pocket.dart';
import '../../../data/daily_recap.dart' show spendByDay;
import '../../../core/engine/dates.dart' show toDubaiDate;
import 'dashboard_layout.dart';
import 'top_merchants.dart';
import '../../coach/coach.dart';

/// One metric widget as it appears on Home. Regular shows the detail, compact
/// folds it to a single quiet row. Widgets with nothing to say yet render
/// nothing, so a fresh install never shows a wall of zeros.
class DashTile extends ConsumerWidget {
  const DashTile(this.widget, {super.key});
  final DashWidget widget;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final compact = widget.size == WidgetSize.compact;
    return switch (widget.kind) {
      DashKind.safeToSpend => SafeToSpendTile(compact: compact),
      // The month so far: the budget, then where most of it went (#338).
      DashKind.budgetProgress =>
        compact
            ? const _BudgetTile(compact: true)
            : const Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [_BudgetTile(compact: false), _TopMerchantsTile()],
              ),
      DashKind.upcoming => _UpcomingTile(compact: compact),
      DashKind.cardRewards => _RewardsTile(compact: compact),
      DashKind.netWorth => _NetWorthTile(compact: compact),
      DashKind.spendByCategory => _CategoryTile(compact: compact),
      DashKind.cashFlow => _CashFlowTile(compact: compact),
      DashKind.savingsRate => _SavingsTile(compact: compact),
      DashKind.splitBalances => _SplitsTile(compact: compact),
      DashKind.recentCaptures => _RecentTile(compact: compact),
      DashKind.goals => _GoalsTile(compact: compact),
      DashKind.bestMoves => const BestMovesStrip(),
      DashKind.review => const ReviewTile(),
      DashKind.health => const HealthTile(),
      DashKind.capWatch => const CapWatchCard(),
      DashKind.overrun => const OverrunHomeLine(),
      DashKind.family => const FamilyTile(),
      DashKind.monthlyClose => const CloseTile(),
    };
  }
}

TextStyle _num(BuildContext context, [Color? color]) =>
    PulseTheme.amount(color ?? context.pc.textPrimary);

/// A compact widget: one titled row on the page background.
Widget _compactRow(
  BuildContext context, {
  required String title,
  required String subtitle,
  required Widget trailing,
  Color? subtitleColor,
  VoidCallback? onTap,
}) => RowGroup(
  children: [
    ListRow(
      title: title,
      subtitle: subtitle,
      subtitleColor: subtitleColor,
      trailing: trailing,
      chevron: onTap != null,
      onTap: onTap,
    ),
  ],
);

class _Section extends StatelessWidget {
  const _Section(this.title, this.child, {this.action, this.onAction});
  final String title;
  final Widget child;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHeader(title, action: action, onAction: onAction),
      child,
    ],
  );
}

// ---- Safe to spend ----

class SafeToSpendTile extends ConsumerWidget {
  const SafeToSpendTile({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final s = ref.watch(safeToSpendProvider);
    // In the home currency (#579, #583); exactly Money.aed for AED.
    final hm = ref.watch(homeMoneyProvider);
    return s.when(
      loading: () => const Padding(
        padding: screenPad,
        child: Skeleton(height: 120, radius: Radii.md),
      ),
      error: (e, _) => Padding(
        padding: screenPad,
        // The button sits under the text, so large text keeps the full width.
        child: Column(
          key: const Key('safe-error'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "Couldn't work out today's number",
              style: context.tt.titleSmall,
            ),
            const SizedBox(height: 2),
            Text(
              'Pulse had trouble reading your payments just now. '
              'Nothing was deleted.',
              style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
            ),
            TextAction(
              'Try again',
              key: const Key('safe-retry'),
              onTap: () => ref.invalidate(safeToSpendProvider),
            ),
          ],
        ),
      ),
      data: (v) {
        final none = v.available <= 0;
        void open() =>
            showPulseSheet<void>(context, builder: (_) => SafeToSpendSheet(v));
        if (!v.known) {
          return CoachTarget(
            id: 'safe',
            child: TabTip(
              tab: TipTab.home,
              child: _SafeNotKnown(compact: compact),
            ),
          );
        }
        return CoachTarget(
          id: 'safe',
          child: TabTip(
            tab: TipTab.home,
            child: compact
                ? Pressable(
                    onTap: open,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Space.gutter,
                        Space.lg,
                        Space.gutter,
                        Space.xs,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Safe pace per day',
                              style: context.tt.bodyLarge,
                            ),
                          ),
                          Text(
                            hm.fmt(v.today, decimals: false),
                            style: PulseTheme.amount(
                              none ? c.warning : c.textPrimary,
                              size: 22,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : _SafeHero(v, onTap: open),
          ),
        );
      },
    );
  }
}

/// No balance and no budget: the number is not known, so Home asks for what
/// is missing instead of showing AED 0 (#728). One line and one button.
class _SafeNotKnown extends ConsumerWidget {
  const _SafeNotKnown({required this.compact});
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // With the salary in, the budget is what is missing.
    final salary = ref.watch(manualSalaryProvider).value != null;
    final line = salary
        ? 'Build a budget to see a daily amount'
        : 'Add your salary to see a daily amount';
    void open() => openSetupStep(
      context,
      ref,
      salary ? SetupStep.budget : SetupStep.salary,
    );
    if (compact) {
      return RowGroup(
        children: [
          ListRow(
            key: const Key('safe_add_salary'),
            title: line,
            chevron: true,
            onTap: open,
          ),
        ],
      );
    }
    return ForestCard(
      key: const Key('safe_hero'),
      radius: HomePocket.radius,
      margin: const EdgeInsets.symmetric(horizontal: HomePocket.margin),
      padding: const EdgeInsets.all(Space.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            line,
            style: context.tt.titleMedium?.copyWith(
              color: context.pc.onBand.textPrimary,
            ),
          ),
          const SizedBox(height: Space.lg),
          PrimaryButton(
            key: const Key('safe_add_salary'),
            label: salary ? 'Build my budget' : 'Add my salary',
            onPressed: open,
          ),
        ],
      ),
    );
  }
}

/// The line under the number: what today has taken, what used the number up,
/// or that today is untouched. Null while today's spending is not read yet.
/// "The full amount is yours" only ever sits next to an amount (#728).
String? heroLine(
  SafeToSpend v,
  BudgetOverview? budget, {
  String currency = 'AED',
}) {
  final spent = spentTodayLine(budget, currency: currency);
  final gone = safeUsedUpLine(v);
  if (gone != null) return spent == null ? gone : '$spent $gone';
  if (v.today < 0.5) {
    final little =
        'Less than ${Money.fmt(1, currency, decimals: false)} a day is free.';
    return spent == null ? little : '$spent $little';
  }
  if (spent != null) return spent;
  return budget == null
      ? null
      : 'Nothing spent yet today. The full amount is yours.';
}

/// How much of today's allowance is already used, 0..1. [remainingToday] is
/// what is still safe to spend today, so the day's allowance is the two
/// together; a day with nothing spent and nothing left reads as full.
double todayPace({required double spentToday, required double remainingToday}) {
  final allowance = spentToday + remainingToday;
  if (allowance <= 0) return spentToday > 0 ? 1 : 0;
  return (spentToday / allowance).clamp(0.0, 1.0).toDouble();
}

/// Home's one dominant number, in a rounded forest-green card that sits in
/// a light "pocket" on the stone page. The card holds only what answers
/// "am I okay today?": the label, the number, one line on what today has
/// already taken, and the last 14 days of spending against today's
/// allowance. What comes off later and how it is worked out sit in the
/// pocket under the card, one tap from the full working.
class _SafeHero extends ConsumerWidget {
  const _SafeHero(this.v, {required this.onTap});
  final SafeToSpend v;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final on = c.onBand;
    final none = v.available <= 0;
    final budget = ref.watch(budgetProvider).value;
    final spent = budget?.spentToday ?? 0;
    final pace = todayPace(spentToday: spent, remainingToday: v.today);
    final txs = ref.watch(transactionsProvider).value;
    final today = toDubaiDate(AppClock.now());
    final days = txs == null ? null : spendByDay(txs, today: today);
    final mint = on.accent;
    final hm = ref.watch(homeMoneyProvider);
    final card = ForestCard(
      key: const Key('safe_hero'),
      radius: HomePocket.radius,
      margin: EdgeInsets.zero,
      padding: EdgeInsets.zero,
      child: Pressable(
        onTap: onTap,
        scale: 0.99,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.lg,
            Space.gutter,
            Space.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The label, and on its right the way into the working: the
              // whole card opens it too, but people who would never guess
              // that a number is a button read the words.
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: Space.sm,
                children: [
                  Text(
                    'Safe pace per day',
                    style: context.tt.labelLarge?.copyWith(
                      color: mint,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Semantics(
                    button: true,
                    child: GestureDetector(
                      key: const Key('hero_how'),
                      behavior: HitTestBehavior.opaque,
                      onTap: onTap,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 32),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                'How is this worked out',
                                style: context.tt.labelLarge?.copyWith(
                                  color: on.textSecondary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: on.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              Semantics(
                button: true,
                hint: 'Shows the payments behind this number',
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: SplitAmount(
                    v.today,
                    key: const Key('hero_band_amount'),
                    color: none ? on.warning : on.textPrimary,
                    currencyColor: mint,
                    currencyCode: hm.code,
                  ),
                ),
              ),
              if (heroLine(v, budget, currency: hm.code) case final line?) ...[
                const SizedBox(height: Space.xs),
                Text(
                  line,
                  key: const Key('hero_spent_today'),
                  style: context.tt.bodyMedium?.copyWith(
                    color: on.textSecondary,
                    fontSize: 14,
                  ),
                ),
              ],
              if (days != null) ...[
                const SizedBox(height: Space.md),
                SpendBars(
                  key: const Key('hero_today_pace'),
                  currency: hm.code,
                  days: days,
                  today: today,
                  // Today's allowance: what was safe this morning,
                  // before today's payments came off. The same figure
                  // the "% used" reads against.
                  pace: budget == null ? v.today : spent + v.today,
                  usedLabel: budget != null && spent > 0
                      ? '${(pace * 100).round()}% used'
                      : null,
                  over: none || pace >= 1,
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return HomePocket(
      card: card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [_HeroFooter(v)],
      ),
    );
  }
}

/// Three grey "AED 0" figures say nothing; one sentence says the same.
bool nothingPromised(SafeToSpend v) =>
    v.bills <= 0 && v.cardDues <= 0 && v.goals <= 0;

/// Shows that the number already reacts to today's spending: "Spent today:
/// AED 80 across 3 payments, already taken off." Null when nothing was spent.
/// [currency] is the home currency the budget is in (#583).
String? spentTodayLine(BudgetOverview? b, {String currency = 'AED'}) {
  if (b == null || b.spentToday <= 0) return null;
  final n = b.paymentsToday;
  final across = n > 1 ? ' across $n payments' : '';
  return 'Spent today: ${Money.fmt(b.spentToday, currency, decimals: false)}$across, '
      'already taken off.';
}

/// "Card dues AED 0" next to a big card bill reads as a mistake: the bill
/// just falls after this period. Say when it lands instead.
String? _laterDue(WidgetRef ref, int daysLeft) {
  final cards = ref.watch(myCardsProvider).value ?? const [];
  final later = [
    for (final k in cards)
      if (k.totalDue > 0 && k.hasDueDate) dueInfo(k),
  ]..sort((a, b) => a.daysLeft.compareTo(b.daysLeft));
  if (later.isEmpty || later.first.daysLeft <= daysLeft) return null;
  final onDay = later
      .where((d) => d.card.dueDate == later.first.card.dueDate)
      .toList();
  final total = onDay.fold<double>(0, (a, d) => a + d.totalDue);
  if (onDay.any((d) => !d.billKnown)) {
    return 'Card bills fall on '
        '${DateFormat('d MMM').format(later.first.card.dueDate)}, after this '
        'period. ${Money.aed(total, decimals: false)} on them so far, not all '
        'bills are in yet.';
  }
  // Card dues stay in the card's billing currency (#581).
  return 'Card bills of ${Money.aed(total, decimals: false)} fall on '
      '${DateFormat('d MMM').format(later.first.card.dueDate)}, after this period.';
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value, this.currency);
  final String label;
  final double value;

  /// The home currency [value] is in (#583).
  final String currency;
  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final amount = Text(
      Money.fmt(value, currency, decimals: false),
      style: PulseTheme.amount(
        value == 0 ? c.textTertiary : c.textPrimary,
        size: 15,
      ),
    );
    // Large text: one line each, label left and amount right, so "Card dues"
    // and "AED 14,950" are never squeezed into a third of the width.
    if (context.largeText) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(label, style: context.tt.bodySmall)),
            const SizedBox(width: Space.sm),
            // The largest text sizes: the amount shrinks to fit, never
            // spills past the card.
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: amount,
              ),
            ),
          ],
        ),
      );
    }
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.only(right: Space.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: context.tt.bodySmall),
            const SizedBox(height: 2),
            // A third of a small phone at 1.3x text is too narrow for
            // "AED 11,760": shrink it a touch rather than put "AED" on one
            // line and the number on the next.
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: amount,
            ),
          ],
        ),
      ),
    );
  }
}

/// The pocket under the hero card: what is free until payday, what comes off
/// before it (bills, card dues, goals) or that nothing does, and, when card
/// dues are zero only because the bills fall after this period, when they
/// land.
class _HeroFooter extends ConsumerWidget {
  const _HeroFooter(this.v);
  final SafeToSpend v;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final note = v.cardDues > 0 ? null : _laterDue(ref, v.daysLeft);
    final none = v.available <= 0;
    final end = v.nextPayday == null ? 'month end' : 'payday';
    final period = v.nextPayday == null
        ? 'for the next ${counted(v.daysLeft, 'day')}'
        : 'until payday on ${DateFormat('d MMM').format(v.nextPayday!)} '
              '(${v.daysLeft} ${v.daysLeft == 1 ? 'day' : 'days'})';
    // On the line above the three figures: short enough for one line.
    final short = v.nextPayday == null
        ? 'for ${v.daysLeft} ${v.daysLeft == 1 ? 'day' : 'days'}'
        : period;
    final ccy = ref.watch(homeCurrencyProvider).code;
    final free = Money.fmt(v.available, ccy, decimals: false);
    final style = context.tt.bodySmall?.copyWith(color: c.textSecondary);
    final strong = TextStyle(
      color: c.textPrimary,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (nothingPromised(v) && none)
          Text(
            'No bills, card dues or goals come off before $end.',
            key: const Key('hero_nothing_promised'),
            style: style,
          )
        else if (nothingPromised(v))
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: free, style: strong),
                TextSpan(
                  text:
                      ' left to spend $period. Nothing comes off before $end.',
                ),
              ],
            ),
            key: const Key('hero_nothing_promised'),
            style: style,
          )
        else ...[
          if (none)
            Text(
              // Why there is nothing left is on the card above.
              'Still to come off before $end:',
              style: style,
            )
          else
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: free, style: strong),
                  TextSpan(text: ' left to spend $short, after'),
                ],
              ),
              style: style,
            ),
          const SizedBox(height: Space.sm),
          if (context.largeText)
            Column(
              key: const Key('hero_figures_stacked'),
              children: [
                _Figure('Bills', v.bills, ccy),
                _Figure('Card dues', v.cardDues, ccy),
                _Figure('Goals', v.goals, ccy),
              ],
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Figure('Bills', v.bills, ccy),
                _Figure('Card dues', v.cardDues, ccy),
                _Figure('Goals', v.goals, ccy),
              ],
            ),
        ],
        if (note != null) ...[
          const SizedBox(height: Space.sm),
          Text(note, key: const Key('hero_later_dues'), style: style),
        ],
      ],
    );
  }
}

// ---- Budget progress ----

class _BudgetTile extends ConsumerWidget {
  const _BudgetTile({required this.compact});
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final b = ref.watch(budgetProvider).value;
    if (b == null) return const SizedBox.shrink();
    // In the home currency (#579); exactly Money.aed for AED.
    final ccy = ref.watch(homeCurrencyProvider).code;
    String money(num v) => Money.fmt(v, ccy, decimals: false);
    void open() => context.go(Routes.budget);
    if (b.planned <= 0) {
      // No budget yet: one small line with what was spent so far, in the
      // home currency, so Home still has a total (#623).
      if (b.spent <= 0) return const SizedBox.shrink();
      return _compactRow(
        context,
        title: 'Spent so far',
        subtitle: 'No budget set · ${counted(b.daysLeft, 'day')} to go',
        trailing: KeyedSubtree(
          key: const Key('home_spent_no_budget'),
          child: Text(money(b.spent), style: _num(context)),
        ),
        onTap: open,
      );
    }
    final over = b.spent > b.planned;
    final tone = over ? c.negative : (b.progress > 0.85 ? c.warning : c.accent);
    final left = over
        ? '${money(b.spent - b.planned)} over'
        : '${money(b.remaining)} left in your plan';
    if (compact) {
      return _compactRow(
        context,
        title: 'Budget',
        subtitle: '$left · ${counted(b.daysLeft, 'day')} to go',
        subtitleColor: over ? c.negative : null,
        trailing: ProgressRing(
          progress: b.progress.clamp(0, 1).toDouble(),
          size: 28,
          stroke: 3,
          color: tone,
        ),
        onTap: open,
      );
    }
    return _Section(
      'Budget',
      action: 'Open',
      onAction: open,
      Padding(
        padding: screenPad,
        child: SurfaceCard(
          onTap: open,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  GestureDetector(
                    key: const Key('home_spent_why'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => showWhySpent(context, b.spent),
                    child: Text(
                      money(b.spent),
                      style: PulseTheme.amount(c.textPrimary, size: 24),
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Text(
                      // "AED" and the number stay on one line.
                      'of ${money(b.planned).replaceFirst(' ', '\u00A0')}',
                      style: context.tt.bodyMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.md),
              Meter(value: b.progress, color: tone, height: 6),
              const SizedBox(height: Space.sm),
              Text(
                '$left · ${counted(b.daysLeft, 'day')} to go',
                style: context.tt.bodySmall!.copyWith(
                  color: over ? c.negative : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- Upcoming bills and due dates ----

class _UpcomingTile extends ConsumerWidget {
  const _UpcomingTile({required this.compact});
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final cards = ref.watch(myCardsProvider).value;
    if (cards == null) return const SizedBox.shrink();
    final dues = [
      for (final k in cards)
        if (k.billState != BillState.paid && k.hasDueDate) dueInfo(k),
    ]..sort((a, b) => a.daysLeft.compareTo(b.daysLeft));
    if (dues.isEmpty) return const SizedBox.shrink();
    if (compact) {
      final d = dues.first;
      final when = d.overdue
          ? 'overdue'
          : (d.daysLeft == 0 ? 'today' : 'in ${counted(d.daysLeft, 'day')}');
      return _compactRow(
        context,
        title: 'Next payment',
        subtitle: '${d.card.name} · due $when',
        subtitleColor: d.urgent ? c.warning : null,
        trailing: Text(
          d.billKnown ? Money.aed(d.totalDue, decimals: false) : 'Not in yet',
          style: d.billKnown ? _num(context) : context.tt.bodySmall,
        ),
        onTap: () => context.go(Routes.cards),
      );
    }
    // The same rows as Card by card: what is due beside what the card earns.
    return CardGlanceSection(
      key: const Key('home_card_payments'),
      cards: [for (final d in dues) d.card],
      title: 'Card payments',
      showTotals: false,
      limit: 3,
      action: dues.length > 3 ? 'All cards' : null,
      onAction: () => context.go(Routes.cards),
      onOpen: (_) => context.go(Routes.cards),
    );
  }
}

// ---- Card rewards ----

class _RewardsTile extends ConsumerWidget {
  const _RewardsTile({required this.compact});
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(cardValueProvider).value;
    if (r == null || r.isEmpty) return const SizedBox.shrink();
    final total =
        r.ranking.fold<int>(0, (a, x) => a + x.windowRewardsMinor) / 100;
    if (total <= 0) return const SizedBox.shrink();
    final best = [...r.ranking]
      ..sort((a, b) => b.windowRewardsMinor.compareTo(a.windowRewardsMinor));
    final sub = 'Estimated, last 90 days';
    void open() => context.go(Routes.cards);
    if (compact) {
      return _compactRow(
        context,
        title: 'Card rewards',
        subtitle: sub,
        trailing: Text(Money.aed(total, decimals: false), style: _num(context)),
        onTap: open,
      );
    }
    return _Section(
      'Card rewards',
      RowGroup(
        children: [
          ListRow(
            title: Money.aed(total, decimals: false),
            titleStyle: PulseTheme.amount(context.pc.textPrimary, size: 24),
            subtitle: '$sub · tap to see why',
            onTap: () => showWhyTreeSheet(
              context,
              (_) => whyRewards([
                for (final k in best) (k.title, k.windowRewardsMinor / 100),
              ], total: total),
            ),
            chevron: true,
          ),
          for (final k in best.take(2))
            if (k.windowRewardsMinor > 0)
              ListRow(
                dense: true,
                title: k.title,
                trailing: Text(
                  Money.aed(k.windowRewardsMinor / 100, decimals: false),
                  style: _num(context),
                ),
              ),
        ],
      ),
    );
  }
}

// ---- Net worth ----

class _NetWorthTile extends ConsumerWidget {
  const _NetWorthTile({required this.compact});
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final nw = ref.watch(netWorthProvider).value;
    if (nw == null) return const SizedBox.shrink();
    final line = netWorthChangeLine(nw);
    final change = line.text;
    final tone = switch (line.tone) {
      0 => c.textSecondary,
      > 0 => c.positive,
      _ => c.negative,
    };
    void open() => context.go(Routes.wealth);
    if (compact) {
      return _compactRow(
        context,
        title: 'Total worth',
        subtitle: change,
        subtitleColor: tone,
        trailing: Text(
          Money.fmt(nw.total, nw.currency, decimals: false),
          style: _num(context),
        ),
        onTap: open,
      );
    }
    return _Section(
      'Total worth',
      action: 'Open',
      onAction: open,
      Padding(
        padding: screenPad,
        child: SurfaceCard(
          onTap: open,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                key: const Key('home_networth_why'),
                behavior: HitTestBehavior.opaque,
                onTap: () => showNetWorthWhy(context),
                child: Text(
                  Money.fmt(nw.total, nw.currency, decimals: false),
                  style: PulseTheme.amount(c.textPrimary, size: 28),
                ),
              ),
              const SizedBox(height: 2),
              Text(change, style: context.tt.bodySmall!.copyWith(color: tone)),
              if (nw.series.length > 1) ...[
                const SizedBox(height: Space.md),
                Sparkline(values: nw.series, height: 48),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ---- Spend by category ----

class _CategoryTile extends ConsumerWidget {
  const _CategoryTile({required this.compact});
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = ref.watch(budgetProvider).value;
    if (b == null) return const SizedBox.shrink();
    final lines = [
      for (final l in b.lines)
        if (l.spent > 0) l,
    ]..sort((a, b) => b.spent.compareTo(a.spent));
    if (lines.isEmpty) return const SizedBox.shrink();
    final total = lines.fold<double>(0, (a, l) => a + l.spent);
    final hm = ref.watch(homeMoneyProvider);
    void open() => context.go(Routes.budget);
    if (compact) {
      final top = lines.first;
      return _compactRow(
        context,
        title: 'Biggest category',
        subtitle:
            '${top.category.label} · ${(top.spent / total * 100).round()}% of spend',
        trailing: Text(
          hm.fmt(top.spent, decimals: false),
          style: _num(context),
        ),
        onTap: open,
      );
    }
    return _Section(
      'Spend by category',
      action: 'Budget',
      onAction: open,
      RowGroup(
        indent: ListRow.leadingInset,
        children: [
          for (final l in lines.take(4))
            ListRow(
              leading: CategoryIcon.well(l.category),
              title: l.category.label,
              subtitle: '${(l.spent / total * 100).round()}% of spend',
              trailing: Text(
                hm.fmt(l.spent, decimals: false),
                style: _num(context),
              ),
              onTap: () => showWhySpent(context, l.spent, category: l.category),
            ),
        ],
      ),
    );
  }
}

/// "Where you spent most" under the budget; nothing until two merchants
/// have spending this month.
class _TopMerchantsTile extends ConsumerWidget {
  const _TopMerchantsTile();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = ref.watch(budgetProvider).value;
    if (b == null || !TopMerchantTiles.hasEnough(b.topMerchants)) {
      return const SizedBox.shrink();
    }
    return TopMerchantTiles(
      b.topMerchants,
      currency: ref.watch(homeCurrencyProvider).code,
    );
  }
}

// ---- Cash flow ----

class _CashFlowTile extends ConsumerWidget {
  const _CashFlowTile({required this.compact});
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final f = ref.watch(cashflowProvider).value;
    if (f == null || f.months.isEmpty) return const SizedBox.shrink();
    final hm = ref.watch(homeMoneyProvider);
    void open() => context.go(Routes.budget);
    if (compact) {
      return _compactRow(
        context,
        title: 'Cash flow',
        subtitle:
            'Expected at ${ref.watch(payCycleProvider).value?.isCalendar == false ? 'payday' : 'month end'}',
        trailing: Text(
          hm.fmt(f.projectedEndBalance, decimals: false),
          style: _num(context, f.projectedEndBalance < 0 ? c.negative : null),
        ),
        onTap: open,
      );
    }
    void why() => showWhyTreeSheet(context, (r) {
      final assets = r.watch(assetsProvider).value;
      final cards = r.watch(myCardsProvider).value;
      if (assets == null || cards == null) return null;
      final now = AppClock.now();
      final rate = hm.isAed ? 1.0 : hm.book.fxTo('AED', hm.code);
      double aedIn(double v) => rate == null ? v : v * rate;
      // The same horizon the number was computed to (the next payday), not
      // the calendar month: otherwise the card dues listed here do not add up
      // to the committed amount shown.
      final end = f.periodEnd ?? DateTime(now.year, now.month + 1, 0);
      return whyCashFlow(
        accounts: [
          for (final a in assets)
            if (a.id.startsWith('account:') && a.kind == AssetKind.cash)
              WhyRow(a.name, a.value, subtitle: a.note),
        ],
        dues: [
          for (final k in cards)
            if (k.totalDue > 0 &&
                k.hasDueDate &&
                !k.dueDate.isAfter(end) &&
                !dueInfo(k).overdue)
              WhyRow(
                k.name,
                // Card dues are kept in AED; cash flow counts them in the
                // home currency (#579, #583).
                aedIn(k.totalDue),
                subtitle:
                    '${k.billKnown ? 'Card payment' : 'Spent so far, bill not in yet'}'
                    ', due ${DateFormat('d MMM').format(k.dueDate)}',
              ),
        ],
        cashNow: f.balanceNow,
        committed: f.committed,
        projectedEnd: f.projectedEndBalance,
        unit: hm.code,
      );
    });
    return _Section(
      'Cash flow',
      RowGroup(
        children: [
          ListRow(
            title: 'Cash today',
            trailing: Text(
              hm.fmt(f.balanceNow, decimals: false),
              style: _num(context),
            ),
            onTap: why,
          ),
          ListRow(
            title: 'Still to go out',
            subtitle: 'Bills and card dues',
            trailing: Text(
              hm.fmt(f.committed, decimals: false),
              style: _num(context),
            ),
            onTap: why,
          ),
          ListRow(
            title:
                'Expected at ${ref.watch(payCycleProvider).value?.isCalendar == false ? 'payday' : 'month end'}',
            titleStyle: context.tt.titleMedium,
            trailing: Text(
              hm.fmt(f.projectedEndBalance, decimals: false),
              style: _num(
                context,
                f.projectedEndBalance < 0 ? c.negative : null,
              ),
            ),
            onTap: why,
          ),
        ],
      ),
    );
  }
}

// ---- Savings rate ----

class _SavingsTile extends ConsumerWidget {
  const _SavingsTile({required this.compact});
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final f = ref.watch(cashflowProvider).value;
    if (f == null || f.months.isEmpty) return const SizedBox.shrink();
    // The last month is the current, part-finished one; prefer the last full
    // month when there is one, otherwise show what we have.
    final m = f.months.length > 1
        ? f.months[f.months.length - 2]
        : f.months.last;
    if (m.income <= 0) return const SizedBox.shrink();
    final pct = (m.savingsRate * 100).round();
    final tone = pct >= 20
        ? c.positive
        : (pct >= 0 ? c.textPrimary : c.negative);
    final sub =
        '${m.label} · saved ${ref.watch(homeMoneyProvider).fmt(m.saved, decimals: false)}';
    if (compact) {
      return _compactRow(
        context,
        title: 'Savings rate',
        subtitle: sub,
        trailing: Text('$pct%', style: _num(context, tone)),
      );
    }
    return _Section(
      'Savings rate',
      Padding(
        padding: screenPad,
        child: SurfaceCard(
          child: Row(
            children: [
              ProgressRing(
                progress: (m.savingsRate).clamp(0, 1).toDouble(),
                size: 56,
                stroke: 5,
                color: tone,
              ),
              const SizedBox(width: Space.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$pct%', style: PulseTheme.amount(tone, size: 28)),
                    Text(
                      'of income kept in ${m.label}',
                      style: context.tt.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- Split balances ----

class _SplitsTile extends ConsumerWidget {
  const _SplitsTile({required this.compact});
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final groups = ref.watch(splitGroupsProvider).value;
    if (groups == null) return const SizedBox.shrink();
    // Each group is kept in its own currency (#632); the totals read in the
    // home currency (#583), each balance converted at the cached rate.
    final hm = ref.watch(homeMoneyProvider);
    final toHome = toHomeWith(hm);
    final (owed, owe) = myTotals(groups, toHome: toHome);
    final net = owed - owe;
    final settled = net.abs() < 0.01;
    void open() => context.go(Routes.splits);
    if (compact) {
      return _compactRow(
        context,
        title: 'Splits',
        subtitle: settled
            ? 'All settled'
            : (net > 0 ? 'You are owed' : 'You owe'),
        trailing: Text(
          hm.fmt(net.abs(), decimals: false),
          style: _num(
            context,
            settled ? c.textSecondary : (net > 0 ? c.positive : null),
          ),
        ),
        onTap: open,
      );
    }
    void why() => showWhyTreeSheet(
      context,
      (r) => whySplits(
        r.watch(splitGroupsProvider).value ?? groups,
        toHome: toHome,
        unit: hm.code,
      ),
    );
    return _Section(
      'Splits',
      RowGroup(
        children: [
          ListRow(
            title: 'You are owed',
            trailing: Text(
              hm.fmt(owed, decimals: false),
              style: _num(context, owed > 0 ? c.positive : c.textSecondary),
            ),
            onTap: why,
          ),
          ListRow(
            title: 'You owe',
            trailing: Text(
              hm.fmt(owe, decimals: false),
              style: _num(context, owe > 0 ? null : c.textSecondary),
            ),
            onTap: why,
          ),
        ],
      ),
    );
  }
}

// ---- Recent captures ----

class _RecentTile extends ConsumerWidget {
  const _RecentTile({required this.compact});
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tx = ref.watch(transactionsProvider);
    return tx.when(
      loading: () => const SkeletonList(rows: 4, height: 52),
      error: (e, _) => Padding(
        padding: screenPad,
        child: Text('Activity unavailable', style: context.tt.bodyMedium),
      ),
      data: (list) => _Section(
        'Recent',
        action: 'See all',
        onAction: () => context.push(Routes.activity),
        RowGroup(
          indent: ListRow.leadingInset,
          children: [
            for (final t in list.take(compact ? 2 : 3))
              TxTile(
                t,
                onTap: () => showPulseSheet<void>(
                  context,
                  builder: (_) => TxDetailSheet(tx: t),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---- Goals ----

/// Goals on Home. Quiet when there are none; otherwise what is set aside this
/// month and whether anything has slipped.
class _GoalsTile extends ConsumerWidget {
  const _GoalsTile({required this.compact});
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(goalsProvider).value;
    if (list == null || list.isEmpty) return const SizedBox.shrink();
    final c = context.pc;
    final sum = goalSummary(list);
    void open() => context.push(Routes.goals);
    final line = sum.active == 0
        ? 'All reached'
        : '${sum.active} ${sum.active == 1 ? 'goal' : 'goals'}'
              '${sum.behind > 0 ? ' · ${sum.behind} a little behind' : ' · on track'}';
    if (compact) {
      return _compactRow(
        context,
        title: 'Goals',
        subtitle: line,
        subtitleColor: sum.behind > 0 ? c.warning : null,
        trailing: Text(aedMinor(sum.reservedMinor), style: _num(context)),
        onTap: open,
      );
    }
    final active = list.where((g) => !g.state.done).toList();
    return _Section(
      'Goals',
      action: 'See all',
      onAction: open,
      RowGroup(
        indent: ListRow.leadingInset,
        children: [
          for (final g in (active.isEmpty ? list : active).take(3)) GoalRow(g),
          if (mostBehindGoal(active) case (final g, final gap))
            ListRow(
              key: const Key('home_goal_catch_up'),
              dense: true,
              title:
                  '${g.isPaydown ? 'Pay' : 'Put in'} ${aedMinor(gap)} to catch up',
              titleStyle: TextStyle(
                color: c.accent,
                fontWeight: FontWeight.w600,
              ),
              subtitle: 'on ${g.record.name}',
              chevron: true,
              onTap: () => showPulseSheet<void>(
                context,
                builder: (_) => ContributionSheet(goal: g, initialMinor: gap),
              ),
            ),
          ListRow(
            dense: true,
            title: 'Set aside this month',
            subtitle: line,
            trailing: Text(aedMinor(sum.reservedMinor), style: _num(context)),
            onTap: open,
          ),
        ],
      ),
    );
  }
}
