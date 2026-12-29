import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/analytics/analytics.dart';
import '../../core/router/router.dart';
import '../../core/source/payment_source.dart' show cardSourceName;
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/engine/rewards.dart' show wholeAed;
import '../../core/utils/money.dart';
import '../../core/utils/text_scale.dart';
import '../../core/widgets/bank_mark.dart';
import '../../core/widgets/widgets.dart';
import '../../data/card_util.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/cap_providers.dart' show capSnapshotProvider;
import 'checkout_view.dart';
import 'upsell_widgets.dart';

/// Categories worth asking about before a purchase.
const recommendableCategories = [
  SpendCategory.groceries,
  SpendCategory.dining,
  SpendCategory.transport,
  SpendCategory.shopping,
  SpendCategory.travel,
  SpendCategory.entertainment,
  SpendCategory.health,
  SpendCategory.utilities,
];

/// The card's name: the person's own nickname when they gave one, else the
/// product ("Mashreq Cashback"). The one naming rule (#512).
String cardName(CreditCard c) => cardSourceName(c);

String _days(int d) => d == 0
    ? 'Today'
    : d == 1
    ? 'Tomorrow'
    : d < 0
    ? '${-d}d late'
    : '$d days';

Future<void> showWhichCard(BuildContext context, WidgetRef ref) async {
  ref
      .read(analyticsProvider)
      .track(AnalyticsEvent.cardRecommendationViewed('which_card'));
  // With the real ledger the answer reads each card's remaining caps and the
  // stacking chains; on demo data there is no cycle state, so the category
  // sheet answers from the display model.
  var real = false;
  try {
    real = (await ref.read(capSnapshotProvider.future)).held.isNotEmpty;
  } on Object {
    real = false;
  }
  if (!context.mounted) return;
  return showPulseSheet<void>(
    context,
    builder: (_) => real ? const CheckoutSheet() : const WhichCardSheet(),
  );
}

/// "Which card should I use?" before paying: pick what you are buying,
/// optionally how much, and get one answer with its reason.
class WhichCardSheet extends ConsumerStatefulWidget {
  const WhichCardSheet({super.key, this.initial = SpendCategory.groceries});
  final SpendCategory initial;
  @override
  ConsumerState<WhichCardSheet> createState() => _WhichCardSheetState();
}

class _WhichCardSheetState extends ConsumerState<WhichCardSheet> {
  late SpendCategory _cat = widget.initial;
  final _amount = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final cards = ref.watch(myCardsProvider).value ?? const [];
    final amount = Money.parseTyped(_amount.text);
    final advice = adviseCard(cards, _cat, amount: amount);
    return SheetScaffold(
      title: 'Which card should I use?',
      subtitle: 'Live rates, after this month\'s caps',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final x in recommendableCategories)
                Pill(
                  x.label,
                  selected: x == _cat,
                  onTap: () => setState(() => _cat = x),
                ),
            ],
          ),
          const SizedBox(height: Space.lg),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
            ],
            style: PulseTheme.amount(c.textPrimary),
            decoration: const InputDecoration(
              hintText: 'Amount in AED (optional)',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.xl),
          if (advice == null)
            Text('Add a card to get advice.', style: context.tt.bodyMedium)
          else
            AnimatedSwitcher(
              duration: Motion.base,
              child: Column(
                key: ValueKey('${_cat.id}-${advice.best.id}-$amount'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 56,
                        child: CreditCardVisual(
                          card: advice.best,
                          compact: true,
                        ),
                      ),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              cardName(advice.best),
                              style: context.tt.titleMedium,
                            ),
                            const SizedBox(height: 2),
                            Text(advice.reason, style: context.tt.bodySmall),
                          ],
                        ),
                      ),
                      Text(
                        formatRate(advice.rate),
                        style: PulseTheme.amount(
                          c.accent,
                          size: 24,
                          weight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  if (advice.estimate != null) ...[
                    const SizedBox(height: Space.lg),
                    Text(
                      'Earns ${Money.aed(advice.estimate!)} on ${Money.aed(amount!, decimals: false)}',
                      style: context.tt.bodyMedium!.copyWith(
                        color: c.textPrimary,
                      ),
                    ),
                  ],
                  if (advice.runnerUp != null) ...[
                    const SizedBox(height: Space.lg),
                    const Hairline(),
                    ListRow(
                      dense: true,
                      title: 'Next best: ${cardName(advice.runnerUp!)}',
                      trailing: Text(
                        formatRate(advice.runnerUpRate!),
                        style: PulseTheme.amount(c.textSecondary),
                      ),
                    ),
                  ],
                  UpsellRow(category: _cat),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A card payment: due date, minimum versus full, and when to pay.
class DueRow extends StatelessWidget {
  const DueRow(this.info, {super.key, this.onTap});
  final DueInfo info;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tone = info.overdue
        ? c.negative
        : info.urgent
        ? c.warning
        : c.textSecondary;
    return ListRow(
      leading: SizedBox(
        width: 32,
        child: CreditCardVisual(card: info.card, compact: true),
      ),
      title: cardName(info.card),
      subtitle: info.urgent
          ? info.nudge
          : info.billState != BillState.owing
          ? info.nudge
          : 'Full ${Money.aed(info.totalDue, decimals: false)} · '
                '${info.minKnown ? 'min ${Money.aed(info.minDue, decimals: false)}' : 'minimum on your statement'}',
      subtitleColor: info.urgent ? tone : null,
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(_days(info.daysLeft), style: PulseTheme.amount(tone, size: 15)),
          const SizedBox(height: 2),
          Text(
            DateFormat('d MMM').format(info.card.dueDate),
            style: context.tt.bodySmall,
          ),
        ],
      ),
      onTap: onTap,
    );
  }
}

/// The selected card's statement cycle in plain rows.
class PaymentDetails extends StatelessWidget {
  const PaymentDetails(this.card, {super.key, this.onMarkPaid});
  final CreditCard card;

  /// "Mark as paid": shown when set (cards on a ledger that can log it).
  final VoidCallback? onMarkPaid;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final d = dueInfo(card);
    final date = DateFormat('d MMMM');
    final tone = d.overdue
        ? c.negative
        : d.urgent
        ? c.warning
        : c.textPrimary;
    Text num(String s, [Color? col]) =>
        Text(s, style: PulseTheme.amount(col ?? c.textPrimary));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RowGroup(
          children: [
            if (card.statementDate != null)
              ListRow(
                dense: true,
                title: 'Statement',
                trailing: num(
                  date.format(card.statementDate!),
                  c.textSecondary,
                ),
              ),
            if (card.hasDueDate)
              ListRow(
                dense: true,
                title: 'Due',
                subtitle: d.nudge,
                subtitleColor: d.urgent ? tone : null,
                trailing: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    num(date.format(card.dueDate)),
                    Text(
                      _days(d.daysLeft),
                      style: context.tt.bodySmall!.copyWith(color: tone),
                    ),
                  ],
                ),
              ),
            ListRow(
              key: const Key('payment_full'),
              dense: true,
              title: 'Full amount',
              subtitle: d.billKnown
                  ? 'No interest'
                  : card.balance > 0
                  ? '${Money.aed(card.balance)} spent, bill not in yet'
                  : 'Shows once your statement arrives',
              trailing: num(
                d.billKnown ? Money.aed(d.totalDue) : 'Not known yet',
                d.billKnown ? null : c.textSecondary,
              ),
            ),
            ListRow(
              key: const Key('payment_minimum'),
              dense: true,
              title: 'Minimum',
              subtitle: d.minKnown
                  ? 'Interest on the rest'
                  : 'Shows once your statement arrives',
              trailing: num(
                d.minKnown ? Money.aed(d.minDue) : 'Not known yet',
                c.textSecondary,
              ),
            ),
            if (onMarkPaid != null)
              ListRow(
                key: const Key('mark_paid'),
                dense: true,
                leading: IconWell(Icons.check_circle_outline, color: c.accent),
                title: 'Mark as paid',
                subtitle: 'Paid from another bank or in cash? Log it here',
                chevron: true,
                onTap: onMarkPaid,
              ),
          ],
        ),
      ],
    );
  }
}

/// Reward rules for one card, each with its cap and when it was verified.
class RewardRules extends StatelessWidget {
  const RewardRules(this.card, {super.key});
  final CreditCard card;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final rates = card.categoryRates.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final verified = card.rulesVerifiedOn == null
        ? 'These rates are not yet checked against the bank'
        : 'All rates verified on ${DateFormat('d MMM yyyy').format(card.rulesVerifiedOn!)}';
    return RowGroup(
      children: [
        for (final e in rates)
          Builder(
            builder: (context) {
              final cap = card.caps[e.key];
              final live = effectiveRate(card, e.key);
              final capped = live < e.value;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(e.key.label, style: context.tt.bodyLarge),
                        ),
                        if (capped) ...[
                          Text(
                            formatRate(e.value),
                            style: PulseTheme.amount(
                              c.textTertiary,
                              size: 13,
                            ).copyWith(decoration: TextDecoration.lineThrough),
                          ),
                          const SizedBox(width: Space.sm),
                        ],
                        Text(
                          formatRate(live),
                          style: PulseTheme.amount(
                            capped ? c.warning : c.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    if (cap != null) ...[
                      const SizedBox(height: Space.sm),
                      Meter(
                        value: cap.progress,
                        color: cap.reached
                            ? c.warning
                            : c.forProgress(cap.progress),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        cap.reached
                            ? 'Monthly cap of ${Money.aed(cap.limit, decimals: false)} reached. Earning ${formatRate(card.baseRate)} until the 1st'
                            : '${Money.aed(cap.used)} of ${Money.aed(cap.limit, decimals: false)} cap used · ${Money.aed(cap.remaining)} left',
                        style: context.tt.bodySmall,
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('Everything else', style: context.tt.bodyLarge),
                  ),
                  Text(
                    formatRate(card.baseRate),
                    style: PulseTheme.amount(c.textSecondary),
                  ),
                ],
              ),
              // Said once for the whole table rather than under every rate.
              const SizedBox(height: Space.md),
              Text(
                verified,
                key: const Key('reward_rules_verified'),
                style: context.tt.labelSmall!.copyWith(color: c.textTertiary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Utilisation per card as horizontal bars with the 30% guide.
class UtilisationChart extends StatelessWidget {
  const UtilisationChart(this.cards, {super.key});
  final List<CreditCard> cards;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final limit = cards.fold<double>(0, (a, k) => a + k.limit);
    final used = cards.fold<double>(0, (a, k) => a + k.balance);
    final overall = limit == 0 ? 0.0 : used / limit;
    Color tone(double u) => u > 0.5
        ? c.negative
        : u > 0.3
        ? c.warning
        : c.accent;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Overall ${(overall * 100).round()}% of ${Money.aed(limit, decimals: false)}',
            style: context.tt.bodyMedium,
          ),
          const SizedBox(height: Space.lg),
          for (final k in cards) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    cardName(k),
                    style: context.tt.bodyMedium!.copyWith(
                      color: c.textPrimary,
                    ),
                  ),
                ),
                Text(
                  '${(k.utilisation * 100).round()}%',
                  style: PulseTheme.amount(tone(k.utilisation), size: 15),
                ),
              ],
            ),
            const SizedBox(height: 6),
            LayoutBuilder(
              builder: (context, box) => Stack(
                clipBehavior: Clip.none,
                children: [
                  Meter(
                    value: k.utilisation,
                    color: tone(k.utilisation),
                    height: 8,
                  ),
                  Positioned(
                    left: box.maxWidth * 0.3 - 0.5,
                    top: -3,
                    child: Container(
                      width: 1,
                      height: 14,
                      color: c.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${Money.aed(k.balance, decimals: false)} of ${Money.aed(k.limit, decimals: false)}',
              style: context.tt.bodySmall,
            ),
            const SizedBox(height: Space.lg),
          ],
          Text(
            'The line marks 30%. Staying under it helps your credit score.',
            style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
          ),
        ],
      ),
    );
  }
}

/// "Which card should I use?" as one full-width row. The same row, in the
/// same words, on Home and on Cards, so it is learnt once.
class WhichCardRow extends ConsumerWidget {
  const WhichCardRow({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final all =
        ref.watch(bestByCategoryProvider).value ??
        const <(SpendCategory, String, BestCardPick?)>[];
    // The everyday answers, so the common question is answered on sight.
    // With the person's own cards the lines come from the same answer the
    // sheet opens with, so a line and the sheet never name different cards
    // (#496). Without them, the category ranking answers.
    final snap = ref.watch(capSnapshotProvider).value;
    final chains = ref.watch(checkoutChainsProvider);
    final cards = ref.watch(myCardsProvider).value ?? const <CreditCard>[];
    final picks = <(SpendCategory, String, _Pick)>[];
    for (final (cat, label, p) in all) {
      final _Pick? pick;
      if (snap != null && snap.held.isNotEmpty) {
        final a = checkoutPreview(
          snap: snap,
          chains: chains,
          cards: cards,
          category: cat.id,
        );
        pick = a == null
            ? null
            : (
                issuer: a.issuer,
                label: a.label,
                ratePct: a.ratePct,
                hitsCap: a.hitsCap,
                minLeftMinor: a.minLeftMinor,
              );
      } else {
        pick = p == null
            ? null
            : (
                issuer: p.name,
                label: p.name,
                ratePct: p.ratePct,
                hitsCap: p.hitsCap,
                minLeftMinor: p.earnsNow ? null : (p.minLeft * 100).round(),
              );
      }
      if (pick != null && pick.ratePct > 0) picks.add((cat, label, pick));
      if (picks.length == 3) break;
    }
    final head = Row(
      children: [
        IconWell(Icons.bolt_rounded, color: c.textSecondary),
        const SizedBox(width: Space.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Which card should I use?', style: context.tt.titleSmall),
              Text('Before you pay', style: context.tt.bodySmall),
            ],
          ),
        ),
        Icon(Icons.chevron_right_rounded, color: c.textTertiary, size: 20),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.xl,
        Space.gutter,
        0,
      ),
      child: SurfaceCard(
        key: const Key('which-card-row'),
        padding: const EdgeInsets.symmetric(
          horizontal: Space.lg,
          vertical: Space.md + 2,
        ),
        onTap: () => showWhichCard(context, ref),
        child: picks.isEmpty
            ? head
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  head,
                  const SizedBox(height: Space.sm),
                  Divider(height: 1, color: c.border),
                  const SizedBox(height: Space.xs),
                  Column(
                    key: const Key('which-card-answers'),
                    children: [
                      for (final (cat, label, p) in picks)
                        _PickLine(
                          key: Key('which-card-answer-${cat.id}'),
                          label: label,
                          card: p.label,
                          mark: p.issuer,
                          rate: _pctLabel(p.ratePct),
                          nearCap: p.hitsCap,
                          minLeftMinor: p.minLeftMinor,
                          onTap: () => context.push(
                            Uri(
                              path: Routes.whichCard,
                              queryParameters: {'category': cat.id},
                            ).toString(),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}

typedef _Pick = ({
  String issuer,
  String label,
  double ratePct,
  bool hitsCap,
  int? minLeftMinor,
});

String _pctLabel(double v) {
  final r = (v * 10).round() / 10;
  return r == r.roundToDouble() ? '${r.toInt()}%' : '$r%';
}

/// "Groceries   FAB Cashback   5%": the answer for one everyday category,
/// so the common question is answered before it is asked.
class _PickLine extends StatelessWidget {
  const _PickLine({
    super.key,
    required this.label,
    required this.card,
    required this.rate,
    required this.onTap,
    this.mark,
    this.nearCap = false,
    this.minLeftMinor,
  });
  final String label;
  final String card;

  /// Whose logo leads the line (the card you pay with); [card] by default.
  final String? mark;
  final String rate;
  final VoidCallback onTap;

  /// The headline rate is already being trimmed by this month's cap:
  /// say so beside the rate, not only after tapping through.
  final bool nearCap;

  /// Still to spend on the card before it earns anything this month.
  final int? minLeftMinor;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final labelText = Text(
      label,
      style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
    );
    final cardAndRate = Row(
      children: [
        BankMark(issuer: mark ?? card, size: 28),
        const SizedBox(width: Space.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                card,
                // Large text: the card's full name on up to two lines.
                maxLines: context.largeText ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: context.tt.bodyMedium,
              ),
              // Never a bare rate for a card that will not pay it.
              if (minLeftMinor != null)
                Text(
                  'Nothing until you spend ${wholeAed(minLeftMinor!)} more',
                  key: Key('which-card-min-$label'),
                  style: context.tt.labelSmall!.copyWith(color: c.warning),
                ),
            ],
          ),
        ),
        const SizedBox(width: Space.sm),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              rate,
              style: context.tt.titleSmall!.copyWith(
                color: minLeftMinor == null ? c.positive : c.textTertiary,
              ),
            ),
            if (nearCap)
              Text(
                'near cap',
                key: Key('which-card-near-cap-$label'),
                style: context.tt.labelSmall!.copyWith(color: c.warning),
              ),
          ],
        ),
      ],
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Radii.sm),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        // Large text: the category goes above the card, so "Groceries" is
        // not broken into "Groceri / es" in an 84pt column.
        child: context.largeText
            ? Padding(
                key: Key('pick_line_stacked_$label'),
                padding: const EdgeInsets.symmetric(vertical: Space.xs),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [labelText, cardAndRate],
                ),
              )
            : Row(
                children: [
                  SizedBox(width: 84, child: labelText),
                  Expanded(child: cardAndRate),
                ],
              ),
      ),
    );
  }
}
