import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import '../theme/tokens.dart';
import 'forest_card.dart';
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
    this.currencyCode = 'AED',
  });
  final String label;
  final double value;

  /// The currency [value] is in (the home currency, #582); AED by default.
  final String currencyCode;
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
          style: ForestScope.of(context)
              ? context.tt.bodyMedium!.copyWith(
                  color: context.pc.accent,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                )
              : context.tt.bodyMedium,
        ),
        const SizedBox(height: Space.xs),
        _tappable(
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            // On a forest card the number is white with "AED" small beside
            // it, the same as Home's.
            child: ForestScope.of(context)
                ? SplitAmount(
                    value,
                    size: 40,
                    color:
                        color ??
                        (value < 0
                            ? context.pc.negative
                            : context.pc.textPrimary),
                    currencyColor: context.pc.accent,
                    currencyCode: currencyCode,
                  )
                : currencyCode.toUpperCase() != 'AED'
                ? Text(
                    Money.fmt(value, currencyCode, decimals: false),
                    style: PulseTheme.amount(
                      color ??
                          (value < 0 ? context.pc.negative : context.tabInk()),
                      size: 40,
                      weight: FontWeight.w700,
                    ),
                  )
                : AmountText(
                    value,
                    size: 40,
                    weight: FontWeight.w700,
                    color:
                        color ??
                        (value < 0 ? context.pc.negative : context.tabInk()),
                  ),
          ),
        ),
        if (caption != null) ...[
          const SizedBox(height: Space.xs),
          Text(
            caption!,
            style: context.tt.bodyMedium!.copyWith(color: captionColor),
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
