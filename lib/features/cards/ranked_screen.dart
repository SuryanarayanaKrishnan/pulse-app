import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/capture_health_providers.dart' show CaptureDotBadge;

import '../../core/router/router.dart';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/card_ranking.dart';
import '../../data/card_util.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../wallet/wallet_sections.dart';
import 'card_value_widgets.dart';
import 'card_widgets.dart';

/// Your cards ranked by how you use them, what they earn and what they
/// return after fees; the best card per everyday category; and warnings.
class RankedCardsScreen extends ConsumerStatefulWidget {
  const RankedCardsScreen({super.key});
  @override
  ConsumerState<RankedCardsScreen> createState() => _RankedCardsScreenState();
}

class _RankedCardsScreenState extends ConsumerState<RankedCardsScreen> {
  CardSort _sort = CardSort.use;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final cards = ref.watch(myCardsProvider);
    final txs = ref.watch(transactionsProvider).value ?? const [];
    final best = ref.watch(bestByCategoryProvider).value;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Compare cards'),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => context.popOrHome(Routes.cards),
        ),
      ),
      body: AsyncView<List<CreditCard>>(
        value: cards,
        onRetry: () => ref.invalidate(myCardsProvider),
        builder: (list) {
          final ranked = cardStandings(
            list,
            txs,
            sort: _sort,
            payday: ref.watch(payCycleProvider).value?.payday ?? 1,
          );
          // No card spending this month yet: every figure would read AED 0
          // or 0%, and "Fee > rewards" or "Underused" would be judged on
          // nothing. Say so in words instead, and keep the cards listed.
          final noSpend = ranked.every((s) => s.spend <= 0);
          final warnings = [
            if (!noSpend)
              for (final s in ranked)
                if (s.warning != null) s,
          ];
          return ListView(
            padding: const EdgeInsets.only(bottom: Space.xxxl),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.sm,
                  Space.gutter,
                  Space.lg,
                ),
                child: Segmented<CardSort>(
                  segments: {for (final s in CardSort.values) s: s.label},
                  value: _sort,
                  onChanged: (s) => setState(() => _sort = s),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                child: list.isEmpty
                    ? Text(
                        'No cards yet. Add your cards and this compares '
                        'them by what you spend and earn.',
                        key: const Key('ranked_no_cards'),
                        style: context.tt.bodyMedium,
                      )
                    : noSpend
                    ? Text(
                        'Not enough spending yet. Pay with your cards this '
                        'month and they rank here.',
                        key: const Key('ranked_no_spend'),
                        style: context.tt.bodyMedium,
                      )
                    : Text(switch (_sort) {
                        CardSort.use =>
                          'Share of your card spending this month.',
                        CardSort.rewards =>
                          'Rewards earned this month, after caps.',
                        CardSort.returns => 'Rewards minus a month of the annual fee, as a share of spend.',
                      }, style: context.tt.bodyMedium),
              ),
              const SizedBox(height: Space.sm),
              PulseSwitcher(
                child: RowGroup(
                  key: ValueKey(_sort),
                  indent: 24 + Space.md + 44 + Space.md,
                  children: [
                    for (final (i, s) in ranked.indexed)
                      _StandingRow(
                        // Nothing spent: no order to show.
                        rank: noSpend ? null : i + 1,
                        s: s,
                        sort: _sort,
                        onTap: () =>
                            openCardDetail(context, list, list.indexOf(s.card)),
                      ),
                  ],
                ),
              ),
              const NetValueRanking(),
              const SectionHeader('Best card for each category'),
              if (best == null)
                const SkeletonList(rows: 3, height: 44)
              else
                RowGroup(
                  indent: ListRow.leadingInset,
                  children: [
                    for (final (cat, label, pick) in best)
                      ListRow(
                        dense: true,
                        leading: CategoryIcon.well(cat),
                        title: label,
                        subtitle: pick == null
                            ? 'No card earns extra here'
                            : [
                                pick.name,
                                if (!pick.earnsNow) pick.minNote,
                                if (!pick.verified) 'unverified terms',
                              ].join(' · '),
                        trailing: Text(
                          pick == null ? '–' : formatRate(pick.ratePct),
                          style: PulseTheme.amount(
                            pick == null || !pick.earnsNow
                                ? c.textTertiary
                                : c.textPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
              if (warnings.isNotEmpty) ...[
                const SectionHeader('Worth a look'),
                RowGroup(
                  indent: ListRow.leadingInset,
                  children: [
                    for (final s in warnings)
                      ListRow(
                        leading: IconWell(
                          s.feeNotCovered
                              ? Icons.receipt_long_outlined
                              : Icons.hourglass_empty_rounded,
                          color: c.warning,
                        ),
                        title: cardName(s.card),
                        subtitle: s.warning,
                        chevron: true,
                        onTap: () =>
                            openCardDetail(context, list, list.indexOf(s.card)),
                      ),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _StandingRow extends StatelessWidget {
  const _StandingRow({
    required this.rank,
    required this.s,
    required this.sort,
    required this.onTap,
  });
  final int? rank;
  final CardStanding s;
  final CardSort sort;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    // A card not used this month has no share, rewards or return to show:
    // a dash, not "AED 0" or "0%".
    final unused = s.spend <= 0;
    final (value, color) = unused
        ? ('–', c.textTertiary)
        : switch (sort) {
            CardSort.use => ('${(s.share * 100).round()}%', c.textPrimary),
            CardSort.rewards =>
              s.rewards <= 0
                  ? ('–', c.textTertiary)
                  : (Money.aed(s.rewards), c.positive),
            CardSort.returns => (
              '${s.netReturnPct >= 0 ? '' : '−'}${s.netReturnPct.abs().toStringAsFixed(1)}%',
              s.netReturnPct < 0 ? c.negative : c.textPrimary,
            ),
          };
    final detail = [
      if (unused)
        'Not used this month'
      else ...[
        '${Money.aed(s.spend, decimals: false)} spent',
        if (s.rewards <= 0)
          'no rewards'
        else
          '${Money.aed(s.rewards, decimals: false)} earned',
      ],
      if (s.card.annualFee > 0)
        '${Money.aed(s.card.annualFee, decimals: false)} fee'
      else
        'no fee',
    ].join(' · ');
    return ListRow(
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 24,
            child: Text(
              rank == null ? '' : '$rank',
              style: PulseTheme.amount(c.textTertiary, size: 15),
            ),
          ),
          const SizedBox(width: Space.md),
          SizedBox(
            width: 44,
            child: CaptureDotBadge(
              cardId: s.card.id,
              size: 10,
              inset: -2,
              child: _ThumbEdge(
                child: CreditCardVisual(card: s.card, compact: true),
              ),
            ),
          ),
        ],
      ),
      title: cardName(s.card),
      subtitle: detail,
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(value, style: PulseTheme.amount(color)),
          if (!unused && (s.feeNotCovered || s.underused))
            Text(
              s.feeNotCovered ? 'Fee > rewards' : 'Underused',
              style: context.tt.labelSmall!.copyWith(color: c.warning),
            ),
        ],
      ),
      onTap: onTap,
    );
  }
}

/// In dark, a near-black card face (Mashreq, Emirates NBD) all but vanishes
/// on the dark page, so the thumbnail gets a visible hairline edge there.
/// Light mode is unchanged.
class _ThumbEdge extends StatelessWidget {
  const _ThumbEdge({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    if (!c.isDark) return child;
    return Container(
      key: const Key('ranked_thumb_edge'),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.sm / 2),
        border: Border.all(
          color: c.textTertiary.withValues(alpha: 0.55),
          width: 1,
        ),
      ),
      child: child,
    );
  }
}
