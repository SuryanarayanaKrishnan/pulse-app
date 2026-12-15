import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';
import 'pressable.dart';

/// A flat grouped surface. No border, no shadow, one radius. Use sparingly:
/// prefer [RowGroup] rows on the page background.
class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(Space.lg),
    this.onTap,
    this.color,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;

  /// Only for states that need attention (e.g. a reconciliation mismatch).
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final body = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? c.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: borderColor == null ? null : Border.all(color: borderColor!),
      ),
      child: child,
    );
    return onTap == null ? body : Pressable(onTap: onTap, child: body);
  }
}

/// The one white card on a screen: separated from the stone page by tone
/// and the faintest shadow, never by a stroke.
class PrimaryCard extends StatelessWidget {
  const PrimaryCard({super.key, required this.child, this.padding});
  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Container(
      padding: padding ?? const EdgeInsets.symmetric(vertical: Space.xs),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        boxShadow: c.isDark
            ? null
            : const [
                BoxShadow(
                  color: Color(0x0A1C1D1B),
                  blurRadius: 16,
                  offset: Offset(0, 4),
                ),
              ],
      ),
      child: child,
    );
  }
}

/// A quieter surface than [PrimaryCard]: the page tone pressed a little
/// darker, no shadow. For small side-by-side facts and secondary rows.
class SoftTile extends StatelessWidget {
  const SoftTile({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(14),
  });
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  /// The tile fill for [c]: 3% toward ink on light, a step up on dark.
  static Color fill(PulseColors c) => c.isDark
      ? Color.lerp(c.bg, c.surfaceElevated, 0.55)!
      : Color.lerp(c.bg, c.textPrimary, 0.035)!;

  @override
  Widget build(BuildContext context) {
    final body = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: fill(context.pc),
        borderRadius: BorderRadius.circular(16),
      ),
      child: child,
    );
    return onTap == null ? body : Pressable(onTap: onTap, child: body);
  }
}
