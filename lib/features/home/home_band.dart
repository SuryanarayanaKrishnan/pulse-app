import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';

/// Home's top, editorial: no band, just the page, the safe pace number set
/// very large, and one soft shape of light in the accent's own hue behind
/// today's pace ring. Whitespace does the work; the header keeps the page's
/// own colours.
class HomeBand extends StatelessWidget {
  const HomeBand({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final top = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: c.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Stack(
        key: const Key('home_band'),
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _GlowPainter(accent: c.accent, dark: c.isDark),
              ),
            ),
          ),
          HomeBandScope(
            child: Padding(
              padding: EdgeInsets.only(top: top),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Two soft, overlapping pools of light in the upper right: the accent and
/// a slightly cooler tone of it, blurred so they read as light, not shapes.
class _GlowPainter extends CustomPainter {
  _GlowPainter({required this.accent, required this.dark});
  final Color accent;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final h = HSLColor.fromColor(accent);
    final cool = h
        .withHue((h.hue + 18) % 360)
        .withLightness((h.lightness + 0.08).clamp(0, 1))
        .toColor();
    final w = size.width;
    final blur = const MaskFilter.blur(BlurStyle.normal, 48);
    canvas.drawCircle(
      Offset(w - 40, 150),
      96,
      Paint()
        ..color = accent.withValues(alpha: dark ? 0.26 : 0.24)
        ..maskFilter = blur,
    );
    canvas.drawCircle(
      Offset(w - 120, 210),
      70,
      Paint()
        ..color = cool.withValues(alpha: dark ? 0.16 : 0.18)
        ..maskFilter = blur,
    );
  }

  @override
  bool shouldRepaint(_GlowPainter old) =>
      old.accent != accent || old.dark != dark;
}

/// Tells a widget that it leads Home, so it can set itself as the large
/// editorial number.
class HomeBandScope extends InheritedWidget {
  const HomeBandScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HomeBandScope>() != null;

  @override
  bool updateShouldNotify(HomeBandScope old) => false;
}
