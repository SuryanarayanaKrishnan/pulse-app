import 'package:material_ui/material_ui.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';

/// Building blocks for the animated pictures in the films (#671) and the
/// first-launch tour. A scene is drawn on a fixed [FilmStage] and timed with
/// [seg] against a 0..1 progress value, so it plays the same at any screen
/// size and can be frozen on its finished frame for reduced motion.

/// The coral dot from the Pulse logo (assets/brand/icon_*.svg). A brand
/// accent for marks such as the film progress head, never for text: it is
/// under 3:1 on the light page, so it always sits next to a mark that has
/// the contrast (the accent fill) and never carries meaning alone.
const kBrandCoral = Color(0xFFFF7E5F);

/// Where in a tour loop the picture is complete and holding. Used as the
/// still frame when the system asks for reduced motion.
const kSettled = 0.86;

/// Eased progress of [t] between [a] and [b], clamped to 0..1.
double seg(double t, double a, double b, [Curve curve = Curves.easeOutCubic]) =>
    curve.transform(((t - a) / (b - a)).clamp(0.0, 1.0));

/// Fade in at the start of a loop, out at the end, so the loop never jumps.
double stageAlpha(double t) =>
    seg(t, 0, .05, Curves.linear) * (1 - seg(t, .92, .99, Curves.linear));

/// Fade and a short rise (or slide, with [dx]) as [p] goes from 0 to 1.
class FilmAppear extends StatelessWidget {
  const FilmAppear(
    this.p, {
    super.key,
    required this.child,
    this.dy = 10,
    this.dx = 0,
  });

  /// 0 hidden and offset, 1 in place.
  final double p;
  final double dy;
  final double dx;
  final Widget child;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: p.clamp(0.0, 1.0),
    child: Transform.translate(
      offset: Offset(dx * (1 - p), dy * (1 - p)),
      child: child,
    ),
  );
}

/// The fixed stage a scene is drawn on (300 x 320 by default). It scales
/// down to fit smaller spaces and never grows, and it ignores the system
/// text size: it is a picture, not text to read, so it keeps its
/// proportions. Captions around it carry the words and do scale.
class FilmStage extends StatelessWidget {
  const FilmStage({
    super.key,
    required this.child,
    this.width = defaultWidth,
    this.height = defaultHeight,
  });

  static const defaultWidth = 300.0;
  static const defaultHeight = 320.0;

  final Widget child;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => MediaQuery(
    // A picture, not text to read: it keeps its proportions at any text size.
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(width: width, height: height, child: child),
    ),
  );
}

/// The quiet panel most scenes put their content on.
BoxDecoration filmPanel(PulseColors c) => BoxDecoration(
  color: c.surface,
  borderRadius: BorderRadius.circular(Radii.lg),
  border: Border.all(color: c.border, width: 0.5),
);

double _contrastWithWhite(Color c) => 1.05 / (c.computeLuminance() + 0.05);

/// [tint], darkened just enough for white text on it to reach 4.5:1.
Color darkEnoughForWhite(Color tint) {
  var c = tint;
  for (var i = 1; i <= 20 && _contrastWithWhite(c) < 4.6; i++) {
    c = Color.lerp(tint, Colors.black, i * .05)!;
  }
  return c;
}

/// A small payment card for scenes: a tinted face with white type.
class FilmMiniCard extends StatelessWidget {
  const FilmMiniCard({
    super.key,
    required this.name,
    required this.tint,
    required this.last4,
  });
  final String name;
  final Color tint;

  /// Synthetic digits only.
  final String last4;

  /// White type sits on the card, so its lightest corner is darkened until
  /// the name reads at 4.5:1. In dark the accent is pale (Stone dark is near
  /// white), and a pale card left the name unreadable (#205).
  Color get _face => darkEnoughForWhite(tint);

  @override
  Widget build(BuildContext context) => Container(
    width: 208,
    height: 124,
    padding: const EdgeInsets.all(Space.lg),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(Radii.lg - 4),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [_face, Color.lerp(_face, Colors.black, .35)!],
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 26,
              height: 20,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .28),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const Spacer(),
            Icon(
              Icons.contactless_outlined,
              size: 20,
              color: Colors.white.withValues(alpha: .85),
            ),
          ],
        ),
        const Spacer(),
        Text(name, style: context.tt.titleSmall!.copyWith(color: Colors.white)),
        Text(
          '•••• $last4',
          style: PulseTheme.amount(
            Colors.white.withValues(alpha: .75),
            size: 13,
            weight: FontWeight.w500,
          ),
        ),
      ],
    ),
  );
}

/// A label over a figure, as in "Earned +AED 1.86".
class FilmFigure extends StatelessWidget {
  const FilmFigure({
    super.key,
    required this.label,
    required this.value,
    required this.color,
  });
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(label, style: context.tt.bodySmall),
      const SizedBox(height: 2),
      Text(value, style: PulseTheme.amount(color, size: 22)),
    ],
  );
}

/// A stand-in scene so a chapter can be wired up before its real picture
/// exists: a panel whose rows arrive one after another, with an [icon] and
/// a short [label]. Plays once over [progress] and shows its finished frame
/// when [settled].
class FilmPlaceholderScene extends StatelessWidget {
  const FilmPlaceholderScene({
    super.key,
    required this.progress,
    required this.settled,
    this.icon = Icons.auto_awesome_rounded,
    this.label = 'Scene',
  });

  final Animation<double> progress;
  final bool settled;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    if (settled) return _frame(context, 1);
    return AnimatedBuilder(
      animation: progress,
      builder: (context, _) => _frame(context, progress.value),
    );
  }

  Widget _frame(BuildContext context, double t) {
    final c = context.pc;
    Widget bar(double width, double p) => FilmAppear(
      p,
      dx: -10,
      dy: 0,
      child: Container(
        width: width,
        height: 12,
        margin: const EdgeInsets.only(top: Space.md),
        decoration: BoxDecoration(
          color: c.surfaceElevated,
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
    return FilmStage(
      child: Center(
        child: Container(
          width: 260,
          padding: const EdgeInsets.all(Space.xl),
          decoration: filmPanel(c),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FilmAppear(
                seg(t, 0, .25),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: c.accent.withValues(alpha: .14),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(icon, size: 22, color: c.accent),
                    ),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.tt.titleSmall,
                      ),
                    ),
                  ],
                ),
              ),
              bar(200, seg(t, .2, .45)),
              bar(160, seg(t, .35, .6)),
              bar(120, seg(t, .5, .75)),
            ],
          ),
        ),
      ),
    );
  }
}
