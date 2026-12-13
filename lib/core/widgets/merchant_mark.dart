import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../engine/merchant_monogram.dart';
import '../logos/merchant_domains.dart';
import '../logos/merchant_logos.dart';
import '../theme/tokens.dart';
import 'category_icon.dart';

/// The mark a payment row leads with: the merchant's own monogram, so a list
/// of payments reads merchant by merchant the way a statement does, not as a
/// column of identical category icons.
///
/// Built on the phone from the merchant name ([merchantMonogram]). When the
/// person turns on "Shop logos", a well-known shop shows its real logo
/// instead ([MerchantLogos]), and the initials stay as the fallback while it
/// loads, offline, or when the shop has none. Moves of money between the
/// person's own accounts, card bill payments and rows with no usable name
/// keep their category icon, because there the category says more than a
/// name does.
///
/// The colour is one of the eight validated series colours, fixed per
/// merchant. It is decoration only: the initials carry the identity and the
/// row's title says the name, so the mark is silent to screen readers.
class MerchantMark extends StatelessWidget {
  const MerchantMark({
    super.key,
    required this.merchant,
    required this.category,
    this.ownTransfer = false,
    this.size = 32,
  });

  /// A payment row's mark.
  MerchantMark.forTx(Transaction tx, {Key? key, double size = 32})
    : this(
        key: key,
        merchant: tx.merchant,
        category: tx.category,
        ownTransfer: tx.isOwnTransfer,
        size: size,
      );

  final String merchant;
  final SpendCategory category;
  final bool ownTransfer;
  final double size;

  /// True when this row shows the monogram rather than the category icon.
  static bool showsMonogram(
    String merchant,
    SpendCategory category, {
    bool ownTransfer = false,
  }) =>
      !ownTransfer &&
      !category.isTransfer &&
      merchantMonogram(merchant).initials != '?';

  @override
  Widget build(BuildContext context) {
    if (!showsMonogram(merchant, category, ownTransfer: ownTransfer)) {
      return CategoryIcon.well(category, size: size);
    }
    final domain = merchantLogoDomain(merchant, category);
    if (domain == null) return _monogram(context);
    final logos = MerchantLogos.instance;
    return ListenableBuilder(
      listenable: logos,
      builder: (context, _) {
        final bytes = logos.logoFor(domain);
        if (bytes == null) return _monogram(context);
        return _logo(context, bytes);
      },
    );
  }

  /// A shop's own logo on a white tile, the way wallets and banks show them:
  /// logos are drawn for a light ground, so the tile stays white in the dark
  /// theme too, with a hairline so it keeps its edge on a white page.
  Widget _logo(BuildContext context, Uint8List bytes) {
    final c = context.pc;
    final radius = BorderRadius.circular(size * 0.3);
    return ExcludeSemantics(
      child: Container(
        key: const Key('merchant_logo'),
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: const Color(0xFFFFFFFF),
          borderRadius: radius,
          border: Border.all(color: c.border, width: 0.5),
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Image.memory(
            bytes,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (context, _, _) => _monogram(context),
          ),
        ),
      ),
    );
  }

  Widget _monogram(BuildContext context) {
    final c = context.pc;
    final m = merchantMonogram(merchant);
    final series = c.isDark ? PulseColors.seriesDark : PulseColors.seriesLight;
    final tint = series[m.colourIndex % series.length];
    final fill = tint.withValues(alpha: c.isDark ? 0.30 : 0.20);
    final ink = monogramInk(tint, fill, c);
    return ExcludeSemantics(
      child: Container(
        key: const Key('merchant_mark'),
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(size * 0.3),
        ),
        // The tile is a fixed size, so the letters scale with it, not with
        // the text size setting; the row's title carries the name at full
        // size for anyone who needs it larger.
        child: Text(
          m.initials,
          textScaler: TextScaler.noScaling,
          maxLines: 1,
          style: TextStyle(
            fontSize: size * (m.initials.length > 1 ? 0.36 : 0.44),
            fontWeight: FontWeight.w600,
            letterSpacing: 0,
            height: 1,
            color: ink,
          ),
        ),
      ),
    );
  }
}

/// The letter colour: the series colour itself where it reads at 4.5:1 on
/// the tile over both page surfaces, otherwise the same hue made darker (light
/// theme) or lighter (dark theme) just far enough that it does. It keeps its
/// colour rather than turning grey, and always meets WCAG AA.
Color monogramInk(Color tint, Color fill, PulseColors c) {
  final grounds = [
    Color.alphaBlend(fill, c.surface),
    Color.alphaBlend(fill, c.bg),
  ];
  bool reads(Color ink) => grounds.every((g) => contrastRatio(ink, g) >= 4.5);
  final hsl = HSLColor.fromColor(tint);
  for (var step = 0; step <= 20; step++) {
    final l = c.isDark
        ? hsl.lightness + (1 - hsl.lightness) * step / 20
        : hsl.lightness * (1 - step / 20);
    final ink = hsl.withLightness(l.clamp(0, 1).toDouble()).toColor();
    if (reads(ink)) return ink;
  }
  return c.textPrimary;
}

/// WCAG 2 contrast ratio between two opaque colours.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
