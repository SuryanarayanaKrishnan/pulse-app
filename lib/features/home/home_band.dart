import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';

/// Home's top: a soft wash of the accent that runs up behind the status bar
/// and fades into the page, with the safe pace number on a floating card
/// over it, like a premium bank card. The header keeps the page's own
/// colours; only the card is deep green (see [MoneyCard]).
class HomeBand extends StatelessWidget {
  const HomeBand({super.key, required this.children});
  final List<Widget> children;

  /// Height of the wash below the status bar before it has faded out.
  static const washHeight = 300.0;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final top = MediaQuery.paddingOf(context).top;
    final wash = c.accent.withValues(alpha: c.isDark ? 0.22 : 0.16);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: c.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Stack(
        key: const Key('home_band'),
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: top + washHeight,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [wash, wash.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
          ),
          // A soft light behind the card's upper right gives the wash depth.
          Positioned(
            top: top - 40,
            right: -80,
            child: IgnorePointer(
              child: Container(
                width: 280,
                height: 280,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      c.accent.withValues(alpha: c.isDark ? 0.18 : 0.14),
                      c.accent.withValues(alpha: 0),
                    ],
                  ),
                ),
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

/// The floating money card: deep green with a gentle gradient, a fine
/// engraved line texture and a soft sheen, like the face of a premium card.
/// Everything inside reads its colours from [PulseColors.onBand].
class MoneyCard extends StatelessWidget {
  const MoneyCard({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  static const radius = 26.0;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final theme = Theme.of(context);
    final on = c.onBand;
    final deep = c.band;
    final h = HSLColor.fromColor(deep);
    final lifted = h
        .withLightness((h.lightness + (c.isDark ? 0.07 : 0.1)).clamp(0, 1))
        .withHue((h.hue + 10) % 360)
        .toColor();
    // The shadow is painted, not a BoxShadow, so it stays a soft blur
    // everywhere (tests draw BoxShadows as solid shapes).
    return CustomPaint(
      painter: _SoftShadowPainter(
        color: c.isDark
            ? const Color(0xFF000000).withValues(alpha: 0.5)
            : deep.withValues(alpha: 0.28),
        radius: radius,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [lifted, deep],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _CardFacePainter(
                    line: Color.lerp(c.accent, const Color(0xFFFFFFFF), 0.6)!,
                    dark: c.isDark,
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
              child: child,
            ),
            // A hairline rim catches the light like a card's edge.
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(radius),
                    border: Border.all(
                      color: const Color(0xFFFFFFFF).withValues(alpha: 0.12),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fine engraved waves across the lower card, a diagonal sheen and a faint
/// ring in the corner. Static.
class _CardFacePainter extends CustomPainter {
  _CardFacePainter({required this.line, required this.dark});
  final Color line;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    // Engraved waves, like the guilloche on a banknote, kept very quiet.
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = line.withValues(alpha: dark ? 0.07 : 0.09);
    for (var i = 0; i < 16; i++) {
      final path = Path();
      final base = h * 0.18 + i * 7.0;
      for (var x = 0.0; x <= w; x += 4) {
        final y =
            base +
            math.sin(x / w * math.pi * 2 * 0.9 + i * 0.32) * 22 +
            math.sin(x / w * math.pi * 2 * 2.1 - i * 0.2) * 6;
        if (x == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, stroke);
    }
    // A small pulse line in the top right, the card's quiet mark.
    final mark = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xFFFFFFFF).withValues(alpha: dark ? 0.32 : 0.4);
    final o = Offset(w - 62, 30);
    canvas.drawPath(
      Path()
        ..moveTo(o.dx, o.dy)
        ..lineTo(o.dx + 12, o.dy)
        ..lineTo(o.dx + 17, o.dy - 9)
        ..lineTo(o.dx + 24, o.dy + 9)
        ..lineTo(o.dx + 29, o.dy)
        ..lineTo(o.dx + 40, o.dy),
      mark,
    );
    // Sheen: a broad diagonal of light across the upper card.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0.0, 0.35, 0.6],
          colors: [
            const Color(0xFFFFFFFF).withValues(alpha: dark ? 0.08 : 0.12),
            const Color(0xFFFFFFFF).withValues(alpha: dark ? 0.02 : 0.03),
            const Color(0x00FFFFFF),
          ],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_CardFacePainter old) =>
      old.line != line || old.dark != dark;
}

/// A soft, low shadow under the money card.
class _SoftShadowPainter extends CustomPainter {
  _SoftShadowPainter({required this.color, required this.radius});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      Rect.fromLTWH(14, 18, size.width - 28, size.height - 10),
      Radius.circular(radius),
    );
    canvas.drawRRect(
      r,
      Paint()
        ..color = color
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16),
    );
  }

  @override
  bool shouldRepaint(_SoftShadowPainter old) =>
      old.color != color || old.radius != radius;
}

/// Tells a widget that it is drawn at the top of Home, so it can show
/// itself as the money card.
class HomeBandScope extends InheritedWidget {
  const HomeBandScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HomeBandScope>() != null;

  @override
  bool updateShouldNotify(HomeBandScope old) => false;
}
