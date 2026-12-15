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
    final hairline = c.isDark ? Look.cardBorderDark : Look.cardBorderLight;
    final shadow = c.isDark ? Look.cardShadowDark : Look.cardShadowLight;
    Widget body = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? c.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: borderColor != null
            ? Border.all(color: borderColor!)
            : (hairline ? Border.all(color: c.border) : null),
      ),
      child: child,
    );
    if (shadow) {
      // Painted, not a BoxShadow, so it stays a soft blur everywhere
      // (tests draw BoxShadows as solid shapes).
      body = CustomPaint(painter: _CardShadow(Look.shadow), child: body);
    }
    return onTap == null ? body : Pressable(onTap: onTap, child: body);
  }
}

class _CardShadow extends CustomPainter {
  _CardShadow(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(2, 6, size.width - 4, size.height - 4),
        const Radius.circular(Radii.lg),
      ),
      Paint()
        ..color = color
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
  }

  @override
  bool shouldRepaint(_CardShadow old) => old.color != color;
}
