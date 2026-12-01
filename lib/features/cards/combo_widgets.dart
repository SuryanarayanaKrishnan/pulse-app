import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/freshness.dart';
import '../../core/entitlement/entitlement.dart';
import '../../core/entitlement/plus_gate.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/best_moves.dart';
import '../../data/card_combos.dart';
import '../../data/providers.dart';
import 'freshness_line.dart';

/// "Card combos" for everyone, with or without cards. Free items read in full;
/// Plus items show their title and a lock until the user has Plus.
class CardCombosSection extends ConsumerWidget {
  const CardCombosSection({super.key, this.limit});

  /// Cap on rows shown (the wallet shows a few, the full list opens a sheet).
  final int? limit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final combos = ref.watch(cardCombosProvider).value ?? const [];
    if (combos.isEmpty) return const SizedBox.shrink();
    final shown = limit == null ? combos : combos.take(limit!).toList();
    final names = _catalogNames(ref);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Card combos',
          action: limit != null && combos.length > limit! ? 'See all' : null,
          onAction: () => showAllCombos(context),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            0,
            Space.gutter,
            Space.sm,
          ),
          child: Text(
            'Which card to use where, and what stacks. No cards needed.',
            style: context.tt.bodySmall!.copyWith(
              color: context.pc.textSecondary,
            ),
          ),
        ),
        RowGroup(
          indent: ListRow.leadingInset,
          children: [for (final k in shown) ComboRow(k, names: names)],
        ),
      ],
    );
  }
}

Map<String, String> _catalogNames(WidgetRef ref) {
  final cat = ref.watch(catalogProvider).value ?? const [];
  return {
    for (final c in cat)
      if (c.catalogId != null) c.catalogId!: '${c.issuer} ${c.name}',
  };
}

String cardLabel(String id, Map<String, String> names) =>
    names[id] ??
    id
        .split('-')
        .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');

class ComboRow extends ConsumerWidget {
  const ComboRow(this.combo, {super.key, this.names = const {}});
  final CardCombo combo;
  final Map<String, String> names;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final locked =
        combo.isPlus && !ref.watch(canUseProvider(PlusFeature.nicheIntel));
    return ListRow(
      leading: IconWell(
        locked
            ? Icons.lock_outline_rounded
            : (combo.isWarning
                  ? Icons.error_outline_rounded
                  : Icons.layers_outlined),
        color: locked
            ? c.textTertiary
            : (combo.isWarning ? c.warning : c.accent),
      ),
      title: combo.title,
      subtitle: locked ? 'Niche detail with Plus' : combo.headline,
      trailing: combo.hasSaving
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  Money.aed(combo.annualSavingAed!, decimals: false),
                  style: PulseTheme.amount(c.positive, size: 18),
                ),
                Text('a year', style: context.tt.labelSmall),
                if (locked) const PlusBadge(),
              ],
            )
          : (locked ? const PlusBadge() : null),
      chevron: !locked,
      onTap: () => locked
          ? showPaywall(context, PlusFeature.nicheIntel)
          : showPulseSheet<void>(
              context,
              builder: (_) => ComboDetailSheet(combo, names: names),
            ),
    );
  }
}

class ComboDetailSheet extends StatelessWidget {
  const ComboDetailSheet(this.combo, {super.key, this.names = const {}});
  final CardCombo combo;
  final Map<String, String> names;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    // Long notes (the savings working) scroll rather than overflow the sheet.
    return _OpaqueSheet(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.sm,
            Space.gutter,
            Space.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (combo.hasSaving) ...[
                Text(
                  'You could save',
                  style: context.tt.labelMedium!.copyWith(
                    color: c.textSecondary,
                  ),
                ),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: Money.aed(
                          combo.annualSavingAed!,
                          decimals: false,
                        ),
                        style: PulseTheme.amount(
                          c.positive,
                          size: PulseTheme.heroFigureSize + 8,
                        ),
                      ),
                      TextSpan(
                        text: ' a year',
                        style: context.tt.titleSmall!.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  key: const Key('combo_hero_saving'),
                ),
                const SizedBox(height: Space.xs),
              ],
              Text(combo.title, style: context.tt.titleLarge),
              const SizedBox(height: Space.xs),
              Text(
                combo.confidenceLabel,
                style: context.tt.labelMedium!.copyWith(color: c.textSecondary),
              ),
              const SizedBox(height: Space.xs),
              Consumer(
                builder: (context, ref, _) {
                  final statuses = ref.watch(sourceStatusProvider);
                  return FreshnessLine(
                    comboFreshness(
                      lastConfirmed: combo.lastConfirmed,
                      sourceUrls: combo.sourceUrls,
                      now: DateTime.now(),
                      cardStatuses: [
                        for (final id in combo.cardIds) statuses[id],
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: Space.lg),
              // Worked flows say it in the steps, so no paragraph on top.
              if (combo.steps.isEmpty)
                Text(combo.body, style: context.tt.bodyLarge),
              if (combo.steps.isNotEmpty) ...[
                const SizedBox(height: Space.md),
                Text('How it works', style: context.tt.titleSmall),
                const SizedBox(height: Space.xs),
                for (final (i, s) in combo.steps.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Space.sm),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${i + 1}. ${s.text}',
                          style: context.tt.bodyMedium!.copyWith(
                            color: s.counted ? null : c.textSecondary,
                          ),
                        ),
                        if (!s.counted)
                          Text(
                            'Not counted in the figure: ${s.whyNotCounted ?? 'unproven'}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: context.tt.labelSmall!.copyWith(
                              color: c.warning,
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
              if (combo.hasSaving) ...[
                const SizedBox(height: Space.md),
                Text('How we got there', style: context.tt.titleSmall),
                if (combo.breakdown.isNotEmpty)
                  for (final b in combo.breakdown)
                    Padding(
                      padding: const EdgeInsets.only(top: Space.xs),
                      child: Text(
                        '${b.yearlyAed >= 0 ? '+' : '-'} ${Money.aed(b.yearlyAed.abs(), decimals: false)} a year: ${b.label}',
                        style: context.tt.bodySmall!.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    )
                else if (combo.savingNote != null)
                  Text(
                    combo.savingNote!,
                    style: context.tt.bodySmall!.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
              ],
              const SizedBox(height: Space.lg),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  for (final id in combo.cardIds) Pill(cardLabel(id, names)),
                ],
              ),
              if (combo.validUntil != null) ...[
                const SizedBox(height: Space.md),
                Text(
                  'Applies until ${combo.validUntil!.day}/${combo.validUntil!.month}/${combo.validUntil!.year}.',
                  style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
                ),
              ],
              const SizedBox(height: Space.md),
              Text(
                'Terms change. Check the bank before you apply or pay. Not financial advice.',
                style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opaque rounded surface for a bottom sheet whose route is transparent, with
/// a grabber and room under the home indicator / floating tab bar.
class _OpaqueSheet extends StatelessWidget {
  const _OpaqueSheet({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Container(
      decoration: BoxDecoration(
        color: c.isDark ? c.surface : c.bg,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(Radii.lg),
        ),
      ),
      padding: EdgeInsets.only(
        top: Space.sm,
        bottom: MediaQuery.viewPaddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36,
            height: 5,
            margin: const EdgeInsets.only(bottom: Space.md),
            decoration: BoxDecoration(
              color: c.border,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          Flexible(child: child),
        ],
      ),
    );
  }
}

/// The full list of card combos, biggest saving first. Opening it counts every
/// combo as seen, which clears the "new" badge.
Future<void> showAllCombos(BuildContext context) => showPulseSheet<void>(
  context,
  full: true,
  builder: (_) => const AllCombosSheet(),
);

class AllCombosSheet extends ConsumerStatefulWidget {
  const AllCombosSheet({super.key});
  @override
  ConsumerState<AllCombosSheet> createState() => _AllCombosSheetState();
}

class _AllCombosSheetState extends ConsumerState<AllCombosSheet> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      final combos = ref.read(cardCombosProvider).value ?? const <CardCombo>[];
      ref.read(seenCombosProvider.notifier).markSeen([
        for (final c in combos) c.id,
      ]);
    });
  }

  @override
  Widget build(BuildContext context) {
    final combos = ref.watch(cardCombosProvider).value ?? const [];
    final names = _catalogNames(ref);
    return _OpaqueSheet(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: Space.xxxl),
        children: [
          const SectionHeader('Card combos', top: Space.md),
          RowGroup(
            indent: ListRow.leadingInset,
            children: [for (final k in combos) ComboRow(k, names: names)],
          ),
        ],
      ),
    );
  }
}
