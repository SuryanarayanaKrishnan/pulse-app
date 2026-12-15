import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';

/// Home's lead number sits on a full-width deep green band that runs up
/// behind the status bar. A few translucent rings rise from its lower right
/// like a horizon, and the page meets it on a soft wave instead of a straight
/// edge. Everything inside reads its colours from [PulseColors.onBand], so
/// the header, the hero and its footer need no colours of their own.
class HomeBand extends StatelessWidget {
  const HomeBand({super.key, required this.children});
  final List<Widget> children;

  /// How tall the wave at the band's lower edge is.
  static const sheetLift = 52.0;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final on = c.onBand;
    final theme = Theme.of(context);
    final onText = theme.textTheme.apply(
      bodyColor: on.textPrimary,
      displayColor: on.textPrimary,
    );
    final top = MediaQuery.paddingOf(context).top;
    final deep = c.band;
    // A second, slightly brighter and cooler tone of the same hue, so the
    // band has light in it without leaving the palette. Stone stays stone:
    // it is the stone accent's own hue.
    final h = HSLColor.fromColor(deep);
    final lifted = h
        .withLightness((h.lightness + (c.isDark ? 0.06 : 0.09)).clamp(0, 1))
        .withHue((h.hue + 8) % 360)
        .toColor();
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Light status-bar icons over the green, in both modes.
      value: SystemUiOverlayStyle.light,
      child: Stack(
        key: const Key('home_band'),
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [deep, lifted],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _HorizonPainter(
                  glow: Color.lerp(c.accent, const Color(0xFFFFFFFF), 0.5)!,
                  dark: c.isDark,
                ),
              ),
            ),
          ),
          Theme(
            data: theme.copyWith(
              textTheme: onText,
              extensions: [
                ...theme.extensions.values.where((e) => e is! PulseColors),
                on,
              ],
            ),
            child: HomeBandScope(
              child: Padding(
                padding: EdgeInsets.only(top: top, bottom: sheetLift - 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ),
            ),
          ),
          // The page meets the band on a soft wave, with a translucent
          // echo of the wave just above it.
          Positioned(
            left: 0,
            right: 0,
            bottom: -1,
            height: sheetLift + 1,
            child: IgnorePointer(
              child: CustomPaint(painter: _WavePainter(c.bg)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Concentric translucent rings rising from beyond the band's lower right,
/// like a sun on the horizon: layered discs give depth, hairlines give
/// finish. Static, so it costs nothing per frame.
class _HorizonPainter extends CustomPainter {
  _HorizonPainter({required this.glow, required this.dark});
  final Color glow;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    // Centred just off the right edge, level with the number, so the rings
    // frame the figure and fill the space beside it.
    final centre = Offset(size.width + 24, size.height * 0.36);
    final base = size.width;
    const steps = [0.86, 0.66, 0.48, 0.32, 0.18];
    for (var i = 0; i < steps.length; i++) {
      final r = base * steps[i];
      canvas.drawCircle(
        centre,
        r,
        Paint()..color = glow.withValues(alpha: dark ? 0.035 : 0.05),
      );
      canvas.drawCircle(
        centre,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color(0xFFFFFFFF)
              .withValues(alpha: dark ? 0.08 : 0.11),
      );
    }
    // A soft light in the top left, where the greeting sits.
    canvas.drawCircle(
      Offset(size.width * 0.08, -size.height * 0.08),
      size.width * 0.7,
      Paint()
        ..shader =
            RadialGradient(
              colors: [
                const Color(0xFFFFFFFF).withValues(alpha: dark ? 0.05 : 0.08),
                const Color(0x00FFFFFF),
              ],
            ).createShader(
              Rect.fromCircle(
                center: Offset(size.width * 0.08, -size.height * 0.08),
                radius: size.width * 0.7,
              ),
            ),
    );
  }

  @override
  bool shouldRepaint(_HorizonPainter old) =>
      old.glow != glow || old.dark != dark;
}

/// The page's top edge: a long, low wave, and a translucent echo of it.
class _WavePainter extends CustomPainter {
  _WavePainter(this.page);
  final Color page;

  Path _wave(Size s, double lift, double swing) {
    final w = s.width;
    final h = s.height;
    return Path()
      ..moveTo(0, h * 0.42 + lift)
      ..cubicTo(
        w * 0.30,
        h * (0.42 + swing) + lift,
        w * 0.62,
        h * (0.02 - swing * 0.2) + lift,
        w,
        h * 0.30 + lift,
      )
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      _wave(size, -size.height * 0.34, 0.5),
      Paint()..color = page.withValues(alpha: 0.22),
    );
    canvas.drawPath(_wave(size, 0, 0.62), Paint()..color = page);
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.page != page;
}

/// Tells a widget that it is drawn on the Home band, so it can drop its own
/// card chrome and set its number larger.
class HomeBandScope extends InheritedWidget {
  const HomeBandScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HomeBandScope>() != null;

  @override
  bool updateShouldNotify(HomeBandScope old) => false;
}
