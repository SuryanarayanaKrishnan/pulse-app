import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../film_kit.dart';
import 'plus_scene_kit.dart';

/// A second Gmail: two mailboxes, personal and work, both feeding one list
/// of payments.
class PlusSecondMailboxScene extends StatelessWidget {
  const PlusSecondMailboxScene({
    super.key,
    required this.progress,
    required this.settled,
  });

  final Animation<double> progress;
  final bool settled;

  static const description =
      'Two mailboxes, a personal Gmail and a work Gmail, sit side by side. '
      'Lines run from both into one list of payments.';

  @override
  Widget build(BuildContext context) =>
      PlusSceneFrame(progress: progress, settled: settled, builder: _frame);

  Widget _frame(BuildContext context, double t) {
    final c = context.pc;
    final flow = seg(t, .3, .55, Curves.easeInOutCubic);
    Widget box(String title, String sub, double p) => FilmAppear(
      p,
      child: Container(
        width: 128,
        padding: const EdgeInsets.all(Space.md),
        decoration: filmPanel(c),
        child: Column(
          children: [
            PlusSceneWell(Icons.mail_outline_rounded, color: c.accent),
            const SizedBox(height: Space.sm),
            Text(title, style: context.tt.titleSmall),
            Text(
              sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            box('Personal', 'Gmail', seg(t, 0, .16)),
            box('Work', 'Second Gmail', seg(t, .12, .28)),
          ],
        ),
        SizedBox(
          height: 48,
          width: double.infinity,
          child: CustomPaint(
            painter: _MergePainter(progress: flow, color: c.accent),
          ),
        ),
        FilmAppear(
          seg(t, .5, .66),
          child: Container(
            width: 240,
            padding: const EdgeInsets.symmetric(
              horizontal: Space.lg,
              vertical: Space.sm,
            ),
            decoration: filmPanel(c),
            child: Column(
              children: [
                PlusSceneRow(
                  p: seg(t, .6, .74),
                  icon: Icons.restaurant_outlined,
                  color: c.accent,
                  title: 'Example Bistro',
                  subtitle: 'From Personal',
                ),
                PlusSceneRow(
                  p: seg(t, .68, .82),
                  icon: Icons.flight_outlined,
                  color: c.accent,
                  title: 'Example Airline',
                  subtitle: 'From Work',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Two lines from the mailboxes meeting in the middle below them.
class _MergePainter extends CustomPainter {
  _MergePainter({required this.progress, required this.color});
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final mid = Offset(size.width / 2, size.height);
    for (final x in [size.width * .27, size.width * .73]) {
      final path = Path()
        ..moveTo(x, 0)
        ..cubicTo(
          x,
          size.height * .6,
          mid.dx,
          size.height * .4,
          mid.dx,
          mid.dy,
        );
      for (final m in path.computeMetrics()) {
        canvas.drawPath(m.extractPath(0, m.length * progress), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_MergePainter old) =>
      old.progress != progress || old.color != color;
}
