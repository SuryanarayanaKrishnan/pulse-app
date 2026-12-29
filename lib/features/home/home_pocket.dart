import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/router/router.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/app_clock.dart';
import '../../core/utils/money.dart';
import '../../core/utils/text_scale.dart';
import '../../core/widgets/widgets.dart';
import '../../data/goal_models.dart' show GoalView;
import '../../data/goal_path.dart' show goalPath;
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/recurring_providers.dart' show subRadarProvider;
import '../assistant/assistant_sheet.dart' show showAssistant;
import '../cards/card_widgets.dart' show showWhichCard;
import '../demo/demo_mode.dart';
import '../goals/contribution_sheet.dart';
import '../goals/goal_widgets.dart' show homeMinor;
import '../transactions/tx_detail_sheet.dart';
import '../transactions/tx_tile.dart';
import '../../data/home_currency_providers.dart';

/// The rounded "pocket" Home's hero card sits in: the forest card on top,
/// and under it, on the light card surface, the small print that belongs
/// to the number. One rounded unit with a side margin, never a full-width
/// slab.
class HomePocket extends StatelessWidget {
  const HomePocket({super.key, required this.card, required this.child});

  /// The forest-green card with the number.
  final Widget card;

  /// What sits in the pocket under it.
  final Widget child;

  static const radius = 28.0;
  static const margin = 16.0;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Padding(
      padding: const EdgeInsets.fromLTRB(margin, 0, margin, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(radius),
          boxShadow: c.isDark
              ? null
              : [
                  BoxShadow(
                    color: c.band.withValues(alpha: 0.07),
                    blurRadius: 20,
                    offset: const Offset(0, 6),
                  ),
                ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            card,
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.gutter,
                Space.md,
                Space.md,
                Space.md,
              ),
              child: child,
            ),
          ],
        ),
      ),
    );
  }
}

/// Ask Pulse, in plain sight on Home (#498): its own full-width row on a
/// soft green tint, with the AI sparkle and one line on what it is for,
/// right under Review and above the Add / Which card chips. Free users
/// get a few questions first, exactly as from the floating button (#730).
class HomeAskPulse extends StatelessWidget {
  const HomeAskPulse({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Semantics(
      button: true,
      label: 'Ask Pulse. Ask anything about your money',
      excludeSemantics: true,
      child: Pressable(
        key: const Key('home_ask_pulse'),
        onTap: () {
          Haptics.tap();
          showAssistant(context);
        },
        scale: 0.98,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.fromLTRB(
            Space.md,
            Space.sm + 2,
            Space.sm,
            Space.sm + 2,
          ),
          decoration: BoxDecoration(
            color: c.accent.withValues(alpha: c.isDark ? 0.16 : 0.09),
            borderRadius: BorderRadius.circular(Radii.lg),
            border: Border.all(
              color: c.accent.withValues(alpha: c.isDark ? 0.30 : 0.22),
            ),
          ),
          // Like a Pill, the row's words grow to 2x at most, so at the
          // largest text sizes it stays one compact row of the pocket.
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 2,
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.accent,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.auto_awesome_rounded,
                    size: 19,
                    color: c.onAccent,
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Ask Pulse',
                        style: context.tt.titleSmall?.copyWith(
                          color: c.ink,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        'Ask anything about your money',
                        style: context.tt.bodySmall?.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, size: 22, color: c.accent),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Quick actions under the hero, each one Pulse already has: Ask Pulse in
/// its own row ([HomeAskPulse]), then two chips to add a payment by hand and
/// see which card to use.
class HomeQuickChips extends ConsumerWidget {
  const HomeQuickChips({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void add() {
      Haptics.tap();
      if (demoTakesOver(context, DemoAction.addPayment)) return;
      showPulseSheet<void>(context, builder: (_) => const AddManualTxSheet());
    }

    final chips = [
      _Chip(
        key: const Key('home_chip_add'),
        icon: Icons.add_rounded,
        label: 'Add',
        onTap: add,
      ),
      _Chip(
        key: const Key('home_chip_which_card'),
        icon: Icons.bolt_rounded,
        label: 'Which card',
        onTap: () {
          Haptics.tap();
          showWhichCard(context, ref);
        },
      ),
    ];
    return Padding(
      key: const Key('home_quick_chips'),
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.md,
        Space.gutter,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const HomeAskPulse(),
          const SizedBox(height: Space.sm),
          if (context.largeText)
            Wrap(spacing: Space.sm, runSpacing: Space.sm, children: chips)
          else
            Row(
              children: [
                for (var i = 0; i < chips.length; i++) ...[
                  if (i > 0) const SizedBox(width: Space.sm),
                  Expanded(child: chips[i]),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        scale: 0.96,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(Radii.pill),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 18, color: c.accent),
                const SizedBox(width: 6),
                Text(
                  label,
                  maxLines: 1,
                  style: context.tt.bodyMedium?.copyWith(
                    color: c.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What a "Next up" row stands for.
enum NextUpKind { cardBill, subscription, payday }

/// One dated thing that is coming: a card bill, a subscription renewal or
/// payday.
class NextUpItem {
  const NextUpItem({
    required this.on,
    required this.kind,
    required this.title,
    required this.subtitle,
    this.amount,
    this.currency = 'AED',
  });
  final CalDate on;
  final NextUpKind kind;
  final String title, subtitle;

  /// In [currency]; null when Pulse does not know it (payday with no salary
  /// typed in, a card bill that is not in yet).
  final double? amount;

  /// A card bill is in the card's billing currency (#581); a renewal and
  /// payday are in the home currency (#583).
  final String currency;
}

/// Card bills, subscription renewals and payday in date order, soonest
/// first, at most [limit]. Bills that fall on the same day are one row.
/// Only what Pulse already holds: nothing is estimated.
List<NextUpItem> nextUpItems({
  required List<CreditCard> cards,
  required List<
    ({String merchant, String cadence, int amountMinor, CalDate nextOn})
  >
  subscriptions,
  required CalDate today,
  CalDate? payday,
  double? salary,
  int limit = 3,
  int horizonDays = 45,
  String home = 'AED',
}) {
  final out = <NextUpItem>[];
  final byDay = <CalDate, List<CreditCard>>{};
  for (final k in cards) {
    if (k.billState == BillState.paid || !k.hasDueDate) continue;
    final d = CalDate(k.dueDate.year, k.dueDate.month, k.dueDate.day);
    (byDay[d] ??= []).add(k);
  }
  for (final e in byDay.entries) {
    final list = e.value;
    // Only bills that are in carry an amount; spending is not a bill.
    final known = list.where((k) => k.billKnown).toList();
    final waiting = list.length - known.length;
    final total = known.fold<double>(0, (a, k) => a + k.totalDue);
    final overdue = e.key < today;
    out.add(
      NextUpItem(
        on: e.key,
        kind: NextUpKind.cardBill,
        title: list.length == 1 ? list.first.name : 'Card bills',
        subtitle: [
          list.length == 1 ? 'Card bill' : '${list.length} cards',
          if (overdue) 'overdue',
          if (waiting > 0) known.isEmpty ? 'not in yet' : '$waiting not in yet',
        ].join(' · '),
        amount: known.isEmpty ? null : total,
      ),
    );
  }
  for (final s in subscriptions) {
    if (s.nextOn < today || s.nextOn.daysSince(today) > horizonDays) continue;
    out.add(
      NextUpItem(
        on: s.nextOn,
        kind: NextUpKind.subscription,
        title: s.merchant,
        subtitle: 'Renews · ${s.cadence}',
        amount: s.amountMinor / 100,
        currency: home,
      ),
    );
  }
  if (payday != null) {
    final d = payday;
    if (d >= today) {
      out.add(
        NextUpItem(
          on: d,
          kind: NextUpKind.payday,
          title: 'Payday',
          subtitle: 'Salary',
          amount: salary,
          currency: home,
        ),
      );
    }
  }
  out.sort((a, b) => a.on.compareTo(b.on));
  return out.take(limit).toList();
}

/// "Next up": card bills, subscriptions and payday on one dated timeline.
class NextUpCard extends ConsumerWidget {
  const NextUpCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final cards = ref.watch(myCardsProvider).value;
    if (cards == null) return const SizedBox.shrink();
    final radar = ref.watch(subRadarProvider).value;
    final v = ref.watch(safeToSpendProvider).value;
    final salary = ref.watch(manualSalaryProvider).value;
    final today = toDubaiDate(AppClock.now());
    final items = nextUpItems(
      cards: cards,
      subscriptions: [
        for (final i in radar?.items ?? const [])
          (
            merchant: i.merchant,
            cadence: i.cadence,
            amountMinor: i.amountMinor,
            nextOn: i.nextOn,
          ),
      ],
      today: today,
      payday: v?.nextPayday == null ? null : toDubaiDate(v!.nextPayday!),
      salary: salary == null ? null : salary.amountMinor / 100,
      home: ref.watch(homeCurrencyProvider).code,
    );
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      key: const Key('home_next_up'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _PocketHeader('Next up'),
        _WhiteCard(
          child: Column(
            children: [
              for (var i = 0; i < items.length; i++)
                _NextUpRow(
                  items[i],
                  today: today,
                  first: i == 0,
                  last: i == items.length - 1,
                  line: c.accent.withValues(alpha: c.isDark ? 0.3 : 0.22),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _NextUpRow extends StatelessWidget {
  const _NextUpRow(
    this.item, {
    required this.today,
    required this.first,
    required this.last,
    required this.line,
  });
  final NextUpItem item;
  final CalDate today;
  final bool first, last;
  final Color line;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final soon =
        item.kind != NextUpKind.payday && item.on.daysSince(today) <= 2;
    final dot = item.kind == NextUpKind.payday
        ? c.positive
        : soon
        ? c.warning
        : c.accent;
    final date = item.on.toUtcMidnight();
    final amount = item.amount;
    final payday = item.kind == NextUpKind.payday;
    void open() {
      Haptics.tap();
      switch (item.kind) {
        case NextUpKind.cardBill:
          context.go(Routes.cards);
        case NextUpKind.subscription:
          context.push(Routes.recurring);
        case NextUpKind.payday:
          context.go(Routes.budget);
      }
    }

    return Pressable(
      onTap: open,
      scale: 0.99,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 40,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '${date.day}',
                      style: PulseTheme.amount(c.textPrimary, size: 17),
                    ),
                    Text(
                      DateFormat('MMM').format(date).toUpperCase(),
                      style: context.tt.labelSmall?.copyWith(
                        color: c.textTertiary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 24,
                child: CustomPaint(
                  painter: _TimelinePainter(
                    line: line,
                    dot: dot,
                    up: !first,
                    down: !last,
                    surface: c.surface,
                  ),
                ),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                flex: 3,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.sm),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Larger text: two lines each, so "Cashback Card"
                      // and "Renews · monthly" are read, not cut to "…".
                      Text(
                        item.title,
                        maxLines: context.textScale > 1.05 ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.tt.bodyLarge?.copyWith(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        item.subtitle,
                        maxLines: context.textScale > 1.05 ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.tt.bodySmall?.copyWith(
                          color: soon ? c.warning : c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (amount != null) ...[
                const SizedBox(width: Space.sm),
                // A large amount at large text shrinks to fit instead of
                // pushing the row past the card.
                Flexible(
                  flex: 2,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${payday ? '+' : ''}${Money.fmt(amount, item.currency, decimals: false)}',
                        maxLines: 1,
                        style:
                            PulseTheme.amount(
                              payday ? c.positive : c.textPrimary,
                              size: 16,
                            ).copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TimelinePainter extends CustomPainter {
  _TimelinePainter({
    required this.line,
    required this.dot,
    required this.up,
    required this.down,
    required this.surface,
  });
  final Color line, dot, surface;
  final bool up, down;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final p = Paint()
      ..color = line
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    if (up) canvas.drawLine(Offset(cx, 0), Offset(cx, cy - 7), p);
    if (down) canvas.drawLine(Offset(cx, cy + 7), Offset(cx, size.height), p);
    canvas.drawCircle(Offset(cx, cy), 5, Paint()..color = dot);
    canvas.drawCircle(
      Offset(cx, cy),
      5,
      Paint()
        ..color = dot.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );
  }

  @override
  bool shouldRepaint(_TimelinePainter old) =>
      old.line != line || old.dot != dot || old.up != up || old.down != down;
}

/// The day's payments in one white card: today's when there are any,
/// otherwise the latest, three at most, with "See all".
class TodayCard extends ConsumerWidget {
  const TodayCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tx = ref.watch(transactionsProvider);
    return tx.when(
      loading: () => const SkeletonList(rows: 3, height: 52),
      error: (e, _) => Padding(
        padding: screenPad,
        child: Text('Activity unavailable', style: context.tt.bodyMedium),
      ),
      data: (list) {
        if (list.isEmpty) return const SizedBox.shrink();
        final today = toDubaiDate(AppClock.now());
        final todays = [
          for (final t in list)
            if (toDubaiDate(t.date) == today) t,
        ];
        final rows = (todays.isEmpty ? list : todays).take(3).toList();
        return Column(
          key: const Key('home_today_card'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PocketHeader(
              todays.isEmpty ? 'Recent' : 'Today',
              action: 'See all',
              onAction: () => context.push(Routes.activity),
            ),
            _WhiteCard(
              padding: const EdgeInsets.symmetric(vertical: Space.xs),
              child: RowGroup(
                padding: const EdgeInsets.symmetric(horizontal: Space.lg),
                indent: ListRow.leadingInset,
                children: [
                  for (final t in rows)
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
          ],
        );
      },
    );
  }
}

/// The goal furthest behind its plan that money can still fix from Home:
/// active, not paused and not tracking a linked account.
(GoalView, int)? mostBehindGoal(List<GoalView> active) {
  (GoalView, int)? best;
  for (final g in active) {
    if (g.record.paused || g.linked) continue;
    final gap = goalPath(g)?.catchUpMinor ?? 0;
    if (gap > 0 && (best == null || gap > best.$2)) best = (g, gap);
  }
  return best;
}

/// One goal in one row: the goal furthest behind with what puts it back on
/// plan (tap to put it in), or else the first active goal and its progress.
class GoalStrip extends ConsumerWidget {
  const GoalStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ccy = ref.watch(homeCurrencyProvider).code;
    final c = context.pc;
    final list = ref.watch(goalsProvider).value;
    final active = [
      for (final g in list ?? const <GoalView>[])
        if (!g.state.done) g,
    ];
    if (active.isEmpty) return const SizedBox.shrink();
    final behind = mostBehindGoal(active);
    final g = behind?.$1 ?? active.first;
    final gap = behind?.$2;
    final line = gap != null
        ? '${homeMinor(gap, ccy)} to catch up'
        : g.isPaydown
        ? '${homeMinor(g.state.currentMinor, ccy)} left to pay'
        : '${homeMinor(g.state.currentMinor, ccy)} of ${homeMinor(g.record.targetMinor, ccy)}';
    return Padding(
      padding: const EdgeInsets.only(top: Space.lg + Space.xs),
      child: _WhiteCard(
        key: const Key('home_goal_strip'),
        padding: const EdgeInsets.symmetric(
          horizontal: Space.lg,
          vertical: Space.md,
        ),
        onTap: () {
          Haptics.tap();
          if (gap != null) {
            showPulseSheet<void>(
              context,
              builder: (_) => ContributionSheet(goal: g, initialMinor: gap),
            );
          } else {
            context.push('${Routes.goals}/${g.id}');
          }
        },
        child: Row(
          children: [
            ProgressRing(
              progress: g.state.progress,
              size: 36,
              stroke: 4,
              color: c.accent,
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    g.record.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.tt.bodyLarge?.copyWith(
                      color: c.textPrimary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Text(
                    line,
                    style: context.tt.bodySmall?.copyWith(
                      color: gap != null ? c.accent : c.textSecondary,
                      fontWeight: gap != null ? FontWeight.w600 : null,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: c.textTertiary, size: 20),
          ],
        ),
      ),
    );
  }
}

/// A section title on the stone page, in the Home pocket's own rhythm.
class _PocketHeader extends StatelessWidget {
  const _PocketHeader(this.title, {this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => SectionHeader(
    title,
    action: action,
    onAction: onAction,
    top: Space.xl + Space.xs,
  );
}

/// The light card Home's lists sit in: tone, not borders.
class _WhiteCard extends StatelessWidget {
  const _WhiteCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(
      horizontal: Space.lg,
      vertical: Space.xs,
    ),
    this.onTap,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final body = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
      ),
      child: child,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
      child: onTap == null ? body : Pressable(onTap: onTap, child: body),
    );
  }
}
