import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';

/// Home's top: a deep green band that runs up behind the status bar, with
/// translucent rings rising from its right like a horizon. The safe pace
/// number sits on a raised money card that straddles the band's lower edge:
/// the band ends on a soft wave halfway down the card, so the card's lower
/// half and everything under it sit on the open page. The greeting reads in
/// the band's own white; the card carries its own colours ([MoneyCard]).
class HomeBand extends StatefulWidget {
  const HomeBand({super.key, required this.children});

  /// The header first, then the lead tile whose [MoneyCard] the band meets.
  final List<Widget> children;

  /// How far down the card the band reaches, as a share of the card.
  static const cardOverlap = 0.52;

  /// How tall the wave at the band's lower edge is.
  static const waveHeight = 46.0;

  @override
  State<HomeBand> createState() => _HomeBandState();
}

class _HomeBandState extends State<HomeBand> {
  final _card = GlobalKey(debugLabel: 'home_money_card');
  final _back = GlobalKey(debugLabel: 'home_band_back');

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final on = c.onBand;
    final theme = Theme.of(context);
    final top = MediaQuery.paddingOf(context).top;
    final deep = c.band;
    final h = HSLColor.fromColor(deep);
    final lifted = h
        .withLightness((h.lightness + (c.isDark ? 0.05 : 0.08)).clamp(0, 1))
        .withHue((h.hue + 8) % 360)
        .toColor();
    final kids = widget.children;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Light status-bar icons over the green, in both modes.
      value: SystemUiOverlayStyle.light,
      child: Stack(
        key: const Key('home_band'),
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                key: _back,
                painter: _BandPainter(
                  card: _card,
                  back: _back,
                  deep: deep,
                  lifted: lifted,
                  page: c.bg,
                  glow: Color.lerp(on.accent, const Color(0xFFFFFFFF), 0.3)!,
                  dark: c.isDark,
                ),
              ),
            ),
          ),
          HomeBandScope(
            cardKey: _card,
            child: Padding(
              padding: EdgeInsets.only(top: top),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (kids.isNotEmpty)
                    // Only the header reads in the band's white; the lead
                    // tile's footer sits on the page in the page's colours.
                    Theme(
                      data: theme.copyWith(
                        textTheme: theme.textTheme.apply(
                          bodyColor: on.textPrimary,
                          displayColor: on.textPrimary,
                        ),
                        extensions: [
                          ...theme.extensions.values.where(
                            (e) => e is! PulseColors,
                          ),
                          on,
                        ],
                      ),
                      child: kids.first,
                    ),
                  ...kids.skip(1),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Paints the band down to the middle of the money card, found after layout
/// through its key, with the horizon rings and the wave edge. When no card
/// is on the band (a different lead tile), the band stops under the header.
class _BandPainter extends CustomPainter {
  _BandPainter({
    required this.card,
    required this.back,
    required this.deep,
    required this.lifted,
    required this.page,
    required this.glow,
    required this.dark,
  });
  final GlobalKey card;
  final GlobalKey back;
  final Color deep;
  final Color lifted;
  final Color page;
  final Color glow;
  final bool dark;

  double _edge(Size size) {
    final cardBox = card.currentContext?.findRenderObject();
    final backBox = back.currentContext?.findRenderObject();
    if (cardBox is RenderBox &&
        backBox is RenderBox &&
        cardBox.attached &&
        backBox.attached &&
        cardBox.hasSize) {
      final at = cardBox.localToGlobal(Offset.zero, ancestor: backBox);
      return (at.dy + cardBox.size.height * HomeBand.cardOverlap).clamp(
        0,
        size.height,
      );
    }
    return size.height * 0.6;
  }

  Path _wave(double w, double edge, double lift, double swing) {
    const hgt = HomeBand.waveHeight;
    final y0 = edge + hgt * 0.45 - lift;
    final y1 = edge - hgt * 1.15 - lift;
    return Path()
      ..moveTo(0, 0)
      ..lineTo(w, 0)
      ..lineTo(w, y1)
      ..cubicTo(
        w * 0.62,
        y1 - hgt * swing * 0.25,
        w * 0.32,
        edge + hgt * swing * 0.35 - lift,
        0,
        y0,
      )
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final edge = _edge(size);
    final band = _wave(w, edge, 0, 0.7);
    final rect = Rect.fromLTWH(0, 0, w, edge);
    canvas.save();
    canvas.clipPath(band);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [deep, lifted],
        ).createShader(rect),
    );
    // Rings rising from beyond the right edge, level with the card's top,
    // like a sun on the horizon: discs give depth, hairlines finish.
    final centre = Offset(w + 30, edge * 0.42);
    const steps = [0.92, 0.7, 0.5, 0.33, 0.18];
    for (final s in steps) {
      final r = w * s;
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
    final lamp = Offset(w * 0.08, -edge * 0.1);
    canvas.drawCircle(
      lamp,
      w * 0.75,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFFFFFF).withValues(alpha: dark ? 0.05 : 0.08),
            const Color(0x00FFFFFF),
          ],
        ).createShader(Rect.fromCircle(center: lamp, radius: w * 0.75)),
    );
    // A translucent echo of the wave just above the edge.
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(rect.inflate(2)),
        _wave(w, edge, HomeBand.waveHeight * 0.42, 0.45),
      ),
      Paint()..color = page.withValues(alpha: 0.16),
    );
    canvas.restore();
  }

  // The card's place is only known after layout, so paint every frame the
  // band is asked to; it is a handful of shapes.
  @override
  bool shouldRepaint(_BandPainter old) => true;
}

/// The floating money card: deep green with a gentle gradient, a fine
/// engraved line texture and a soft sheen, like the face of a premium card.
/// Everything inside reads its colours from [PulseColors.onBand].
class MoneyCard extends StatelessWidget {
  const MoneyCard({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  static const radius = Radii.hero;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final theme = Theme.of(context);
    final on = c.onBand;
    final deep = c.band;
    final h = HSLColor.fromColor(deep);
    final lifted = h
        .withLightness((h.lightness + (c.isDark ? 0.1 : 0.11)).clamp(0, 1))
        .withHue((h.hue + 10) % 360)
        .toColor();
    // The shadow is painted, not a BoxShadow, so it stays a soft blur
    // everywhere (tests draw BoxShadows as solid shapes).
    return CustomPaint(
      key: HomeBandScope.cardKeyOf(context),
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
                    line: Color.lerp(on.accent, const Color(0xFFFFFFFF), 0.4)!,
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
                      color: const Color(0xFFFFFFFF).withValues(alpha: 0.2),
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
  const HomeBandScope({super.key, this.cardKey, required super.child});

  /// Set on the money card so the band can end halfway down it.
  final GlobalKey? cardKey;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HomeBandScope>() != null;

  static GlobalKey? cardKeyOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HomeBandScope>()?.cardKey;

  @override
  bool updateShouldNotify(HomeBandScope old) => false;
}
