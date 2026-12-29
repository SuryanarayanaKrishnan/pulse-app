import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/utils/plural.dart';
import '../../core/engine/dates.dart' show toDubaiDate;
import '../../core/router/router.dart';
import '../../core/utils/app_clock.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/why_number.dart';
import '../tour/intro/intro_marks.dart';
import '../transactions/payment_amount.dart';
import '../transactions/tx_detail_sheet.dart';

IconData evidenceIcon(Evidence e) => switch (e) {
  Evidence.sms => Icons.sms_rounded,
  Evidence.shortcut => Icons.apple,
  Evidence.wallet => Icons.account_balance_wallet_rounded,
  Evidence.statement => Icons.description_rounded,
  Evidence.email => Icons.mail_rounded,
  Evidence.manual => Icons.edit_rounded,
};

/// Opens "Why this number" for a figure. [build] works the figure out from
/// the live ledger, so it always matches what the screen shows.
Future<void> showWhySheet(
  BuildContext context,
  WhyBreakdown Function(List<Transaction> all) build, {
  String? activityCategory,
}) {
  noteIntroFact(context, IntroFact.openedWhy);
  return showPulseSheet<void>(
    context,
    full: true,
    builder: (_) => WhySheet(figure: build, activityCategory: activityCategory),
  );
}

/// "Why this number" for the month's spending, or one category of it.
void showWhySpent(
  BuildContext context,
  double total, {
  SpendCategory? category,
}) {
  final today = toDubaiDate(AppClock.now());
  final payday =
      ProviderScope.containerOf(context).read(payCycleProvider).value?.payday ??
      1;
  showWhySheet(
    context,
    (all) => whySpent(
      all,
      today: today,
      payday: payday,
      total: total,
      categoryId: category?.id,
      categoryLabel: category == null ? null : 'Spent on ${category.label}',
    ),
    activityCategory: category?.id,
  );
}

class WhySheet extends ConsumerWidget {
  const WhySheet({super.key, required this.figure, this.activityCategory});
  final WhyBreakdown Function(List<Transaction> all) figure;

  /// Adds a "See in Activity" link filtered to this category.
  final String? activityCategory;

  static const _maxRows = 60;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final txs = ref.watch(transactionsProvider);
    return AsyncView<List<Transaction>>(
      value: txs,
      onRetry: () => ref.invalidate(transactionsProvider),
      builder: (all) {
        final w = figure(all);
        final shown = w.lines.take(_maxRows).toList();
        final sources = w.bySource;
        return ListView(
          key: const Key('why_sheet'),
          padding: const EdgeInsets.fromLTRB(0, Space.lg, 0, Space.xxxl),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Why this number', style: context.tt.bodyMedium),
                  const SizedBox(height: Space.xs),
                  Text(w.title, style: context.tt.titleLarge),
                  const SizedBox(height: Space.sm),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${w.estimate ? 'About ' : ''}${Money.fmt(w.total, w.unit)}',
                      key: const Key('why_total'),
                      style: PulseTheme.amount(c.textPrimary, size: 34),
                    ),
                  ),
                  if (w.note != null) ...[
                    const SizedBox(height: Space.sm),
                    Text(
                      w.note!,
                      style: context.tt.bodySmall!.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (sources.isNotEmpty) ...[
              const SectionHeader('Where it came from'),
              const SizedBox(height: Space.sm),
              SummaryGrid(
                tiles: [
                  for (final s in sources)
                    SummaryTile(
                      icon: evidenceIcon(s.evidence),
                      label: s.evidence.label,
                      value: Money.fmt(s.amount, w.unit, decimals: false),
                      caption: '${s.count} payment${s.count == 1 ? '' : 's'}',
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.md,
                  Space.gutter,
                  0,
                ),
                child: Text(
                  '${(w.autoShare * 100).round()}% read by Pulse from your '
                  'bank messages and statements'
                  '${w.unreviewed == 0 ? '.' : '; ${w.unreviewed} not yet reviewed.'}',
                  key: const Key('why_auto'),
                  style: context.tt.bodySmall,
                ),
              ),
            ],
            if (w.hasGap)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.md,
                  Space.gutter,
                  0,
                ),
                child: SurfaceCard(
                  key: const Key('why_gap'),
                  padding: const EdgeInsets.all(Space.md),
                  child: Text(
                    '${Money.fmt(w.gap.abs(), w.unit)} of this is not itemised below '
                    '(${w.gap < 0 ? 'the figure is lower: ' : 'the figure is higher: '}'
                    'for example your share of a split).',
                    style: context.tt.bodySmall,
                  ),
                ),
              ),
            SectionHeader(
              w.lines.isEmpty ? 'Payments' : 'Payments (${w.lines.length})',
              action: activityCategory == null ? null : 'See in Activity',
              onAction: activityCategory == null
                  ? null
                  : () {
                      final router = GoRouter.of(context);
                      Navigator.of(context).pop();
                      router.push(
                        '${Routes.activity}?category=$activityCategory',
                      );
                    },
            ),
            if (w.lines.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                child: Text(
                  'No payments behind this yet.',
                  key: const Key('why_empty'),
                  style: context.tt.bodyMedium,
                ),
              )
            else
              RowGroup(
                indent: ListRow.leadingInset,
                children: [
                  for (final l in shown)
                    _Line(l, estimate: w.estimate, unit: w.unit),
                ],
              ),
            if (w.lines.length > shown.length)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.md,
                  Space.gutter,
                  0,
                ),
                child: Text(
                  '${counted(w.lines.length - shown.length, 'older payment')} not shown.',
                  style: context.tt.bodySmall,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.line, {required this.estimate, this.unit = 'AED'});
  final WhyLine line;
  final bool estimate;

  /// The currency [line]'s amount is in: the breakdown's (#583).
  final String unit;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final t = line.tx;
    final e = evidenceOf(t);
    return ListRow(
      leading: MerchantMark.forTx(t),
      title: t.merchant,
      subtitle: [
        DateFormat('d MMM').format(t.date),
        e.long,
        if (!t.reviewed) 'Not reviewed',
        if (line.overCap) 'Over the cap, earns nothing',
      ].join(' · '),
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            Money.fmt(line.amount, unit),
            style: PulseTheme.amount(
              line.overCap ? c.textTertiary : c.textPrimary,
            ),
          ),
          if (estimate)
            Text('of ${paymentAmountPlain(t)}', style: context.tt.bodySmall),
        ],
      ),
      onTap: () =>
          showPulseSheet<void>(context, builder: (_) => TxDetailSheet(tx: t)),
    );
  }
}

/// Opens "Why this number" for a figure built from holdings or cards. [build]
/// reads the live providers and returns null while they load.
Future<void> showWhyTreeSheet(
  BuildContext context,
  WhyTree? Function(WidgetRef ref) build,
) {
  noteIntroFact(context, IntroFact.openedWhy);
  return showPulseSheet<void>(
    context,
    full: true,
    builder: (_) => WhyTreeSheet(figure: build),
  );
}

class WhyTreeSheet extends ConsumerWidget {
  const WhyTreeSheet({super.key, required this.figure});
  final WhyTree? Function(WidgetRef ref) figure;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final w = figure(ref);
    if (w == null) return const SkeletonList(rows: 5, height: 56);
    return ListView(
      key: const Key('why_tree_sheet'),
      padding: const EdgeInsets.fromLTRB(0, Space.lg, 0, Space.xxxl),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Why this number', style: context.tt.bodyMedium),
              const SizedBox(height: Space.xs),
              Text(w.title, style: context.tt.titleLarge),
              const SizedBox(height: Space.sm),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '${w.estimate ? 'About ' : ''}${Money.fmt(w.total, w.unit, decimals: false)}',
                  key: const Key('why_total'),
                  style: PulseTheme.amount(c.textPrimary, size: 34),
                ),
              ),
              if (w.note != null) ...[
                const SizedBox(height: Space.sm),
                Text(
                  w.note!,
                  style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
                ),
              ],
            ],
          ),
        ),
        for (final s in w.sections) ...[
          SectionHeader(
            '${w.negative.contains(s.title) ? 'Minus: ' : ''}${s.title} · '
            '${Money.fmt(s.subtotal, w.unit, decimals: false)}',
          ),
          RowGroup(
            children: [
              for (final r in s.rows)
                ListRow(
                  title: r.title,
                  subtitle: [?r.subtitle, ?r.basis?.label].join(' · '),
                  trailing: Text(
                    Money.fmt(r.amount, w.unit, decimals: false),
                    style: PulseTheme.amount(c.textPrimary),
                  ),
                ),
            ],
          ),
        ],
        if (w.hasGap)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.md,
              Space.gutter,
              0,
            ),
            child: SurfaceCard(
              key: const Key('why_gap'),
              padding: const EdgeInsets.all(Space.md),
              child: Text(
                '${Money.fmt(w.gap.abs(), w.unit)} of the figure is not itemised above.',
                style: context.tt.bodySmall,
              ),
            ),
          ),
        if (w.prices.isNotEmpty) ...[
          SectionHeader(
            w.pricesLive ? 'Prices used' : 'Prices used (saved, not live)',
          ),
          RowGroup(
            children: [
              for (final p in w.prices)
                ListRow(
                  dense: true,
                  title: p.name,
                  subtitle:
                      '${p.source} · ${DateFormat('d MMM, HH:mm').format(p.updatedAt)}',
                  trailing: Text(
                    p.value,
                    style: PulseTheme.amount(c.textPrimary, size: 15),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
