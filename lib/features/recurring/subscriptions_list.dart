import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart' show CalDate;
import '../../core/engine/recurring_plan.dart' show RecChoice;
import '../../core/engine/sub_watch.dart';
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
import '../../data/home_currency_providers.dart';

/// Amounts are in [ccy], the home currency subscriptions are kept in (#583).
String flagText(SubItem i, [String ccy = 'AED']) {
  final c = i.candidate;
  final parts = <String>[
    if (i.flags.contains(SubFlag.trialEnded))
      'Trial ended, now full price'
    else if (i.flags.contains(SubFlag.newSub))
      'New, first charge ${dayLabel(c!.lastOn)}'
    else if (i.flags.contains(SubFlag.priceRise))
      'Price went up ${i.series!.priceIncrease!.pct.toStringAsFixed(0)}%'
    else if (i.flags.contains(SubFlag.priceChange) && i.priceWasMinor != null)
      'Renews at ${_aed(i.amountMinor, ccy)}, was ${_aed(i.priceWasMinor!, ccy)}'
    else if (i.flags.contains(SubFlag.overlap))
      'You also pay for ${i.overlapWith}'
    else if (i.flags.contains(SubFlag.forgotten))
      'Still using it?',
    'renews ${dayLabel(i.nextOn)}',
    cadenceLabel(i.cadence).toLowerCase(),
  ];
  return parts.join(' · ');
}

/// In the home currency [ccy], like every subscription figure (#583).
String _aed(int minor, String ccy) =>
    Money.fmt(minor / 100, ccy, decimals: minor % 100 != 0);

/// Every subscription in one flat list, the ones that need a look first.
class SubscriptionsList extends ConsumerWidget {
  const SubscriptionsList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ccy = ref.watch(homeCurrencyProvider).code;
    final c = context.pc;
    final radar = ref.watch(subRadarProvider).value;
    final billed = ref.watch(subBilledToProvider).value;
    final watches = ref.watch(subWatchesProvider).value ?? const <SubWatch>[];
    final headsUp = ref.watch(renewalHeadsUpProvider).value ?? true;
    final today = ref.watch(recurringTodayProvider);
    String? cardOf(SubItem i) {
      final b = billedToId(billed, i.key, accountId: i.series?.accountId);
      return b == null ? null : knownPaidWithLabel(ref, b.$1, b.$2);
    }

    String subtitleOf(SubItem i) {
      final label = cardOf(i);
      return label == null ? flagText(i, ccy) : '${flagText(i, ccy)} · $label';
    }

    void open(SubItem i) => i.series != null
        ? showRecurringDetail(context, i.series!)
        : showSubCandidate(context, i);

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
          currency: ccy,
          caption:
              '${Money.fmt(radar.yearlyMinor / 100, ccy, decimals: false)} a year across ${radar.items.length}',
        ),
        for (final w in watches)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.md,
              Space.gutter,
              0,
            ),
            child: _WatchCard(
              w,
              items: radar.items,
              cardLabel: (id) => knownPaidWithLabel(ref, id, ''),
              onOpen: open,
            ),
          ),
        if (upcomingRenewals(radar, today: today) case final soon
            when soon.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.md,
              Space.gutter,
              0,
            ),
            child: _UpcomingCard(
              soon.take(3).toList(),
              today: today,
              cardOf: cardOf,
              onOpen: open,
            ),
          ),
        const SizedBox(height: Space.sm),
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
                  Money.fmt(i.amountMinor / 100, ccy, decimals: false),
                  style: PulseTheme.amount(c.textPrimary),
                ),
                chevron: true,
                onTap: () => open(i),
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
            headsUp
                ? 'Pulse reminds you 3 days before each renewal, a week before yearly ones. Found on this phone from your payments.'
                : 'Renewal heads-up is off in Settings. Found on this phone from your payments.',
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
    final ccy = ref.watch(homeCurrencyProvider).code;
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
          // Identity first, the same mark as its row in the list (#338).
          if (MerchantMark.showsMonogram(
            cand.merchant,
            SpendCategory.other,
          )) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: MerchantMark(
                merchant: cand.merchant,
                category: SpendCategory.other,
                size: 48,
              ),
            ),
            const SizedBox(height: Space.md),
          ],
          Text(
            Money.fmt(cand.amountMinor / 100, ccy, decimals: false),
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
            child: Icon(Icons.priority_high_rounded, size: 9, color: c.surface),
          ),
        ),
      ],
    );
  }
}

/// "renews today", "renews tomorrow", "renews 19 Dec".
String _renewsWhen(CalDate on, CalDate today) => switch (on.daysSince(today)) {
  0 => 'renews today',
  1 => 'renews tomorrow',
  _ => 'renews ${dayLabel(on)}',
};

/// One calm card for a pair the watch found: "You pay for both Spotify and
/// Anghami", what the two cost a year, and "Keep both" to put it away.
/// Nothing here cancels anything: tapping opens the subscription, where
/// "How to stop it" says how.
class _WatchCard extends ConsumerWidget {
  const _WatchCard(
    this.watch, {
    required this.items,
    required this.cardLabel,
    required this.onOpen,
  });
  final SubWatch watch;
  final List<SubItem> items;
  final String? Function(String cardId) cardLabel;
  final void Function(SubItem item) onOpen;

  String _body(String ccy) {
    final year =
        '${Money.fmt(watch.yearlyMinor / 100, ccy, decimals: false)} a year together';
    switch (watch.kind) {
      case WatchKind.overlap:
        return 'Two ${watch.group} plans, $year. Keep both if you use both.';
      case WatchKind.twoPlans:
        final [a, b] = watch.cadences;
        final plans = a == b
            ? 'Two ${cadenceLabel(a).toLowerCase()} plans at '
                  '${_aed(watch.amountsMinor[0], ccy)} and ${_aed(watch.amountsMinor[1], ccy)}'
            : 'A ${cadenceLabel(a).toLowerCase()} and a '
                  '${cadenceLabel(b).toLowerCase()} plan';
        return '$plans, $year.';
      case WatchKind.twoCards:
        final names = [
          for (final id in watch.cardIds) cardLabel(id) ?? 'another card',
        ];
        return 'Charged to ${names[0]} and ${names[1]}, about $year.';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final first = items.where((i) => watch.keys.contains(i.key)).firstOrNull;
    return SurfaceCard(
      key: Key('sub_watch_${watch.id}'),
      onTap: first == null ? null : () => onOpen(first),
      padding: const EdgeInsets.fromLTRB(
        Space.lg,
        Space.md,
        Space.sm,
        Space.xs,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: Space.xs),
            child: IconWell(Icons.layers_outlined, color: c.accent),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(watch.title, style: context.tt.titleSmall),
                const SizedBox(height: Space.xs),
                Text(
                  _body(ref.watch(homeCurrencyProvider).code),
                  style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextAction(
                    'Keep both',
                    key: Key('sub_watch_keep_${watch.id}'),
                    onTap: () => ref
                        .read(subWatchDismissedProvider.notifier)
                        .keepBoth(watch.id),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The next renewals, two weeks ahead at most: when, what, and the card
/// each will hit. A compact card above the list, which still holds every
/// row.
class _UpcomingCard extends ConsumerWidget {
  const _UpcomingCard(
    this.items, {
    required this.today,
    required this.cardOf,
    required this.onOpen,
  });
  final List<SubItem> items;
  final CalDate today;
  final String? Function(SubItem item) cardOf;
  final void Function(SubItem item) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ccy = ref.watch(homeCurrencyProvider).code;
    final c = context.pc;
    return SurfaceCard(
      key: const Key('subs_upcoming'),
      padding: const EdgeInsets.fromLTRB(
        Space.lg,
        Space.md,
        Space.lg,
        Space.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text('Upcoming renewals', style: context.tt.titleSmall),
          ),
          for (final i in items)
            Pressable(
              key: Key('sub_upcoming_${i.key}'),
              onTap: () => onOpen(i),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.xs),
                  child: Row(
                    children: [
                      // The shop's mark, as on its row below (#338).
                      if (MerchantMark.showsMonogram(
                        i.merchant,
                        SpendCategory.other,
                      )) ...[
                        MerchantMark(
                          merchant: i.merchant,
                          category: SpendCategory.other,
                          size: 28,
                        ),
                        const SizedBox(width: Space.md),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${i.merchant} · ${_renewsWhen(i.nextOn, today)}',
                              style: context.tt.bodyMedium,
                            ),
                            if (cardOf(i) case final card?)
                              Text(
                                card,
                                style: context.tt.bodySmall!.copyWith(
                                  color: c.textTertiary,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (i.amountMinor > 0)
                        Text(
                          Money.fmt(i.amountMinor / 100, ccy, decimals: false),
                          style: PulseTheme.amount(c.textPrimary),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
