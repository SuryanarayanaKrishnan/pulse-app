import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../utils/money.dart';

/// The rounded forest-green card a tab's one hero number sits in: Pulse's
/// own deep green ([PulseColors.band]), a soft light in the top corner, and
/// every widget inside drawn from [PulseColors.onBand] (white type, mint
/// accent), so the content needs no colours of its own.
class ForestCard extends StatelessWidget {
  const ForestCard({
    super.key,
    required this.child,
    this.radius = 24,
    this.padding = const EdgeInsets.symmetric(vertical: Space.gutter),
    this.margin = const EdgeInsets.symmetric(horizontal: 16),
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;

  /// The palette for content on the card: [PulseColors.onBand], with each
  /// tab's hue set to white so a hero number reads white, not tinted.
  static PulseColors paletteFor(PulseColors c) {
    final on = c.onBand;
    const white = Color(0xFFFFFFFF);
    return PulseColors(
      bg: on.bg,
      surface: on.surface,
      surfaceElevated: on.surfaceElevated,
      border: on.border,
      textPrimary: on.textPrimary,
      textSecondary: on.textSecondary,
      textTertiary: on.textTertiary,
      accent: on.accent,
      onAccent: on.onAccent,
      positive: on.positive,
      negative: on.negative,
      warning: on.warning,
      tabs: [for (final _ in c.tabs) white],
      isDark: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final on = paletteFor(c);
    final theme = Theme.of(context);
    final forest = c.band;
    return Padding(
      padding: margin,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              forest,
              Color.lerp(forest, c.accent, c.isDark ? 0.08 : 0.16)!,
            ],
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            // A soft light in the top corner gives depth without a pattern.
            Positioned(
              top: -110,
              right: -80,
              child: IgnorePointer(
                child: Container(
                  width: 240,
                  height: 240,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        const Color(0xFFFFFFFF)
                            .withValues(alpha: c.isDark ? 0.06 : 0.1),
                        const Color(0x00FFFFFF),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Theme(
              data: theme.copyWith(
                textTheme: theme.textTheme.apply(
                  bodyColor: on.textPrimary,
                  displayColor: on.textPrimary,
                ),
                extensions: [
                  ...theme.extensions.values.where((e) => e is! PulseColors),
                  on,
                ],
              ),
              child: ForestScope(
                child: Padding(padding: padding, child: child),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tells a widget that it is drawn on a [ForestCard], so a hero number can
/// set "AED" small beside a large white figure.
class ForestScope extends InheritedWidget {
  const ForestScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ForestScope>() != null;

  @override
  bool updateShouldNotify(ForestScope old) => false;
}

/// A hero amount with tabular digits: the figure large, "AED" smaller on the
/// same baseline so the eye lands on the amount, not the currency.
class SplitAmount extends StatelessWidget {
  const SplitAmount(
    this.value, {
    super.key,
    required this.color,
    this.currencyColor,
    this.size = 56,
    this.currencyCode = 'AED',
  });
  final double value;
  final Color color;
  final Color? currencyColor;
  final double size;

  /// The currency [value] is in (the home currency, #582); AED by default.
  final String currencyCode;

  @override
  Widget build(BuildContext context) {
    final aed = currencyCode.toUpperCase() == 'AED';
    final text = aed
        ? Money.aed(value, decimals: false)
        : Money.fmt(value, currencyCode, decimals: false);
    final String currency, figure;
    if (aed) {
      final cut = text.indexOf(' ');
      currency = cut < 0 ? '' : text.substring(0, cut);
      figure = cut < 0 ? text : text.substring(cut + 1);
    } else {
      // "₹1,23,456" or "-₹500": the symbol small, the sign kept on the figure.
      final sym = Money.symbolFor(currencyCode);
      final at = text.indexOf(sym);
      currency = at < 0 ? '' : sym;
      figure = at < 0
          ? text
          : '${text.substring(0, at)}${text.substring(at + sym.length)}'.trim();
    }
    final big = PulseTheme.amount(color, size: size, weight: FontWeight.w600)
        .copyWith(
          letterSpacing: size >= 48 ? -1.5 : -1,
          fontFeatures: const [FontFeature.tabularFigures()],
        );
    final small = PulseTheme.amount(
      currencyColor ?? color.withValues(alpha: color.a * 0.72),
      size: size >= 48 ? 18 : 16,
      weight: FontWeight.w600,
    );
    return Text.rich(
      TextSpan(
        children: [
          if (currency.isNotEmpty)
            TextSpan(text: aed ? '$currency ' : currency, style: small),
          TextSpan(text: figure, style: big),
        ],
      ),
      maxLines: 1,
      semanticsLabel: text,
      // Large text: grows at most a little; a FittedBox keeps it in.
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
    );
  }
}
