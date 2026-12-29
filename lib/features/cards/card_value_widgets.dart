import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/utils/plural.dart';
import '../../core/engine/card_value.dart';
import '../../core/engine/fee_tracker.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/fee_providers.dart';
import '../../data/providers.dart';
import '../wealth/wealth_widgets.dart' show pickDate;

double _aed(int minor) => minor / 100;

/// Whole units in the card's billing currency ("AED 1,234", "₹1,234").
String _money(int minor, String currency) =>
    Money.fmt(_aed(minor), currency, decimals: false);

String _signed(int minor, [String currency = 'AED']) =>
    '${minor < 0 ? '−' : ''}${_money(minor.abs(), currency)}';

/// A circular progress ring with a short caption underneath.
class MilestoneRingView extends StatelessWidget {
  const MilestoneRingView(this.ring, {super.key, this.currency = 'AED'});
  final MilestoneRing ring;

  /// The card's billing currency, which the ring's figures are in.
  final String currency;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final color = switch (ring.state) {
      RingState.complete => c.positive,
      RingState.expired => c.textTertiary,
      RingState.active => c.accent,
    };
    final detail = switch (ring.state) {
      RingState.complete => 'Done',
      RingState.expired => 'Window closed',
      RingState.active =>
        '${_money(ring.remainingMinor, currency)} to go'
            '${ring.daysLeft == null ? '' : ' · ${counted(ring.daysLeft!, 'day')} left'}',
    };
    return Semantics(
      label: '${ring.label}: ${(ring.fraction * 100).round()} percent. $detail',
      child: Row(
        children: [
          ProgressRing(
            progress: ring.fraction,
            size: 52,
            stroke: 5,
            color: color,
            child: Text(
              '${(ring.fraction * 100).round()}%',
              style: context.tt.labelSmall,
            ),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ring.label, style: context.tt.titleSmall),
                Text(
                  '${_money(ring.currentMinor, currency)} of '
                  '${_money(ring.targetMinor, currency)} · $detail',
                  style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Rings, benefits and hints for one card; empty when there is nothing to
/// show (so a card without data adds no clutter).
class CardValueSection extends ConsumerWidget {
  const CardValueSection(this.cardId, {super.key});
  final String cardId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final x = ref.watch(cardValueProvider).value?.extras[cardId];
    if (x == null) return const SizedBox.shrink();
    final c = context.pc;
    final fee = ref.watch(cardFeeProvider(cardId));
    // The fee section carries its own ring, so the generic one steps aside.
    final rings = [if (fee == null) ?x.feeWaiver, ?x.welcome];
    if (rings.isEmpty && x.benefits.isEmpty && x.hints.isEmpty && fee == null) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (x.hints.isNotEmpty) ...[
          const SectionHeader('Heads up'),
          RowGroup(
            indent: ListRow.leadingInset,
            children: [
              for (final h in x.hints)
                ListRow(
                  leading: IconWell(
                    Icons.hourglass_empty_rounded,
                    color: c.warning,
                  ),
                  title: h.message,
                ),
            ],
          ),
        ],
        if (fee != null) AnnualFeeSection(fee),
        if (rings.isNotEmpty) ...[
          const SectionHeader('Progress'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Column(
              children: [
                for (final r in rings) ...[
                  MilestoneRingView(r, currency: x.currency),
                  const SizedBox(height: Space.md),
                ],
              ],
            ),
          ),
        ],
        if (x.benefits.isNotEmpty) ...[
          const SectionHeader('Benefits per year (estimate)'),
          RowGroup(
            indent: ListRow.leadingInset,
            children: [
              for (final b in x.benefits)
                ListRow(
                  dense: true,
                  leading: const IconWell(Icons.card_giftcard_rounded),
                  title: b.name,
                  trailing: Text(
                    _money(b.annualValueMinor, x.currency),
                    style: PulseTheme.amount(c.positive),
                  ),
                ),
            ],
          ),
        ],
        if (x.estimated)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.sm,
              Space.gutter,
              0,
            ),
            child: Text(
              'Estimates from catalog figures that are not yet verified against the issuer.',
              style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
            ),
          ),
      ],
    );
  }
}

/// Cards ranked by net annual value over the trailing 90 days.
class NetValueRanking extends ConsumerWidget {
  const NetValueRanking({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(cardValueProvider).value;
    if (r == null || r.isEmpty) return const SizedBox.shrink();
    final c = context.pc;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Net value per year (estimate)'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Text(
            'Rewards from your last 90 days, annualised, plus benefits, minus the fee.',
            style: context.tt.bodyMedium,
          ),
        ),
        const SizedBox(height: Space.sm),
        // No rewards in 90 days on any card: the ranking would be fees
        // alone, every card at AED 0 rewards. Say it plainly instead.
        if (r.ranking.every(
          (v) => v.annualRewardsMinor == 0 && v.annualBenefitsMinor == 0,
        ))
          Padding(
            key: const Key('net_value_no_spend'),
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.xs,
              Space.gutter,
              0,
            ),
            child: Text(
              'Not enough spending yet. After a few weeks of card payments '
              'this shows what each card is worth to you.',
              style: context.tt.bodyMedium?.copyWith(color: c.textSecondary),
            ),
          )
        else
          RowGroup(
            indent: 24 + Space.md,
            children: [
              for (final (i, v) in r.ranking.indexed)
                if (r.extras[v.id]?.currency ?? 'AED' case final cur)
                  ListRow(
                    key: ValueKey('net-${v.id}'),
                    leading: SizedBox(
                      width: 24,
                      child: Text(
                        '${i + 1}',
                        style: PulseTheme.amount(c.textTertiary, size: 15),
                      ),
                    ),
                    title: _oneIssuer(v.title),
                    subtitle: [
                      if (v.annualRewardsMinor == 0)
                        'No rewards'
                      else
                        '${_signed(v.annualRewardsMinor, cur)} rewards',
                      if (v.annualBenefitsMinor > 0)
                        '${_signed(v.annualBenefitsMinor, cur)} benefits',
                      if (v.annualFeeMinor > 0)
                        '${_signed(v.annualFeeMinor, cur)} fee',
                      if (v.feeWaived) 'fee waived',
                      if (v.estimated) 'unverified terms',
                    ].join(' · '),
                    // Nothing earned and nothing charged: a dash, not "AED 0".
                    trailing: Text(
                      v.netAnnualMinor == 0 && v.annualRewardsMinor == 0
                          ? '–'
                          : _signed(v.netAnnualMinor, cur),
                      style: PulseTheme.amount(
                        v.netAnnualMinor < 0
                            ? c.negative
                            : v.netAnnualMinor == 0
                            ? c.textTertiary
                            : c.textPrimary,
                      ),
                    ),
                  ),
            ],
          ),
      ],
    );
  }
}

/// "Tabby Tabby Card" → "Tabby Card": a card whose name already starts
/// with its issuer is not named twice.
String _oneIssuer(String title) {
  final w = title.split(' ');
  return w.length > 1 && w[0].toLowerCase() == w[1].toLowerCase()
      ? w.skip(1).join(' ')
      : title;
}

String _host(String url) =>
    Uri.tryParse(url)?.host.replaceFirst('www.', '') ?? url;

/// The card's annual fee: what it is, when it posts, the waiver rule with its
/// source, progress toward the waiver, and what to do if it will not be met.
class AnnualFeeSection extends ConsumerWidget {
  const AnnualFeeSection(this.fee, {super.key});
  final CardFee fee;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final o = fee.outlook;
    final rule = o.rule;
    // Fee, waiver and spend are in the card's billing currency.
    String money(int minor) => feeMoney(minor, rule.currency);
    final date = o.feeDate;
    final days = o.daysToFee;
    final target = rule.spendMinor;
    final ring = target == null
        ? null
        : MilestoneRing(
            label: 'Fee waiver',
            currentMinor: o.spentMinor,
            targetMinor: target,
            state: o.state == FeeState.waived
                ? RingState.complete
                : RingState.active,
            daysLeft: days,
            rewardMinor: rule.feeMinor,
          );
    Future<void> setDate() async {
      final d = await pickDate(context, initial: date, future: true);
      if (d != null) {
        await ref.read(feePrefsProvider.notifier).setFeeDate(fee.accountId, d);
      }
    }

    final source = rule.sourceUrl == null ? null : _host(rule.sourceUrl!);
    final String ruleNote = rule.confirmed
        ? '“${rule.quote}” · ${source ?? 'bank'} · checked ${rule.verifiedOn}'
        : 'Not confirmed with the bank. Check before relying on it.';
    final String? action = switch (o.state) {
      FeeState.waived => null,
      FeeState.needsSpend when date != null && days != null && days <= 14 =>
        'Not on track? Ask the bank to waive it or close the card before '
            '${feeDateLabel(date)}.',
      FeeState.noSpendWaiver when date != null =>
        'No spend waiver on file. Ask the bank to waive it or close the card '
            'before ${feeDateLabel(date)}.',
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Annual fee'),
        RowGroup(
          indent: ListRow.leadingInset,
          children: [
            ListRow(
              key: const Key('fee_date_row'),
              leading: IconWell(Icons.event_rounded, color: c.accent),
              title: '${money(rule.feeMinor)} a year',
              subtitle: date == null
                  ? 'Tell us when it posts to get a countdown'
                  : days == 0
                  ? 'Posts today'
                  : 'Posts ${feeDateLabel(date)} · in $days ${days == 1 ? 'day' : 'days'}',
              chevron: true,
              onTap: setDate,
            ),
            if (date == null && fee.guess != null)
              _GuessRow(fee.guess!, rule, fee.accountId),
            ListRow(
              leading: IconWell(
                Icons.verified_outlined,
                color: rule.confirmed ? c.positive : c.warning,
              ),
              title: rule.text ?? 'No waiver rule on file',
              subtitle: ruleNote,
            ),
            if (action != null)
              ListRow(
                key: const Key('fee_action_row'),
                leading: IconWell(
                  Icons.support_agent_rounded,
                  color: c.warning,
                ),
                title: action,
              ),
          ],
        ),
        if (ring != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.md,
              Space.gutter,
              0,
            ),
            child: MilestoneRingView(ring, currency: rule.currency),
          ),
        if (o.state == FeeState.needsSpend && o.perDayMinor != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.sm,
              Space.gutter,
              0,
            ),
            child: Text(
              o.onPace
                  ? 'On pace to waive it.'
                  : 'About ${money(o.perDayMinor!)} a day reaches it in time.',
              style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
            ),
          ),
      ],
    );
  }
}

/// A suggested fee date from a past fee charge or the first transaction on
/// the card. Nothing is saved until the user confirms it.
class _GuessRow extends ConsumerWidget {
  const _GuessRow(this.guess, this.rule, this.accountId);
  final FeeDateGuess guess;
  final FeeRule rule;
  final String accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final d = guess.date;
    final label = '${feeDateLabel(d)} ${d.year}';
    final charge = guess.kind == FeeGuessKind.charge;
    return ListRow(
      key: const Key('fee_guess_row'),
      leading: IconWell(Icons.lightbulb_outline_rounded, color: c.calm),
      title: charge
          ? 'Looks like the fee posted on $label'
          : 'Rough guess: around ${feeDateLabel(d)} each year',
      subtitle: charge
          ? 'We found a ${feeMoney(guess.amountMinor ?? rule.feeMinor, rule.currency)} fee charge. Same date next year?'
          : 'Based on your first transaction on this card ($label)',
      trailing: TextButton(
        key: const Key('fee_guess_confirm'),
        onPressed: () =>
            ref.read(feePrefsProvider.notifier).setFeeDate(accountId, d),
        child: const Text('Confirm'),
      ),
    );
  }
}

/// Cards whose fee posts within two months and is not yet waived. Hidden when
/// there are none; also sends the fee nudges as local notifications.
class FeeWatchStrip extends ConsumerWidget {
  const FeeWatchStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(feeNotifyProvider);
    final fees = ref.watch(cardFeesProvider).value ?? const <CardFee>[];
    final soon = [
      for (final f in fees)
        if (f.outlook.daysToFee != null &&
            f.outlook.daysToFee! <= feeNudgeStages.first &&
            f.outlook.state != FeeState.waived)
          f,
    ];
    if (soon.isEmpty) return const SizedBox.shrink();
    final c = context.pc;
    return Column(
      key: const Key('fee_watch'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Fees coming up'),
        RowGroup(
          indent: ListRow.leadingInset,
          children: [
            for (final f in soon)
              ListRow(
                leading: IconWell(Icons.event_rounded, color: c.warning),
                title: f.title,
                subtitle: f.outlook.state == FeeState.needsSpend
                    ? '${feeMoney(f.outlook.remainingMinor, f.outlook.rule.currency)} more spend waives '
                          '${feeMoney(f.outlook.rule.feeMinor, f.outlook.rule.currency)} · '
                          '${feeDateLabel(f.outlook.feeDate!)}'
                    : '${feeMoney(f.outlook.rule.feeMinor, f.outlook.rule.currency)} posts '
                          '${feeDateLabel(f.outlook.feeDate!)}, no spend waiver',
              ),
          ],
        ),
      ],
    );
  }
}
