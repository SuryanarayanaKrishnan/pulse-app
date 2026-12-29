import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/utils/plural.dart';
import '../../core/engine/card_planner.dart';
import '../../core/engine/dbr.dart';
import '../../core/engine/next_best.dart' show ForecastBasis;
import '../../core/engine/rewards.dart' show RankableCard, wholeAed;
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/cap_providers.dart';
import '../../data/card_planner_providers.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import 'card_widgets.dart' show cardName;
import 'welcome_offers_section.dart' show evidenceLabel;

final _d = DateFormat('d MMM yyyy');
String _aed(int minor) => Money.aed(minor / 100, decimals: false);

String _stepWhen(ChurnOption s, DateTime today) {
  final days = s.applyOn.difference(today).inDays;
  return days <= 0 ? 'Apply now' : 'Apply from ${_d.format(s.applyOn)}';
}

/// The cards you hold, split over the month, then which one to get next.
class CardPlannerSection extends StatelessWidget {
  const CardPlannerSection({super.key});

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [MonthSplitSection(), _NextCardSection()],
  );
}

/// "Your cards this month" (#733): which card to use for what until the month
/// ends, which one to push over its minimum spend, and which to leave out.
/// From the person's own forecast only; nothing when there is none, or with
/// one card (nothing to split).
class MonthSplitSection extends ConsumerWidget {
  const MonthSplitSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = ref.watch(nextBestProvider).value;
    final cards = ref.watch(myCardsProvider).value ?? const <CreditCard>[];
    if (plan == null ||
        cards.length < 2 ||
        plan.forecast.isEmpty ||
        plan.forecast.basis == ForecastBasis.typical) {
      return const SizedBox.shrink();
    }
    final byCard = <String, List<String>>{};
    final earned = <String, int>{};
    for (final MapEntry(key: cat, value: p) in plan.heldByCategory.entries) {
      if (p.valueMinor <= 0) continue;
      (byCard[p.card.id] ??= []).add(cat);
      earned[p.card.id] = (earned[p.card.id] ?? 0) + p.valueMinor;
    }
    if (byCard.isEmpty && plan.outOfReach.isEmpty) {
      return const SizedBox.shrink();
    }
    final c = context.pc;
    final pushes = {for (final p in plan.pushes) p.card.id: p};
    String name(RankableCard k) {
      final shown = cards.where((x) => x.id == k.id).firstOrNull;
      return shown == null ? k.title : cardName(shown);
    }

    String label(String slug) =>
        SpendCategory.byId(slug)?.label ?? SpendCategory.other.label;
    final held = {
      for (final p in plan.heldByCategory.values) p.card.id: p.card,
    };
    final order = byCard.keys.toList()
      ..sort((a, b) => earned[b]!.compareTo(earned[a]!));
    return Column(
      key: const Key('month_split'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Your cards this month'),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            0,
            Space.gutter,
            Space.sm,
          ),
          child: Text(
            'How to split the rest of the month, about '
            '${_aed(plan.forecast.totalMinor)}. ${plan.forecast.note}.',
            style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
          ),
        ),
        RowGroup(
          children: [
            for (final id in order)
              ListRow(
                key: Key('month_split_$id'),
                title: name(held[id]!),
                subtitle: [
                  'Use for ${byCard[id]!.map(label).toSet().join(', ')}',
                  if (pushes[id] case final p?)
                    'Spend ${wholeAed(p.leftMinor)} more on it to reach its '
                        '${wholeAed(p.card.spec.minMonthlySpendMinor)} minimum. '
                        'Below that it earns nothing',
                ].join('. '),
                stackTrailingOnLargeText: true,
                trailing: Text(
                  '~${_aed(earned[id]!)}',
                  style: context.tt.titleSmall,
                ),
              ),
            for (final p in plan.outOfReach)
              ListRow(
                key: Key('month_split_skip_${p.card.id}'),
                title: name(p.card),
                subtitle:
                    'Leave it out this month. It earns nothing until you spend '
                    '${wholeAed(p.leftMinor)} more on it.',
              ),
          ],
        ),
      ],
    );
  }
}

/// "Which card next": welcome-bonus cards in the order to apply for them,
/// from the person's own spend, salary and DBR. Every date is computed from
/// the offer's published terms; what the bank does not publish is said so.
class _NextCardSection extends ConsumerWidget {
  const _NextCardSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final input = ref.watch(plannerInputProvider).value;
    final plan = ref.watch(churnPlanProvider).value;
    if (input == null) return const SizedBox.shrink();
    final today = DateTime.now();
    final day = DateTime(today.year, today.month, today.day);

    if (plan == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader('Your next card'),
          // Inset to the page gutter like every other card on the tab; it
          // used to run to the screen edge with its text 12pt in.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: SurfaceCard(
              key: const Key('planner_needs_spend'),
              padding: const EdgeInsets.all(Space.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'See which card to apply for next',
                    style: context.tt.titleMedium,
                  ),
                  const SizedBox(height: Space.xs),
                  Text(
                    'Pulse needs two full months of your spending, or a figure '
                    'from you, to know which welcome bonuses you can reach.',
                    style: context.tt.bodySmall!.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: Space.md),
                  PrimaryButton(
                    label: 'Enter my monthly spend',
                    expand: false,
                    onPressed: () => showPulseSheet<void>(
                      context,
                      builder: (_) => const _SpendSheet(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Your next card'),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            0,
            Space.gutter,
            Space.sm,
          ),
          child: Text(
            'In this order, each card starts when the last one\'s minimum '
            'spend is done. Based on about ${_aed(plan.monthlySpendMinor)} '
            'a month ${input.fromHistory ? 'from your spending' : 'you entered'}.',
            style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
          ),
        ),
        if (plan.steps.isEmpty)
          const EmptyState(
            icon: Icons.event_busy_outlined,
            title: 'No card fits right now',
            message:
                'None of the open bonuses can be reached with your spend and '
                'limits. The list below says why.',
          )
        else
          RowGroup(
            children: [
              for (final (i, s) in plan.steps.indexed)
                ListRow(
                  key: Key('plan-step-${s.offer.card.id}'),
                  title:
                      '${i + 1}. ${s.offer.card.issuer} ${s.offer.card.name}',
                  subtitle: [
                    _stepWhen(s, day),
                    if (s.spendTargetMinor != null && s.spendDoneBy != null)
                      'spend ${_aed(s.spendTargetMinor!)} by ${_d.format(s.spendDoneBy!)}',
                    if (s.bonusLandsBy != null)
                      'bonus by ${_d.format(s.bonusLandsBy!)}',
                  ].join(' · '),
                  trailing: s.netValueAed == null
                      ? null
                      : Text(
                          '~${Money.aed(s.netValueAed!, decimals: false)}',
                          style: context.tt.titleSmall,
                        ),
                  chevron: true,
                  onTap: () => showPulseSheet<void>(
                    context,
                    builder: (_) => PlanStepSheet(s.offer.card.id),
                  ),
                ),
            ],
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.sm,
            Space.gutter,
            0,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  plan.steps.isEmpty
                      ? ''
                      : 'Worth about ${Money.aed(plan.totalNetValueAed, decimals: false)} '
                            'after first-year fees.',
                  style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
                ),
              ),
              TextAction(
                'Change spend',
                onTap: () => showPulseSheet<void>(
                  context,
                  builder: (_) => _SpendSheet(current: plan.monthlySpendMinor),
                ),
              ),
            ],
          ),
        ),
        if (plan.skipped.isNotEmpty) ...[
          const SectionHeader('Not for you right now'),
          RowGroup(
            children: [
              for (final k in plan.skipped.take(8))
                ListRow(
                  key: Key('plan-skip-${k.offer.card.id}'),
                  title: '${k.offer.card.issuer} ${k.offer.card.name}',
                  subtitle: blockerText(k.blocker),
                ),
            ],
          ),
        ],
        const SizedBox(height: Space.md),
        const SectionHeader('All open offers'),
      ],
    );
  }
}

/// One planned card: dates, fees, when it is safe to cancel, and the source.
class PlanStepSheet extends ConsumerWidget {
  const PlanStepSheet(this.cardId, {super.key});
  final String cardId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final plan = ref.watch(churnPlanProvider).value;
    final s = plan?.steps.where((x) => x.offer.card.id == cardId).firstOrNull;
    if (plan == null || s == null) return const SizedBox.shrink();
    final o = s.offer;
    Widget line(String k, String v, {Color? color, Key? key}) => Padding(
      key: key,
      padding: const EdgeInsets.symmetric(vertical: Space.xs + 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              k,
              style: context.tt.bodyMedium!.copyWith(color: c.textSecondary),
            ),
          ),
          Expanded(
            child: Text(
              v,
              style: context.tt.bodyMedium!.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
    final dbr = plan.dbr;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(Space.gutter),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${o.card.issuer} ${o.card.name}', style: context.tt.titleLarge),
          const SizedBox(height: Space.md),
          Text(o.text, style: context.tt.bodyLarge),
          const SizedBox(height: Space.md),
          line('Apply', _d.format(s.applyOn)),
          if (o.validUntil != null) line('Apply by', _d.format(o.validUntil!)),
          if (s.spendTargetMinor != null)
            line(
              'Spend',
              '${_aed(s.spendTargetMinor!)}'
                  '${s.spendDoneBy == null ? '' : ' by ${_d.format(s.spendDoneBy!)}'}'
                  '${s.daysToQualify == null ? '' : ' (about ${counted(s.daysToQualify!, 'day')} of your spending)'}',
            ),
          line(
            'Bonus lands',
            s.bonusLandsBy == null
                ? 'The bank does not publish the date'
                : 'By ${_d.format(s.bonusLandsBy!)}',
          ),
          line(
            'First-year fees',
            s.firstYearFeeMinor == 0 ? 'None' : _aed(s.firstYearFeeMinor),
          ),
          if (s.netValueAed != null)
            line(
              'You keep',
              '~${Money.aed(s.netValueAed!, decimals: false)} after fees',
            ),
          if (s.feeAnniversary != null)
            line(
              'Fee returns',
              'Year two costs ${_aed(o.card.annualFeeMinor)}. Decide before '
                  '${_d.format(s.feeAnniversary!)}.',
              color: c.warning,
            ),
          line(
            'Safe to cancel',
            s.cancel.earliest == null
                ? s.cancel.text
                : 'Not before ${_d.format(s.cancel.earliest!)}. ${s.cancel.text}',
            key: const Key('plan_cancel'),
          ),
          for (final n in s.notes) ...[
            line('The bank says', '${n.text}\n"${n.quote}"'),
            TextAction(
              'Open the bank\'s terms',
              onTap: () => launchUrl(
                Uri.parse(n.sourceUrl),
                mode: LaunchMode.externalApplication,
              ),
            ),
          ],
          if (dbr != null && dbr.headroomMinor != null)
            line(
              'Debt burden',
              dbr.extraCardLimitMinor == null || dbr.extraCardLimitMinor! <= 0
                  ? 'No room for more limit'
                  : 'Room for about ${_aed(dbr.extraCardLimitMinor!)} more '
                        'limit (estimate: the CBUAE does not publish the share '
                        'of a limit it counts, ${cardShareOfLimitPct.toStringAsFixed(0)}% is assumed)',
            )
          else
            line('Debt burden', 'Add your salary to check your room.'),
          line(
            'Source',
            '${evidenceLabel(o)}'
                '${o.checkedOn == null ? '' : ', checked ${_d.format(o.checkedOn!)}'}',
          ),
          for (final cv in s.caveats) line('Note', cv, color: c.warning),
          const SizedBox(height: Space.md),
          if (o.sourceUrl != null)
            TextAction(
              'Open the source',
              onTap: () => launchUrl(
                Uri.parse(o.sourceUrl!),
                mode: LaunchMode.externalApplication,
              ),
            ),
          if (s.cancel.sourceUrl != null)
            TextAction(
              'Open the cancellation terms',
              onTap: () => launchUrl(
                Uri.parse(s.cancel.sourceUrl!),
                mode: LaunchMode.externalApplication,
              ),
            ),
        ],
      ),
    );
  }
}

class _SpendSheet extends ConsumerStatefulWidget {
  const _SpendSheet({this.current});
  final int? current;

  @override
  ConsumerState<_SpendSheet> createState() => _SpendSheetState();
}

class _SpendSheetState extends ConsumerState<_SpendSheet> {
  late final _ctrl = TextEditingController(
    text: widget.current == null ? '' : '${widget.current! ~/ 100}',
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  double? get _v {
    final a = double.tryParse(_ctrl.text.trim().replaceAll(',', ''));
    return (a == null || a <= 0 || !a.isFinite) ? null : a;
  }

  @override
  Widget build(BuildContext context) {
    return SheetScaffold(
      title: 'Your monthly card spend',
      subtitle:
          'About how much you put on cards in a month. Stays on this phone.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('planner_spend'),
            controller: _ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              hintText: 'Monthly spend',
              prefixIcon: CurrencyPrefix('AED'),
              prefixIconConstraints: kCurrencyPrefixConstraints,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.xl),
          PrimaryButton(
            label: 'Save',
            onPressed: _v == null
                ? null
                : () async {
                    await ref
                        .read(plannerSpendOverrideProvider.notifier)
                        .set((_v! * 100).round());
                    if (context.mounted) Navigator.of(context).pop();
                  },
          ),
          if (widget.current != null) ...[
            const SizedBox(height: Space.sm),
            Center(
              child: TextAction(
                'Use my real spending',
                onTap: () async {
                  await ref
                      .read(plannerSpendOverrideProvider.notifier)
                      .set(null);
                  if (context.mounted) Navigator.of(context).pop();
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}
