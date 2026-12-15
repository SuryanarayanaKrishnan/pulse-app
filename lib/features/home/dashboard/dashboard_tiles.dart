import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/router.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/text_scale.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/card_util.dart';
import '../../../data/insights.dart' show SafeToSpend;
import '../../../data/models.dart';
import '../../../core/utils/app_clock.dart';
import '../../../data/providers.dart';
import '../../../data/splits_util.dart';
import '../../cards/card_glance_section.dart';
import '../../transactions/tx_detail_sheet.dart';
import '../../transactions/tx_tile.dart';
import '../../tour/tab_tip.dart';
import '../../tour/tour_progress.dart';
import '../../goals/contribution_sheet.dart';
import '../../goals/goal_widgets.dart';
import '../../../data/goal_models.dart' show GoalView;
import '../../../data/goal_path.dart' show goalPath;
import '../../goals/goals_screen.dart';
import '../../budgets/overrun_section.dart';
import '../../cards/best_moves_strip.dart';
import '../../cards/cap_watch_card.dart';
import '../../net_worth/wealth_screen.dart' show showNetWorthWhy;
import '../../why/why_sheet.dart';
import '../../../data/why_number.dart';
import '../home_extras.dart';
import '../home_sheets.dart';
import '../home_band.dart';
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
    return s.when(
      loading: () => const Padding(
        padding: screenPad,
        child: Skeleton(height: 120, radius: Radii.md),
      ),
      error: (e, _) => Padding(
        padding: screenPad,
        child: Text('Safe to spend unavailable', style: context.tt.bodyMedium),
      ),
      data: (v) {
        final none = v.available <= 0;
        void open() =>
            showPulseSheet<void>(context, builder: (_) => SafeToSpendSheet(v));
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
                            Money.aed(v.today, decimals: false),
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

/// How much of today's allowance is already used, 0..1. [remainingToday] is
/// what is still safe to spend today, so the day's allowance is the two
/// together; a day with nothing spent and nothing left reads as full.
double todayPace({required double spentToday, required double remainingToday}) {
  final allowance = spentToday + remainingToday;
  if (allowance <= 0) return spentToday > 0 ? 1 : 0;
  return (spentToday / allowance).clamp(0.0, 1.0).toDouble();
}

/// Home's one dominant number. Safe to spend sits on the only tinted surface
/// on the screen, with today's pace under it, so the daily question — "can I
/// spend this?" — is answered before anything else competes for attention.
/// Everything that used to queue as small print under the number (what comes
/// off, when later bills land, how it is worked out) stays, inside the hero,
/// in that order.
class _SafeHero extends ConsumerWidget {
  const _SafeHero(this.v, {required this.onTap});
  final SafeToSpend v;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final none = v.available <= 0;
    final budget = ref.watch(budgetProvider).value;
    final spent = budget?.spentToday ?? 0;
    final pace = todayPace(spentToday: spent, remainingToday: v.today);
    // When nothing comes off, the caption says so itself instead of the
    // hero repeating it as a second sentence in the footer.
    final nothing = nothingPromised(v);
    final caption = none
        ? 'Bills, card dues and goals take what is left until '
              '${v.nextPayday == null ? 'month end' : 'payday'}'
        : nothing
        ? '${Money.aed(v.available, decimals: false)} free '
              '${v.nextPayday == null ? 'for the next ${v.daysLeft} days' : 'until payday on ${DateFormat('d MMM').format(v.nextPayday!)}'}'
              ' — nothing comes off before '
              '${v.nextPayday == null ? 'month end' : 'payday'}.'
        : '${Money.aed(v.available, decimals: false)} free '
              '${v.nextPayday == null ? 'for the next ${v.daysLeft} days' : 'until payday on ${DateFormat('d MMM').format(v.nextPayday!)} (${v.daysLeft} ${v.daysLeft == 1 ? 'day' : 'days'})'}'
              ', after bills, card dues and goals';
    // On the Home band the hero is the band: no card of its own, the
    // number larger, the label and lines in the band's own white.
    final band = HomeBandScope.of(context);
    if (band) {
      return _EditorialHero(
        v,
        caption: caption,
        budget: budget,
        spent: spent,
        pace: pace,
        none: none,
        nothing: nothing,
        onTap: onTap,
      );
    }
    return Padding(
      padding: band
          ? EdgeInsets.zero
          : const EdgeInsets.fromLTRB(Space.gutter, Space.sm, Space.gutter, 0),
      child: SurfaceCard(
        key: const Key('safe_hero'),
        color: band
            ? const Color(0x00000000)
            : c.accent.withValues(alpha: c.isDark ? 0.16 : 0.07),
        borderColor: band
            ? null
            : c.accent.withValues(alpha: c.isDark ? 0.35 : 0.18),
        padding: band
            ? const EdgeInsets.fromLTRB(
                Space.gutter,
                Space.xs,
                Space.gutter,
                Space.md,
              )
            : const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.md),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Safe pace per day',
              style: context.tt.titleSmall?.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: Space.xs),
            Semantics(
              button: true,
              hint: 'Shows the payments behind this number',
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: band
                    ? _BandAmount(
                        v.today,
                        color: none ? c.warning : c.textPrimary,
                      )
                    : AmountText(
                        v.today,
                        size: 42,
                        weight: FontWeight.w700,
                        color: none ? c.warning : c.ink,
                      ),
              ),
            ),
            const SizedBox(height: Space.sm),
            Text(
              caption,
              key: nothing && !none ? const Key('hero_nothing_promised') : null,
              style: context.tt.bodyMedium?.copyWith(color: c.textSecondary),
            ),
            if (budget != null) ...[
              const SizedBox(height: Space.md),
              Meter(
                key: const Key('hero_today_pace'),
                value: pace,
                color: none || pace >= 1 ? c.warning : c.accent,
                height: band ? 4 : 6,
              ),
              const SizedBox(height: Space.sm),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      spentTodayLine(budget) ??
                          'Nothing spent yet today — the full amount is yours.',
                      key: const Key('hero_spent_today'),
                      style: context.tt.bodySmall?.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                  ),
                  if (spent > 0) ...[
                    const SizedBox(width: Space.sm),
                    Text(
                      '${(pace * 100).round()}% used',
                      style: context.tt.bodySmall?.copyWith(
                        color: c.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ],
            const SizedBox(height: Space.md),
            Divider(height: 1, color: c.border),
            const SizedBox(height: Space.sm),
            _HeroFooter(v, nothingInCaption: nothing && !none),
            Semantics(
              button: true,
              child: GestureDetector(
                key: const Key('hero_how'),
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 36),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          'How is this worked out',
                          style: context.tt.labelLarge!.copyWith(
                            color: c.accent,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: c.accent,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Home's lead number, editorial: the figure set very large on the page
/// itself, today's pace as a thin ring beside it in a pool of soft light,
/// and everything else in quiet type below, separated by whitespace and one
/// hairline rather than boxes.
class _EditorialHero extends StatelessWidget {
  const _EditorialHero(
    this.v, {
    required this.caption,
    required this.budget,
    required this.spent,
    required this.pace,
    required this.none,
    required this.nothing,
    required this.onTap,
  });
  final SafeToSpend v;
  final String caption;
  final BudgetOverview? budget;
  final double spent;
  final double pace;
  final bool none;
  final bool nothing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final ringColor = none || pace >= 1 ? c.warning : c.accent;
    return Padding(
      key: const Key('safe_hero'),
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.lg,
        Space.gutter,
        0,
      ),
      // The whole hero opens the sheet, as the card used to.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                // A short stroke of the accent, the page's one flourish.
                Container(
                  width: 18,
                  height: 3,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(2),
                    gradient: LinearGradient(
                      colors: [c.accent, c.accent.withValues(alpha: 0.35)],
                    ),
                  ),
                ),
                const SizedBox(width: Space.sm),
                Flexible(
                  child: Text(
                    'Safe pace per day',
                    style: context.tt.titleSmall?.copyWith(
                      color: c.textSecondary,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.xs),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Semantics(
                    button: true,
                    hint: 'Shows the payments behind this number',
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: _BandAmount(
                        v.today,
                        color: none ? c.warning : c.ink,
                      ),
                    ),
                  ),
                ),
                if (budget != null) ...[
                  const SizedBox(width: Space.md),
                  _PaceRing(
                    key: const Key('hero_today_pace'),
                    value: pace,
                    color: ringColor,
                    label: spent > 0 ? '${(pace * 100).round()}% used' : null,
                  ),
                ],
              ],
            ),
            const SizedBox(height: Space.sm),
            Text(
              caption,
              key: nothing && !none ? const Key('hero_nothing_promised') : null,
              style: context.tt.bodyLarge?.copyWith(color: c.textPrimary),
            ),
            if (budget != null) ...[
              const SizedBox(height: Space.sm),
              Text(
                spentTodayLine(budget!) ??
                    'Nothing spent yet today — the full amount is yours.',
                key: const Key('hero_spent_today'),
                style: context.tt.bodySmall?.copyWith(color: c.textSecondary),
              ),
            ],
            const SizedBox(height: Space.lg),
            Divider(height: 1, color: c.border),
            const SizedBox(height: Space.md),
            _HeroFooter(v, nothingInCaption: nothing && !none),
            Semantics(
              button: true,
              child: GestureDetector(
                key: const Key('hero_how'),
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 40),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          'How is this worked out',
                          style: context.tt.labelLarge!.copyWith(
                            color: c.accent,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: c.accent,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Today's pace as a thin ring that draws itself in once, with how much of
/// today is used in its centre. Reduced motion shows it already drawn.
class _PaceRing extends StatelessWidget {
  const _PaceRing({
    super.key,
    required this.value,
    required this.color,
    this.label,
  });
  final double value;
  final Color color;
  final String? label;

  static const size = 84.0;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final still = MediaQuery.disableAnimationsOf(context);
    final v = value.clamp(0.0, 1.0).toDouble();
    return Semantics(
      label: 'Today',
      value: '${(v * 100).round()}% used',
      child: SizedBox.square(
        dimension: size,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: still ? v : 0, end: v),
          duration: still ? Duration.zero : const Duration(milliseconds: 1100),
          curve: Curves.easeOutCubic,
          builder: (context, x, child) => CustomPaint(
            painter: _PaceRingPainter(value: x, color: color, track: c.border),
            child: child,
          ),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: ExcludeSemantics(child: _ringLabel(context, c)),
            ),
          ),
        ),
      ),
    );
  }
}

extension on _PaceRing {
  /// "52%" large over a small "used": one string, so it reads as one
  /// phrase, broken at the space by the ring's narrow centre.
  Widget _ringLabel(BuildContext context, PulseColors c) {
    final l = label;
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.0);
    if (l == null) {
      return Text(
        'Today',
        textScaler: scaler,
        style: context.tt.labelMedium?.copyWith(color: c.textSecondary),
      );
    }
    final cut = l.indexOf(' ');
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: l.substring(0, cut),
            style: PulseTheme.amount(c.ink, size: 20, weight: FontWeight.w600),
          ),
          TextSpan(
            text: l.substring(cut),
            style: context.tt.labelSmall?.copyWith(
              color: c.textSecondary,
              height: 1.3,
            ),
          ),
        ],
      ),
      textAlign: TextAlign.center,
      maxLines: 2,
      textScaler: scaler,
    );
  }
}

class _PaceRingPainter extends CustomPainter {
  _PaceRingPainter({
    required this.value,
    required this.color,
    required this.track,
  });
  final double value;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 5.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = track,
    );
    if (value <= 0) return;
    final sweep = value * math.pi * 2;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          startAngle: 0,
          endAngle: math.pi * 2,
          transform: const GradientRotation(-math.pi / 2),
          colors: [color.withValues(alpha: 0.45), color],
          stops: [0, value.clamp(0.01, 1.0)],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_PaceRingPainter old) =>
      old.value != value || old.color != color || old.track != track;
}

/// The lead figure: very large with tabular digits, "AED" smaller on the
/// same baseline. It counts up to its value when Home opens and glides to a
/// new value when the money changes; with reduced motion it simply shows it.
class _BandAmount extends StatelessWidget {
  const _BandAmount(this.value, {required this.color});
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final text = Money.aed(value, decimals: false);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: still ? value : 0, end: value),
      duration: still ? Duration.zero : const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, x, _) {
        final shown = Money.aed(x.roundToDouble(), decimals: false);
        final cut = shown.indexOf(' ');
        final currency = cut < 0 ? '' : shown.substring(0, cut);
        final figure = cut < 0 ? shown : shown.substring(cut + 1);
        final big = PulseTheme.amount(color, size: 68, weight: FontWeight.w600)
            .copyWith(
              letterSpacing: -2.2,
              fontFeatures: const [FontFeature.tabularFigures()],
            );
        final small = PulseTheme.amount(
          color.withValues(alpha: color.a * 0.6),
          size: 20,
          weight: FontWeight.w500,
        );
        return Text.rich(
          TextSpan(
            children: [
              if (currency.isNotEmpty)
                TextSpan(text: '$currency ', style: small),
              TextSpan(text: figure, style: big),
            ],
          ),
          key: const Key('hero_band_amount'),
          maxLines: 1,
          semanticsLabel: text,
          textScaler: MediaQuery.textScalerOf(context)
              .clamp(maxScaleFactor: 1.15),
        );
      },
    );
  }
}

/// Three grey "AED 0" figures say nothing; one sentence says the same.
bool nothingPromised(SafeToSpend v) =>
    v.bills <= 0 && v.cardDues <= 0 && v.goals <= 0;

/// Shows that the number already reacts to today's spending: "Spent today:
/// AED 80 across 3 payments, already taken off." Null when nothing was spent.
String? spentTodayLine(BudgetOverview? b) {
  if (b == null || b.spentToday <= 0) return null;
  final n = b.paymentsToday;
  final across = n > 1 ? ' across $n payments' : '';
  return 'Spent today: ${Money.aed(b.spentToday, decimals: false)}$across, '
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
  final total = later
      .where((d) => d.card.dueDate == later.first.card.dueDate)
      .fold<double>(0, (a, d) => a + d.totalDue);
  return 'Card bills of ${Money.aed(total, decimals: false)} fall on '
      '${DateFormat('d MMM').format(later.first.card.dueDate)}, after this period.';
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value);
  final String label;
  final double value;
  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final amount = Text(
      Money.aed(value, decimals: false),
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
            amount,
          ],
        ),
      ),
    );
  }
}

/// Bills, card dues and goals under the hero number, and, when card dues are
/// zero only because the bills fall after this period, when they land.
class _HeroFooter extends ConsumerWidget {
  const _HeroFooter(this.v, {this.nothingInCaption = false});
  final SafeToSpend v;

  /// The hero caption already said nothing comes off; do not repeat it.
  final bool nothingInCaption;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final note = v.cardDues > 0 ? null : _laterDue(ref, v.daysLeft);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (nothingPromised(v) && nothingInCaption)
          const SizedBox.shrink()
        else if (nothingPromised(v))
          Text(
            'No bills, card dues or goals come off before '
            '${v.nextPayday == null ? 'month end' : 'payday'}.',
            key: const Key('hero_nothing_promised'),
            style: context.tt.bodySmall?.copyWith(
              color: context.pc.textSecondary,
            ),
          )
        else if (context.largeText)
          Column(
            key: const Key('hero_figures_stacked'),
            children: [
              _Figure('Bills', v.bills),
              _Figure('Card dues', v.cardDues),
              _Figure('Goals', v.goals),
            ],
          )
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Figure('Bills', v.bills),
              _Figure('Card dues', v.cardDues),
              _Figure('Goals', v.goals),
            ],
          ),
        if (note != null) ...[
          const SizedBox(height: Space.sm),
          Text(
            note,
            key: const Key('hero_later_dues'),
            style: context.tt.bodySmall?.copyWith(
              color: context.pc.textSecondary,
            ),
          ),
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
    if (b == null || b.planned <= 0) return const SizedBox.shrink();
    final over = b.spent > b.planned;
    final tone = over ? c.negative : (b.progress > 0.85 ? c.warning : c.accent);
    final left = over
        ? '${Money.aed(b.spent - b.planned, decimals: false)} over'
        : '${Money.aed(b.remaining, decimals: false)} left';
    void open() => context.go(Routes.budget);
    if (compact) {
      return _compactRow(
        context,
        title: 'Budget',
        subtitle: '$left · ${b.daysLeft} days to go',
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
                      Money.aed(b.spent, decimals: false),
                      style: PulseTheme.amount(c.textPrimary, size: 24),
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Text(
                      'of ${Money.aed(b.planned, decimals: false)}',
                      style: context.tt.bodyMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.md),
              Meter(value: b.progress, color: tone, height: 6),
              const SizedBox(height: Space.sm),
              Text(
                '$left · ${b.daysLeft} days to go',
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
        if (k.totalDue > 0 && k.hasDueDate) dueInfo(k),
    ]..sort((a, b) => a.daysLeft.compareTo(b.daysLeft));
    if (dues.isEmpty) return const SizedBox.shrink();
    if (compact) {
      final d = dues.first;
      final when = d.overdue
          ? 'overdue'
          : (d.daysLeft == 0 ? 'today' : 'in ${d.daysLeft} days');
      return _compactRow(
        context,
        title: 'Next payment',
        subtitle: '${d.card.name} · due $when',
        subtitleColor: d.urgent ? c.warning : null,
        trailing: Text(
          Money.aed(d.totalDue, decimals: false),
          style: _num(context),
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
    final change =
        '${nw.changePct >= 0 ? '+' : ''}${nw.changePct.toStringAsFixed(1)}% this month';
    final tone = nw.changePct >= 0 ? c.positive : c.negative;
    void open() => context.go(Routes.wealth);
    if (compact) {
      return _compactRow(
        context,
        title: 'Total worth',
        subtitle: change,
        subtitleColor: tone,
        trailing: Text(
          Money.aed(nw.total, decimals: false),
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
                  Money.aed(nw.total, decimals: false),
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
    void open() => context.go(Routes.budget);
    if (compact) {
      final top = lines.first;
      return _compactRow(
        context,
        title: 'Biggest category',
        subtitle:
            '${top.category.label} · ${(top.spent / total * 100).round()}% of spend',
        trailing: Text(
          Money.aed(top.spent, decimals: false),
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
                Money.aed(l.spent, decimals: false),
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
    return TopMerchantTiles(b.topMerchants);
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
    void open() => context.go(Routes.budget);
    if (compact) {
      return _compactRow(
        context,
        title: 'Cash flow',
        subtitle:
            'Expected at ${ref.watch(payCycleProvider).value?.isCalendar == false ? 'payday' : 'month end'}',
        trailing: Text(
          Money.aed(f.projectedEndBalance, decimals: false),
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
                k.totalDue,
                subtitle:
                    'Card payment, due ${DateFormat('d MMM').format(k.dueDate)}',
              ),
        ],
        cashNow: f.balanceNow,
        committed: f.committed,
        projectedEnd: f.projectedEndBalance,
      );
    });
    return _Section(
      'Cash flow',
      RowGroup(
        children: [
          ListRow(
            title: 'Cash today',
            trailing: Text(
              Money.aed(f.balanceNow, decimals: false),
              style: _num(context),
            ),
            onTap: why,
          ),
          ListRow(
            title: 'Still to go out',
            subtitle: 'Bills and card dues',
            trailing: Text(
              Money.aed(f.committed, decimals: false),
              style: _num(context),
            ),
            onTap: why,
          ),
          ListRow(
            title:
                'Expected at ${ref.watch(payCycleProvider).value?.isCalendar == false ? 'payday' : 'month end'}',
            titleStyle: context.tt.titleMedium,
            trailing: Text(
              Money.aed(f.projectedEndBalance, decimals: false),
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
    final sub = '${m.label} · saved ${Money.aed(m.saved, decimals: false)}';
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
    final (owed, owe) = myTotals(groups);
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
          Money.aed(net.abs(), decimals: false),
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
      (r) => whySplits(r.watch(splitGroupsProvider).value ?? groups),
    );
    return _Section(
      'Splits',
      RowGroup(
        children: [
          ListRow(
            title: 'You are owed',
            trailing: Text(
              Money.aed(owed, decimals: false),
              style: _num(context, owed > 0 ? c.positive : c.textSecondary),
            ),
            onTap: why,
          ),
          ListRow(
            title: 'You owe',
            trailing: Text(
              Money.aed(owe, decimals: false),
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

/// The goal furthest behind its plan that money can still fix from Home:
/// active, not paused and not tracking a linked account.
(GoalView, int)? _mostBehind(List<GoalView> active) {
  (GoalView, int)? best;
  for (final g in active) {
    if (g.record.paused || g.linked) continue;
    final gap = goalPath(g)?.catchUpMinor ?? 0;
    if (gap > 0 && (best == null || gap > best.$2)) best = (g, gap);
  }
  return best;
}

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
          if (_mostBehind(active) case (final g, final gap))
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
