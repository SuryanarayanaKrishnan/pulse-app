import 'package:material_ui/material_ui.dart';

import '../engine/merchant_monogram.dart';
import '../theme/tokens.dart';

/// A merchant's mark: its initials on a tile tinted with a stable colour.
///
/// The colour comes from the chart series tokens ([PulseColors.seriesAt]),
/// picked by [merchantMonogram]'s stable index, so a merchant keeps its
/// colour on every screen and every launch. The initials are always drawn
/// and carry the identity, so the mark is never colour-only; they are
/// stepped toward the primary text colour so they stay readable (AA) on
/// the tint in light and dark.
class MerchantMark extends StatelessWidget {
  const MerchantMark(this.merchant, {super.key, this.size = 32});

  final String merchant;

  /// The tile's side. 32 matches a list row's leading well.
  final double size;

  /// The tile fill and the initials colour for [monogram] in [c]. Public so
  /// the contrast test checks exactly what is drawn.
  static (Color fill, Color ink) colours(
    PulseColors c,
    MerchantMonogram monogram, {
    Color? on,
  }) {
    final hue = c.seriesAt(monogram.colourIndex);
    final base = on ?? c.surface;
    final fill = Color.alphaBlend(
      hue.withValues(alpha: c.isDark ? 0.26 : 0.16),
      base,
    );
    final ink = Color.lerp(hue, c.textPrimary, c.isDark ? 0.55 : 0.5)!;
    return (fill, ink);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final m = merchantMonogram(merchant);
    final (fill, ink) = colours(c, m);
    return Semantics(
      label: merchant.trim().isEmpty ? 'Merchant' : merchant,
      image: true,
      child: ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(Radii.sm),
          ),
          child: Text(
            m.initials,
            maxLines: 1,
            // The tile does not grow with text size, so neither do its
            // letters: they are a mark, and the name is written beside it.
            textScaler: TextScaler.noScaling,
            style: context.tt.labelMedium!.copyWith(
              color: ink,
              fontSize: size * (m.initials.length > 1 ? 0.38 : 0.46),
              fontWeight: FontWeight.w700,
              height: 1,
              letterSpacing: 0,
            ),
          ),
        ),
      ),
    );
  }
}
