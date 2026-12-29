import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/bank_mark.dart';
import '../../core/widgets/widgets.dart';
import '../../data/cap_providers.dart';
import '../../data/card_glance.dart';
import '../../data/card_util.dart' show billNotInYet;
import '../../data/models.dart';
import '../../data/providers.dart';
import 'card_widgets.dart' show cardName;

/// "Card by card": every card's due date, cashback earned this cycle, room
/// left under its cap and what it is best for, one row each. Replaces the
/// plain due list on Wallet: the same order (soonest due first) with the money
/// it earns beside the money it costs.
class CardGlanceSection extends ConsumerWidget {
  const CardGlanceSection({
    super.key,
    required this.cards,
    this.onOpen,
    this.title = 'Card by card',
    this.showTotals = true,
    this.limit,
    this.action,
    this.onAction,
  });
  final List<CreditCard> cards;
  final void Function(CreditCard card)? onOpen;

  /// Section title; Home calls it "Card payments".
  final String title;

  /// The "AED X back this cycle" line under the title.
  final bool showTotals;

  /// Rows shown at most (soonest due first); null shows every card.
  final int? limit;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final caps = ref.watch(capSnapshotProvider).value?.cards ?? const [];
    final best = ref.watch(bestByCategoryProvider).value ?? const [];
    final all = cardGlances(cards: cards, caps: caps, best: best);
    if (all.isEmpty) return const SizedBox.shrink();
    final list = limit == null ? all : all.take(limit!).toList();
    final t = glanceTotals(all);
    final c = context.pc;
    return Column(
      key: const Key('card_glance'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title, action: action, onAction: onAction),
        if (showTotals)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              0,
              Space.gutter,
              Space.sm,
            ),
            child: Text.rich(
              key: const Key('card_glance_totals'),
              TextSpan(
                style: context.tt.bodySmall,
                children: [
                  if (t.earned > 0) ...[
                    TextSpan(
                      text:
                          '${Money.fmt(t.earned, t.currency, decimals: false)} back',
                      style: TextStyle(
                        color: c.positive,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const TextSpan(text: ' this cycle'),
                  ] else
                    const TextSpan(text: 'No cashback yet this cycle'),
                  if (t.capLeft > 0)
                    TextSpan(
                      text:
                          ' · ${Money.fmt(t.capLeft, t.currency, decimals: false)} more to earn before caps',
                    ),
                ],
              ),
            ),
          ),
        RowGroup(
          indent: _leading + Space.md,
          children: [
            for (final g in list)
              _GlanceRow(
                g,
                onTap: onOpen == null ? null : () => onOpen!(g.card),
              ),
          ],
        ),
      ],
    );
  }
}

const double _leading = 40;

String dueLabel(int d) => d == 0
    ? 'Today'
    : d == 1
    ? 'Tomorrow'
    : d < 0
    ? '${-d}d late'
    : 'in $d days';

class _GlanceRow extends StatelessWidget {
  const _GlanceRow(this.g, {this.onTap});
  final CardGlance g;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final due = g.due;
    final dueTone = due == null
        ? c.textSecondary
        : due.overdue
        ? c.negative
        : due.urgent
        ? c.warning
        : c.textSecondary;
    final capTone = g.exhausted
        ? c.negative
        : g.nearCap
        ? c.warning
        : c.accent;
    final earned = g.earnedAed > 0
        ? '${Money.fmt(g.earnedAed, g.currency, decimals: false)} back'
        : 'Nothing earned yet';
    // What the cap bar measures, said under it in full: it used to share
    // one cut-off line with the earnings ("AED 89 left on groce...").
    final capText = g.exhausted
        ? 'Cap reached'
        : g.hasCap
        ? '${Money.fmt(g.capLeftAed ?? 0, g.currency, decimals: false)} left before the '
              '${g.capLabel == null ? '' : '${g.capLabel!.toLowerCase()} '}cap'
        : null;
    final earnLine = [earned, ?capText].join(". ");
    final semantics = [
      cardName(g.card),
      if (due == null)
        'no due day set'
      else if (!due.billKnown) ...[
        billNotInYet(g.card),
        if (g.card.balance > 0)
          '${Money.aed(g.card.balance, decimals: false)} spent',
      ] else if (due.totalDue <= 0)
        'paid up'
      else ...[
        'due ${dueLabel(due.daysLeft)}, ${Money.aed(due.totalDue, decimals: false)}',
        due.minKnown
            ? 'minimum ${Money.aed(due.minDue, decimals: false)}'
            : 'minimum on your statement',
      ],
      earnLine,
      if (g.bestFor.isNotEmpty) 'best for ${g.bestFor.join(', ')}',
    ].join('. ');
    return Semantics(
      button: onTap != null,
      label: semantics,
      excludeSemantics: true,
      child: InkWell(
        key: Key('card_glance_${g.card.id}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: _leading,
                child: BankMark(
                  issuer: g.card.issuer,
                  size: _leading,
                  fallback: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.outlineVariant,
                        width: 0.5,
                      ),
                    ),
                    child: CreditCardVisual(card: g.card, compact: true),
                  ),
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cardName(g.card),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.tt.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      earned,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      // Rewards read as money back, distinct from the cap
                      // line under the bar; nothing earned stays quiet.
                      style: g.earnedAed > 0
                          ? context.tt.bodySmall!.copyWith(
                              color: c.positive,
                              fontWeight: FontWeight.w600,
                            )
                          : context.tt.bodySmall,
                    ),
                    if (g.hasCap) ...[
                      const SizedBox(height: Space.xs + 2),
                      _CapBar(value: g.capUsed, color: capTone),
                    ],
                    if (capText != null) ...[
                      const SizedBox(height: Space.xs),
                      Text(
                        capText,
                        key: Key('card_glance_cap_${g.card.id}'),
                        maxLines: 2,
                        style: context.tt.labelSmall!.copyWith(
                          color: g.exhausted ? c.negative : c.textSecondary,
                        ),
                      ),
                    ],
                    if (g.bestFor.isNotEmpty) ...[
                      const SizedBox(height: Space.xs + 2),
                      Text(
                        'Best for ${g.bestFor.take(3).join(', ')}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.tt.labelSmall!.copyWith(
                          color: c.accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: Space.md),
              // Due hierarchy, top to bottom: full amount, when, the
              // minimum that keeps interest off. A paid-up card says so
              // instead of "AED 0, in 12 days"; no due day is an action,
              // not a blank.
              if (due == null)
                Text(
                  'Add due day',
                  style: context.tt.labelSmall!.copyWith(
                    color: c.accent,
                    fontWeight: FontWeight.w600,
                  ),
                )
              else if (!due.billKnown)
                // No amount to show: when it falls due, and what is on the
                // card so far. Never "Paid up" and never a guessed bill.
                Flexible(
                  child: Column(
                    key: Key('card_glance_unknown_${g.card.id}'),
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        'Bill not in yet',
                        textAlign: TextAlign.end,
                        style: context.tt.bodySmall!.copyWith(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'due ${DateFormat('d MMM').format(due.card.dueDate)}',
                        style: context.tt.labelSmall!.copyWith(color: dueTone),
                      ),
                      if (g.card.balance > 0)
                        Text(
                          '${Money.aed(g.card.balance, decimals: false)} spent',
                          textAlign: TextAlign.end,
                          style: context.tt.labelSmall!.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                    ],
                  ),
                )
              else if (due.totalDue <= 0)
                Text(
                  'Paid up',
                  style: context.tt.bodySmall!.copyWith(
                    color: c.positive,
                    fontWeight: FontWeight.w600,
                  ),
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      Money.aed(due.totalDue, decimals: false),
                      style: PulseTheme.amount(c.textPrimary, size: 15),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      dueLabel(due.daysLeft),
                      style: context.tt.bodySmall!.copyWith(
                        color: dueTone,
                        fontWeight: due.urgent ? FontWeight.w600 : null,
                      ),
                    ),
                    Text(
                      DateFormat('d MMM').format(due.card.dueDate),
                      style: context.tt.labelSmall!.copyWith(
                        color: c.textTertiary,
                      ),
                    ),
                    Text(
                      due.minCovered
                          ? 'No minimum due'
                          : due.minKnown
                          ? 'Min ${Money.aed(due.minDue, decimals: false)}'
                          : 'Min on statement',
                      key: Key('card_glance_min_${g.card.id}'),
                      style: context.tt.labelSmall!.copyWith(
                        color: c.textSecondary,
                      ),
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

/// A hairline meter of how much of a cap is used.
class _CapBar extends StatelessWidget {
  const _CapBar({required this.value, required this.color});
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: SizedBox(
        height: 4,
        child: Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(color: color.withValues(alpha: 0.18)),
            ),
            FractionallySizedBox(
              widthFactor: value,
              heightFactor: 1,
              child: ColoredBox(color: color),
            ),
          ],
        ),
      ),
    );
  }
}
