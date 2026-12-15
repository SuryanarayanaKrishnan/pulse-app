import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';
import 'forest_card.dart' show ForestScope;
import 'haptics.dart';
import 'pressable.dart';

/// Solid accent button (or a quiet filled secondary). 50pt tall, 12pt radius.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.secondary = false,
    this.loading = false,
    this.expand = true,
    this.destructive = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool secondary;
  final bool loading;
  final bool expand;
  final bool destructive;

  /// Fill of a secondary button on a [ForestScope] card.
  static const forestSecondaryFill = Color(0x24FFFFFF); // white at 14%

  /// Hairline edge of a secondary button on a [ForestScope] card.
  static const forestSecondaryEdge = Color(0x52FFFFFF); // white at 32%

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final enabled = onPressed != null && !loading;
    // On the forest card a quiet button is white type on a translucent white
    // fill with a hairline edge: mint on the 20% fill read at about 3:1, so
    // "Import my sheet" was hard to make out, worst in dark. White on it is
    // above 4.5:1 in every theme (test/design/contrast_test.dart).
    final onForest = secondary && !destructive && ForestScope.of(context);
    final fg = onForest
        ? c.textPrimary
        : secondary
        ? (destructive ? c.negative : c.accent)
        : (destructive ? Colors.white : c.onAccent);
    final bg = onForest
        ? forestSecondaryFill
        : secondary
        ? c.surfaceElevated
        : (destructive ? c.negative : c.accent);
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: Pressable(
        onTap: enabled
            ? () {
                Haptics.medium();
                onPressed!();
              }
            : null,
        child: AnimatedOpacity(
          opacity: enabled || loading ? 1 : 0.4,
          duration: Motion.base,
          child: Container(
            // At least 50pt; large text makes it taller instead of cutting
            // the label in half.
            constraints: const BoxConstraints(minHeight: 50),
            padding: const EdgeInsets.symmetric(
              horizontal: Space.xl,
              vertical: Space.sm,
            ),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(Radii.md),
              border: onForest
                  ? Border.all(color: forestSecondaryEdge, width: 1)
                  : null,
            ),
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (loading)
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: fg),
                  )
                else ...[
                  if (icon != null) ...[
                    Icon(icon, size: 20, color: fg),
                    const SizedBox(width: Space.sm),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      style: context.tt.labelLarge!.copyWith(color: fg),
                      textAlign: TextAlign.center,
                      // Large text: two lines before "Create g…".
                      maxLines: MediaQuery.textScalerOf(context).scale(1) > 1.3
                          ? 2
                          : 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Plain accent text action with a 44pt hit target.
class TextAction extends StatelessWidget {
  const TextAction(this.label, {super.key, required this.onTap, this.color});
  final String label;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    // The label is said once, not "Edit, Edit".
    excludeSemantics: true,
    child: Pressable(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Center(
          widthFactor: 1,
          child: Text(
            label,
            style: context.tt.titleSmall!.copyWith(
              color: color ?? context.pc.accent,
            ),
          ),
        ),
      ),
    ),
  );
}

/// A small outlined button for an action that sits beside data in a row
/// ("Cover it", "They paid"): a visible pill so it reads as something to
/// press, not a status, inside a 44 x 44 tap area (Apple HIG).
class OutlineAction extends StatelessWidget {
  const OutlineAction(
    this.label, {
    super.key,
    required this.onTap,
    this.semanticLabel,
  });
  final String label;
  final VoidCallback? onTap;

  /// What a screen reader says, when the label alone is too short.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Semantics(
      button: true,
      label: semanticLabel ?? label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Center(
            widthFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.md,
                vertical: Space.xs,
              ),
              decoration: BoxDecoration(
                border: Border.all(color: c.border),
                borderRadius: BorderRadius.circular(Radii.pill),
              ),
              child: Text(
                label,
                style: context.tt.labelMedium!.copyWith(
                  color: c.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
