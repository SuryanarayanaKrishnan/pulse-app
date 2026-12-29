import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/router.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/text_scale.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/models.dart';

/// "Where you spent most" (#338): this month's top merchants as tiles, each
/// with its own mark (the shop's logo when known, its monogram otherwise),
/// the amount and how many payments.
///
/// Home shows three side by side and a tap opens Activity searched to that
/// merchant. Activity shows up to six in a row that scrolls sideways, and a
/// tap filters the list in place ([onTap], [selected]).
///
/// Shown only once at least two merchants have spending, so a fresh install
/// never leads with one lonely tile. At large text Home's tiles become rows,
/// so names and amounts keep their full size; the sideways row keeps its
/// tiles and makes them wider instead.
class TopMerchantTiles extends StatelessWidget {
  const TopMerchantTiles(
    this.merchants, {
    super.key,
    this.count = 3,
    this.onTap,
    this.selected,
    this.keyPrefix = 'top_merchant_',
    this.sectionKey = const Key('top_merchants'),
    this.currency = 'AED',
  });
  final List<MerchantTotal> merchants;

  /// The currency the totals are in: the home currency (#583).
  final String currency;

  /// How many tiles at most. Three fit side by side; more scroll sideways.
  final int count;

  /// What a tap does; by default Activity opens searched to the merchant.
  final void Function(MerchantTotal m)? onTap;

  /// The merchant the screen is filtered to, drawn as picked.
  final String? selected;
  final String keyPrefix;
  final Key sectionKey;

  static bool hasEnough(List<MerchantTotal> m) =>
      m.where((x) => x.total > 0).length >= 2;

  /// The merchants a tile row shows, biggest first.
  static List<MerchantTotal> topOf(List<MerchantTotal> m, int count) => [
    for (final x in m)
      if (x.total > 0) x,
  ].take(count).toList();

  @override
  Widget build(BuildContext context) {
    final top = topOf(merchants, count);
    if (top.length < 2) return const SizedBox.shrink();
    void open(MerchantTotal m) => onTap != null
        ? onTap!(m)
        : context.go(
            '${Routes.activity}?q=${Uri.encodeQueryComponent(m.merchant)}',
          );
    bool picked(MerchantTotal m) =>
        selected != null && selected!.toLowerCase() == m.merchant.toLowerCase();
    final Widget body;
    if (count > 3) {
      // Sideways: fixed-width tiles, as tall as the tallest one. Wider at
      // large text so a two-line name still fits.
      final scale = MediaQuery.textScalerOf(context)
          .scale(1)
          .clamp(1.0, 1.8)
          .toDouble();
      body = SingleChildScrollView(
        key: const Key('merchant_tiles_row'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < top.length; i++) ...[
                if (i > 0) const SizedBox(width: Space.sm),
                SizedBox(
                  width: 124 * scale,
                  child: _Tile(
                    top[i],
                    width: 124 * scale,
                    key: Key('$keyPrefix${top[i].merchant}'),
                    selected: picked(top[i]),
                    currency: currency,
                    onTap: () => open(top[i]),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    } else if (context.largeText) {
      body = RowGroup(
        indent: ListRow.leadingInset,
        children: [
          for (final m in top)
            ListRow(
              key: Key('$keyPrefix${m.merchant}'),
              leading: MerchantMark(merchant: m.merchant, category: m.category),
              title: m.merchant,
              subtitle: _payments(m.count),
              stackTrailingOnLargeText: true,
              trailing: Text(
                Money.fmt(m.total, currency, decimals: false),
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
              for (var i = 0; i < count; i++) ...[
                if (i > 0) const SizedBox(width: Space.sm),
                Expanded(
                  child: i < top.length
                      ? _Tile(
                          top[i],
                          width:
                              (MediaQuery.sizeOf(context).width -
                                  2 * Space.gutter -
                                  (count - 1) * Space.sm) /
                              count,
                          key: Key('$keyPrefix${top[i].merchant}'),
                          selected: picked(top[i]),
                          currency: currency,
                          onTap: () => open(top[i]),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      );
    }
    return Column(
      key: sectionKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [const SectionHeader('Where you spent most'), body],
    );
  }
}

String _payments(int n) => n == 1 ? '1 payment' : '$n payments';

class _Tile extends StatelessWidget {
  const _Tile(
    this.m, {
    super.key,
    required this.onTap,
    required this.width,
    this.selected = false,
    this.currency = 'AED',
  });
  final MerchantTotal m;
  final String currency;

  /// The tile's outer width (it sits in an IntrinsicHeight row, where a
  /// LayoutBuilder cannot measure it).
  final double width;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final amount = Money.fmt(m.total, currency, decimals: false);
    return Semantics(
      button: true,
      selected: selected,
      label: '${m.merchant}, $amount, ${_payments(m.count)}',
      // The card's own tap is hidden with its words, so the tile carries it.
      onTap: onTap,
      excludeSemantics: true,
      child: SurfaceCard(
        padding: const EdgeInsets.all(Space.md),
        borderColor: selected ? c.accent : null,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MerchantMark(merchant: m.merchant, category: m.category, size: 36),
            const SizedBox(height: Space.sm),
            _WholeWords(
              m.merchant,
              maxWidth: width - 2 * Space.md,
              style: context.tt.bodyMedium!.copyWith(
                fontWeight: FontWeight.w500,
              ),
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

/// A name on up to two lines that never breaks inside a word: at large text
/// in a third of the screen "Carrefour" came out as "Carrefou / r". When the
/// longest word is wider than the tile, the name shrinks just enough to fit.
class _WholeWords extends StatelessWidget {
  const _WholeWords(this.text, {required this.style, required this.maxWidth});
  final String text;
  final TextStyle style;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    var widest = 0.0;
    for (final w in text.split(RegExp(r'\s+'))) {
      final p = TextPainter(
        text: TextSpan(text: w, style: style),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      if (p.width > widest) widest = p.width;
      p.dispose();
    }
    final fit = maxWidth > 0 && widest > maxWidth ? maxWidth / widest : 1.0;
    return Text(
      text,
      style: style,
      textScaler: fit < 1
          ? TextScaler.linear(scaler.scale(1) * fit * .97)
          : scaler,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}
