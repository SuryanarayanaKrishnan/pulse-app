import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../utils/money.dart';

/// AED amount with tabular figures. When the value changes it eases from the
/// previous value; it never counts up from zero on first build. With the
/// system's reduced-motion setting on, the new value shows at once.
class AmountText extends StatelessWidget {
  const AmountText(
    this.value, {
    super.key,
    this.size = 17,
    this.color,
    this.decimals = false,
    this.signed = false,
    this.compact = false,
    this.animate = true,
    this.weight = FontWeight.w600,
  });

  final double value;
  final double size;
  final Color? color;
  final bool decimals;
  final bool signed;
  final bool compact;
  final bool animate;
  final FontWeight weight;

  @override
  Widget build(BuildContext context) {
    final style = PulseTheme.amount(
      color ?? context.pc.textPrimary,
      size: size,
      weight: weight,
    );
    String fmt(double v) => compact
        ? Money.aedCompact(v)
        : Money.aed(v, decimals: decimals, sign: signed);
    // Shrinks to fit when the space is tight (an enormous amount must never run
    // off the screen); unchanged when there is room.
    Widget fit(Widget t) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: t,
    );
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!animate || reduced) {
      return fit(Text(fmt(value), style: style, maxLines: 1));
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: value, end: value),
      duration: Motion.slow,
      curve: Motion.curve,
      builder: (_, v, _) => fit(
        Text(fmt(v), style: style, maxLines: 1, semanticsLabel: fmt(value)),
      ),
    );
  }
}

/// The one large number on a screen, with a quiet label above and an
/// optional caption below.
class HeroNumber extends StatelessWidget {
  const HeroNumber({
    super.key,
    required this.label,
    required this.value,
    this.caption,
    this.captionColor,
    this.color,
    this.footer,
    this.onTap,
  });
  final String label;
  final double value;
  final String? caption;
  final Color? captionColor;
  final Color? color;
  final Widget? footer;

  /// Tap the number to see what is behind it.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: context.tt.bodyLarge!.copyWith(
            color: context.pc.textSecondary,
            fontSize: 15,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: Space.xs),
        // The calm lead figure: ink, not the tab's hue, with "AED" small
        // and muted on the same baseline, the same family as Home's number.
        _tappable(
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: CurrencyFigure(
              value,
              size: 36,
              color:
                  color ??
                  (value < 0 ? context.pc.negative : context.pc.textPrimary),
            ),
          ),
        ),
        if (caption != null) ...[
          const SizedBox(height: Space.sm),
          Text(
            caption!,
            style: context.tt.bodyMedium!.copyWith(
              color: captionColor ?? context.pc.textSecondary,
              fontSize: 15,
            ),
          ),
        ],
        // Every big number says, in words, that it can be opened. Tapping the
        // number itself still works; this line is for people who would never
        // guess that a number is a button.
        if (onTap != null)
          Semantics(
            button: true,
            child: GestureDetector(
              key: const Key('hero_how'),
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        'How is this worked out',
                        style: context.tt.labelLarge!.copyWith(
                          color: context.pc.accent,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: context.pc.accent,
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (footer != null) ...[const SizedBox(height: Space.lg), footer!],
      ],
    ),
  );

  Widget _tappable(Widget child) => onTap == null
      ? child
      : Semantics(
          button: true,
          hint: 'Shows the payments behind this number',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: child,
          ),
        );
}

/// A lead figure set the calm way: the number large in [color] with tabular
/// digits and tight tracking, "AED" small and muted on the same baseline, so
/// the eye lands on the amount, not the currency. Eases between values;
/// with reduced motion the new value shows at once.
class CurrencyFigure extends StatelessWidget {
  const CurrencyFigure(
    this.value, {
    super.key,
    this.size = 34,
    this.color,
    this.currencyColor,
    this.decimals = false,
  });

  final double value;
  final double size;
  final Color? color;
  final Color? currencyColor;
  final bool decimals;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final ink = color ?? c.textPrimary;
    final big = PulseTheme.amount(ink, size: size, weight: FontWeight.w600)
        .copyWith(
          letterSpacing: size >= 48 ? -1.5 : -0.6,
          height: 1.05,
          fontFeatures: const [FontFeature.tabularFigures()],
        );
    final small = PulseTheme.amount(
      currencyColor ?? c.textTertiary,
      size: (size * 0.32).clamp(13.0, 20.0).toDouble(),
      weight: FontWeight.w600,
    ).copyWith(letterSpacing: 0.2);
    Widget text(double v) {
      final full = Money.aed(v, decimals: decimals);
      final cut = full.indexOf(' ');
      final currency = cut < 0 ? '' : full.substring(0, cut);
      final figure = cut < 0 ? full : full.substring(cut + 1);
      return Text.rich(
        TextSpan(
          children: [
            if (currency.isNotEmpty) TextSpan(text: '$currency ', style: small),
            TextSpan(text: figure, style: big),
          ],
        ),
        maxLines: 1,
        semanticsLabel: Money.aed(value, decimals: decimals),
        // Large text grows the figure a little; callers wrap it in a
        // FittedBox so it never runs off the screen.
        textScaler: MediaQuery.textScalerOf(context)
            .clamp(maxScaleFactor: 1.15),
      );
    }

    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduced) return text(value);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: value, end: value),
      duration: Motion.slow,
      curve: Motion.curve,
      builder: (_, v, _) => text(v),
    );
  }
}
