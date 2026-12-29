import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/spend_report.dart';
import '../../core/icons/category_tint.dart';
import '../../core/router/router.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/home_currency_providers.dart';
import '../../data/last_month_offer.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/recurring_providers.dart';
import '../auth/session.dart';

/// "Where last month went" by category, in Reports' own figures and colours,
/// with the way into Reports (#729).
class LastMonthCard extends ConsumerWidget {
  const LastMonthCard(this.spend, {super.key, this.keep = 5, this.onHide});
  final LastMonthSpend spend;

  /// Categories named; the rest are one "Other" row.
  final int keep;

  /// Set where the card is an offer that can be put away.
  final VoidCallback? onHide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final cats = ref.watch(categoriesProvider).value ?? SpendCategory.defaults;
    String labelOf(String id) =>
        cats.where((x) => x.id == id).firstOrNull?.label ??
        SpendCategory.byId(id)?.label ??
        'Other';
    String day(CalDate d) =>
        DateFormat('d MMM').format(DateTime(d.year, d.month, d.day));
    final month = DateFormat('MMMM')
        .format(DateTime(spend.month.year, spend.month.month));
    final shown = foldSmall(spend.slices, keep: keep, minShare: 0);
    final total = spend.totalMinor;
    final tints = distinctCategoryColors([
      for (final s in shown) s.id,
    ], dark: c.isDark);
    final n = spend.count;
    // Reports' figures are in the home currency (#583).
    final ccy = ref.watch(homeCurrencyProvider).code;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.lg,
        Space.gutter,
        0,
      ),
      child: SurfaceCard(
        key: const Key('last-month'),
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    spend.isLast
                        ? 'Where last month went'
                        : 'Where $month went',
                    key: const Key('last-month-title'),
                    style: context.tt.titleMedium,
                  ),
                  const SizedBox(height: Space.xs),
                  Text(
                    '${day(spend.range.start)} to ${day(spend.range.end)} · '
                    '${Money.fmt(total / 100, ccy, decimals: false)} in the '
                    '${n == 1 ? 'one payment' : '$n payments'} Pulse has read',
                    key: const Key('last-month-total'),
                    style: context.tt.bodySmall!.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Space.xs),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.lg),
              child: Column(
                children: [
                  for (final s in shown)
                    ListRow(
                      key: Key('last-month-${s.id}'),
                      dense: true,
                      leading: Dot(tints[s.id] ?? c.seriesOther, size: 10),
                      title: labelOf(s.id),
                      subtitle:
                          '${(s.totalMinor / total * 100).round()}% of spend',
                      stackTrailingOnLargeText: true,
                      trailing: Text(
                        Money.fmt(s.totalMinor / 100, ccy, decimals: false),
                        style: PulseTheme.amount(c.textPrimary, size: 15),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.lg),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: Space.md,
                children: [
                  TextAction(
                    'Open Reports',
                    key: const Key('last-month-reports'),
                    onTap: () {
                      Haptics.tap();
                      ref
                          .read(reportSpanProvider.notifier)
                          .set(ReportSpan.month);
                      ref.read(reportEndProvider.notifier).set(spend.month);
                      context.push(Routes.reports);
                      // Seen: an offer does not come back for this month.
                      onHide?.call();
                    },
                  ),
                  if (onHide != null)
                    TextAction(
                      'Hide',
                      key: const Key('last-month-hide'),
                      color: c.textSecondary,
                      onTap: onHide,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The card as an offer on Home and on the statements screen: there after a
/// statement or the first text scan brought payments in, until it is hidden
/// or opened.
class LastMonthOffer extends ConsumerWidget {
  const LastMonthOffer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(sessionProvider).demo) return const SizedBox.shrink();
    final spend = ref.watch(lastMonthOfferProvider).value;
    if (spend == null) return const SizedBox.shrink();
    return LastMonthCard(
      spend,
      keep: 3,
      onHide: () => hideLastMonthOffer(ref, spend.month),
    );
  }
}
