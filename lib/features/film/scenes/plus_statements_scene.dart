import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../film_kit.dart';
import 'plus_scene_kit.dart';

/// Statements from email: a locked statement PDF opens with the password
/// saved on this phone, and its lines are checked against your payments.
class PlusStatementsScene extends StatelessWidget {
  const PlusStatementsScene({
    super.key,
    required this.progress,
    required this.settled,
  });

  final Animation<double> progress;
  final bool settled;

  static const description =
      'A locked statement PDF from an example bank arrives by email. A saved '
      'password opens it, the lock turns green, and its lines are ticked '
      'off against your payments.';

  @override
  Widget build(BuildContext context) =>
      PlusSceneFrame(progress: progress, settled: settled, builder: _frame);

  Widget _frame(BuildContext context, double t) {
    final c = context.pc;
    final pKey = seg(t, .24, .4);
    final open = seg(t, .4, .5) > .5;
    Widget line(double width, double p) => FilmAppear(
      p,
      dx: -8,
      dy: 0,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Container(
              width: width,
              height: 8,
              decoration: BoxDecoration(
                color: c.surfaceElevated,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const Spacer(),
            Icon(Icons.check_rounded, size: 16, color: c.positive),
          ],
        ),
      ),
    );
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FilmAppear(
            seg(t, 0, .18),
            child: Container(
              width: 220,
              padding: const EdgeInsets.all(Space.lg),
              decoration: filmPanel(c),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.picture_as_pdf_outlined,
                        size: 22,
                        color: c.textSecondary,
                      ),
                      const SizedBox(width: Space.sm),
                      Expanded(
                        child: Text(
                          'Card statement',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.tt.titleSmall,
                        ),
                      ),
                      AnimatedSwitcher(
                        duration: settled ? Duration.zero : Motion.base,
                        child: Icon(
                          open ? Icons.lock_open_rounded : Icons.lock_rounded,
                          key: ValueKey(open),
                          size: 20,
                          color: open ? c.positive : c.warning,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.sm),
                  line(120, seg(t, .5, .62)),
                  line(150, seg(t, .58, .7)),
                  line(96, seg(t, .66, .78)),
                  line(132, seg(t, .72, .84)),
                ],
              ),
            ),
          ),
          const SizedBox(height: Space.lg),
          FilmAppear(
            pKey,
            dy: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.md,
                vertical: Space.sm,
              ),
              decoration: BoxDecoration(
                color: c.accent.withValues(alpha: c.isDark ? .2 : .12),
                borderRadius: BorderRadius.circular(Radii.pill),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.key_rounded, size: 16, color: c.accent),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Saved password, on this phone',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.tt.labelMedium!.copyWith(
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
