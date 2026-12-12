import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/router.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/text_scale.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/models.dart';

/// "Where you spent most" (#338): this month's top three merchants as tiles,
/// each with its own mark, the amount and how many payments. A tap opens
/// Activity searched to that merchant.
///
/// Shown only once at least two merchants have spending, so a fresh install
/// never leads with one lonely tile. At large text the tiles become rows, so
/// names and amounts keep their full size.
class TopMerchantTiles extends StatelessWidget {
  const TopMerchantTiles(this.merchants, {super.key});
  final List<MerchantTotal> merchants;

  static const _count = 3;

  static bool hasEnough(List<MerchantTotal> m) =>
      m.where((x) => x.total > 0).length >= 2;

  @override
  Widget build(BuildContext context) {
    final top = [
      for (final m in merchants)
        if (m.total > 0) m,
    ].take(_count).toList();
    if (top.length < 2) return const SizedBox.shrink();
    void open(MerchantTotal m) => context.go(
      '${Routes.activity}?q=${Uri.encodeQueryComponent(m.merchant)}',
    );
    final Widget body;
    if (context.largeText) {
      body = RowGroup(
        indent: ListRow.leadingInset,
        children: [
          for (final m in top)
            ListRow(
              key: Key('top_merchant_${m.merchant}'),
              leading: MerchantMark(merchant: m.merchant, category: m.category),
              title: m.merchant,
              subtitle: _payments(m.count),
              stackTrailingOnLargeText: true,
              trailing: Text(
                Money.aed(m.total, decimals: false),
                style: PulseTheme.amount(context.pc.textPrimary),
              ),
              onTap: () => open(m),
            ),
        ],
      );
    } else {
      body = Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < _count; i++) ...[
                if (i > 0) const SizedBox(width: Space.sm),
                Expanded(
                  child: i < top.length
                      ? _Tile(top[i], onTap: () => open(top[i]))
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      );
    }
    return Column(
      key: const Key('top_merchants'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [const SectionHeader('Where you spent most'), body],
    );
  }
}

String _payments(int n) => n == 1 ? '1 payment' : '$n payments';

class _Tile extends StatelessWidget {
  const _Tile(this.m, {required this.onTap});
  final MerchantTotal m;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final amount = Money.aed(m.total, decimals: false);
    return Semantics(
      button: true,
      label: '${m.merchant}, $amount, ${_payments(m.count)}',
      excludeSemantics: true,
      child: SurfaceCard(
        key: Key('top_merchant_${m.merchant}'),
        padding: const EdgeInsets.all(Space.md),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MerchantMark(merchant: m.merchant, category: m.category, size: 36),
            const SizedBox(height: Space.sm),
            Text(
              m.merchant,
              style: context.tt.bodyMedium!.copyWith(
                fontWeight: FontWeight.w500,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const Spacer(),
            const SizedBox(height: Space.xs),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(amount, style: PulseTheme.amount(c.textPrimary)),
            ),
            Text(
              _payments(m.count),
              style: context.tt.bodySmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
