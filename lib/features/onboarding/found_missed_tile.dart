import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/found_missed.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/everything_found_providers.dart';
import '../../data/models.dart';

/// "AED X left on the table" beside where-you-spent-most (#337): what the
/// best card the person holds would have added over the found payments.
/// Shown only when that is more than zero and two or more of their cards
/// earn something; otherwise nothing at all, never a placeholder figure.
/// Tap explains the top three categories.
class MissedCashbackTile extends ConsumerWidget {
  const MissedCashbackTile({super.key, required this.lookbackDays});
  final int lookbackDays;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final missed = ref.watch(foundMissedProvider).value ?? FoundMissed.none;
    if (!missed.show) return const SizedBox.shrink();
    final c = context.pc;
    final top = missed.categories.take(3).map((m) => m.categoryLabel).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.sm,
        Space.gutter,
        0,
      ),
      child: Semantics(
        button: true,
        child: SurfaceCard(
          key: const Key('found-missed'),
          padding: const EdgeInsets.all(Space.md),
          onTap: () => showPulseSheet<void>(
            context,
            builder: (_) =>
                MissedCashbackSheet(missed: missed, lookbackDays: lookbackDays),
          ),
          child: Row(
            children: [
              IconWell(Icons.savings_rounded, color: c.warning, size: 36),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${Money.fmt(missed.totalMinor / 100, missed.currency, decimals: false)} '
                      'left on the table',
                      key: const Key('found-missed-total'),
                      style: context.tt.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Another card of yours earns more on ${_list(top)}.'
                      '${missed.estimated ? ' Estimate from card terms.' : ''}',
                      style: context.tt.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.sm),
              Icon(Icons.chevron_right_rounded, color: c.textTertiary),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Groceries", "Groceries and Dining", "Groceries, Dining and Fuel".
String _list(List<String> xs) => switch (xs.length) {
  0 => 'some payments',
  1 => xs.first,
  _ => '${xs.sublist(0, xs.length - 1).join(', ')} and ${xs.last}',
};

/// Where the cashback went: the top three categories, each with the card
/// that would have earned more.
class MissedCashbackSheet extends StatelessWidget {
  const MissedCashbackSheet({
    super.key,
    required this.missed,
    required this.lookbackDays,
  });
  final FoundMissed missed;
  final int lookbackDays;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final top = missed.categories.take(3).toList();
    final rest = missed.categories.skip(3).toList();
    final restMinor =
        missed.totalMinor - top.fold<int>(0, (a, m) => a + m.missedMinor);
    // The lines add up to the total above them, "Other" included (#733).
    final shown = Money.wholeLines([
      for (final m in top) m.missedMinor / 100,
      if (restMinor > 0) restMinor / 100,
    ]);
    return SheetScaffold(
      title: 'Where the cashback went',
      subtitle:
          'In the last $lookbackDays days, paying with the best card you hold '
          'would have earned '
          '${Money.fmt(missed.totalMinor / 100, missed.currency, decimals: false)} more.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RowGroup(
            padding: EdgeInsets.zero,
            indent: ListRow.leadingInset,
            children: [
              for (final (i, m) in top.indexed)
                ListRow(
                  key: Key('found-missed-${m.categoryId}'),
                  leading: CategoryIcon(
                    SpendCategory.byId(m.categoryId) ??
                        SpendCategory.custom(m.categoryId, m.categoryLabel),
                  ),
                  title: m.categoryLabel,
                  subtitle:
                      '${m.payments == 1 ? '1 payment' : '${m.payments} payments'}'
                      ' · ${m.bestTitle} earns more',
                  stackTrailingOnLargeText: true,
                  trailing: Text(
                    Money.fmt(shown[i], missed.currency, decimals: false),
                    style: PulseTheme.amount(c.textPrimary),
                  ),
                ),
              if (restMinor > 0)
                ListRow(
                  key: const Key('found-missed-rest'),
                  leading: CategoryIcon(SpendCategory.other),
                  title: 'Other',
                  subtitle: rest.length == 1
                      ? rest.single.categoryLabel
                      : '${rest.length} more categories',
                  stackTrailingOnLargeText: true,
                  trailing: Text(
                    Money.fmt(shown.last, missed.currency, decimals: false),
                    style: PulseTheme.amount(c.textPrimary),
                  ),
                ),
            ],
          ),
          const SizedBox(height: Space.md),
          Text(
            missed.estimated
                ? 'Worked out on this phone from your cards\' published '
                      'reward terms, which Pulse has not checked with the '
                      'bank. Caps count as they stood at the time.'
                : 'Worked out on this phone from your cards\' reward terms. '
                      'Caps count as they stood at the time.',
            style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}
