import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/recurring_plan.dart' show RecChoice;
import '../../core/engine/subscriptions.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart' show SpendCategory;
import '../../data/providers.dart' show remindersProvider;
import '../../data/recurring_providers.dart';
import '../transactions/paid_with.dart' show knownPaidWithLabel;
import 'recurring_detail_sheet.dart';
import 'recurring_screen.dart';
import 'subscription_edit_sheet.dart';

String flagText(SubItem i) {
  final c = i.candidate;
  final parts = <String>[
    if (i.flags.contains(SubFlag.trialEnded))
      'Trial ended, now full price'
    else if (i.flags.contains(SubFlag.newSub))
      'New, first charge ${dayLabel(c!.lastOn)}'
    else if (i.flags.contains(SubFlag.priceRise))
      'Price went up ${i.series!.priceIncrease!.pct.toStringAsFixed(0)}%'
    else if (i.flags.contains(SubFlag.overlap))
      'You also pay for ${i.overlapWith}'
    else if (i.flags.contains(SubFlag.forgotten))
      'Still using it?',
    'renews ${dayLabel(i.nextOn)}',
    cadenceLabel(i.cadence).toLowerCase(),
  ];
  return parts.join(' · ');
}

/// Every subscription in one flat list, the ones that need a look first.
class SubscriptionsList extends ConsumerWidget {
  const SubscriptionsList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final radar = ref.watch(subRadarProvider).value;
    final billed = ref.watch(subBilledToProvider).value;
    String subtitleOf(SubItem i) {
      final b = billedToId(billed, i.key, accountId: i.series?.accountId);
      final label = b == null ? null : knownPaidWithLabel(ref, b.$1, b.$2);
      return label == null ? flagText(i) : '${flagText(i)} · $label';
    }

    if (radar == null) return const SkeletonList(rows: 3);
    if (radar.items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: Space.xl),
        child: EmptyState(
          icon: Icons.autorenew_rounded,
          title: 'No subscriptions yet',
          message:
              'Netflix, Spotify, a gym and the like show up here after a charge or two, '
              'with a reminder before each renewal.',
          action: PrimaryButton(
            label: 'Add a subscription',
            key: const Key('subs_add_empty'),
            expand: false,
            onPressed: () => showSubscriptionEditor(context),
          ),
        ),
      );
    }
    return Column(
      key: const Key('subs_list'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Space.md),
        HeroNumber(
          label: 'Subscriptions a month',
          value: radar.monthlyMinor / 100,
          caption:
              '${Money.aed(radar.yearlyMinor / 100, decimals: false)} a year across ${radar.items.length}',
        ),
        RowGroup(
          indent: ListRow.leadingInset,
          children: [
            for (final i in radar.items)
              ListRow(
                key: Key('sub_${i.key}'),
                // Identity first: the merchant's logo/monogram always shows;
                // "needs a look" is a small badge on it, never a replacement
                // (a column of warning icons says nothing about who charges).
                leading: _SubMark(i),
                title: i.merchant,
                subtitle: subtitleOf(i),
                subtitleColor: i.needsLook ? c.warning : null,
                trailing: Text(
                  Money.aed(i.amountMinor / 100, decimals: false),
                  style: PulseTheme.amount(c.textPrimary),
                ),
                chevron: true,
                onTap: () => i.series != null
                    ? showRecurringDetail(context, i.series!)
                    : showSubCandidate(context, i),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.lg,
            Space.gutter,
            0,
          ),
          child: Text(
            'Pulse reminds you a few days before each renewal. Found on this phone from your payments.',
            style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
          ),
        ),
      ],
    );
  }
}

/// A first charge or a trial that turned paid: one tap to keep or hide it.
Future<void> showSubCandidate(BuildContext context, SubItem i) =>
    showPulseSheet<void>(context, builder: (_) => _CandidateSheet(i));

class _CandidateSheet extends ConsumerWidget {
  const _CandidateSheet(this.item);
  final SubItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final cand = item.candidate!;
    Future<void> choose(RecChoice v) async {
      await ref
          .read(recurringChoicesProvider.notifier)
          .chooseKey(cand.key, cand.merchant, v);
      if (v == RecChoice.confirmed) {
        // Ask once, at the moment the user wants reminders.
        await ref.read(remindersProvider).requestPermission();
      }
      await ref.read(rescheduleSubscriptionRemindersProvider)();
      if (context.mounted) Navigator.of(context).pop();
    }

    return SheetScaffold(
      title: cand.merchant,
      subtitle: cand.trialEnded
          ? 'Your trial ended and the full price started'
          : 'A new subscription',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            Money.aed(cand.amountMinor / 100, decimals: false),
            style: PulseTheme.amount(c.textPrimary, size: 32),
          ),
          const SizedBox(height: Space.xs),
          Text(
            'Charged ${dayLabel(cand.lastOn)}. Next around ${dayLabel(cand.nextOn)}, '
            '${cadenceLabel(cand.cadence).toLowerCase()}. Pulse will remind you before.',
            style: context.tt.bodyMedium,
          ),
          const SizedBox(height: Space.xl),
          PrimaryButton(
            key: const Key('sub_keep'),
            label: 'Yes, remind me',
            onPressed: () => choose(RecChoice.confirmed),
          ),
          const SizedBox(height: Space.sm),
          PrimaryButton(
            secondary: true,
            label: 'Not a subscription',
            onPressed: () => choose(RecChoice.ignored),
          ),
        ],
      ),
    );
  }
}

/// Merchant mark with an optional needs-a-look badge tucked at its corner,
/// clear of the title text.
class _SubMark extends StatelessWidget {
  const _SubMark(this.item);
  final SubItem item;
  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final mark = MerchantMark.showsMonogram(item.merchant, SpendCategory.other)
        ? MerchantMark(merchant: item.merchant, category: SpendCategory.other)
        : const IconWell(Icons.autorenew_rounded);
    if (!item.needsLook) return mark;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        mark,
        Positioned(
          right: -3,
          bottom: -3,
          child: Container(
            key: const Key('sub_needs_look_badge'),
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              color: c.warning,
              shape: BoxShape.circle,
              border: Border.all(color: c.surface, width: 1.5),
            ),
            child: const Icon(
              Icons.priority_high_rounded,
              size: 9,
              color: Color(0xFF1A1A1A),
            ),
          ),
        ),
      ],
    );
  }
}
