import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../film_kit.dart';
import 'plus_scene_kit.dart';

/// Ask Pulse on this phone, asking before it changes anything: a request,
/// the change it proposes, and the "Not now" and "Do it" buttons the real
/// assistant shows before anything is touched.
class PlusAskScene extends StatelessWidget {
  const PlusAskScene({
    super.key,
    required this.progress,
    required this.settled,
  });

  final Animation<double> progress;
  final bool settled;

  /// What a screen reader says for the picture.
  static const description =
      'A message asks Pulse to move a coffee payment to Eating out. Pulse '
      'answers with the change it would make and waits on two buttons, Not '
      'now and Do it. A note says it was worked out on this phone.';

  @override
  Widget build(BuildContext context) =>
      PlusSceneFrame(progress: progress, settled: settled, builder: _frame);

  Widget _frame(BuildContext context, double t) {
    final c = context.pc;
    final ask = c.seriesAt(3);
    final pq = seg(t, .04, .2);
    final pa = seg(t, .24, .42);
    final pr = seg(t, .4, .56);
    final pb = seg(t, .56, .72);
    // The "Do it" button glows once, as if a finger is about to press it.
    final glow = seg(t, .72, .82) * (1 - seg(t, .9, 1));
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilmAppear(
            pq,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 240),
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.lg,
                  vertical: Space.md,
                ),
                decoration: BoxDecoration(
                  color: ask,
                  borderRadius: BorderRadius.circular(Radii.lg),
                ),
                child: Text(
                  'Move my Example Cafe coffee to Eating out',
                  style: context.tt.bodyMedium!.copyWith(color: Colors.white),
                ),
              ),
            ),
          ),
          const SizedBox(height: Space.md),
          FilmAppear(
            pa,
            dy: 10,
            child: Container(
              padding: const EdgeInsets.all(Space.lg),
              decoration: filmPanel(c),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(Icons.auto_awesome_rounded, size: 18, color: ask),
                      const SizedBox(width: Space.sm),
                      Expanded(
                        child: Text(
                          'I can make this change:',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.tt.titleSmall,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.sm),
                  PlusSceneRow(
                    p: pr,
                    icon: Icons.local_cafe_outlined,
                    color: c.accent,
                    title: 'Example Cafe',
                    subtitle: 'Coffee  →  Eating out',
                  ),
                  const SizedBox(height: Space.sm),
                  FilmAppear(
                    pb,
                    dy: 6,
                    child: Row(
                      children: [
                        Expanded(
                          child: _SceneButton(label: 'Not now', filled: false),
                        ),
                        const SizedBox(width: Space.sm),
                        Expanded(
                          child: _SceneButton(
                            label: 'Do it',
                            filled: true,
                            glow: glow,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.sm),
                  FilmAppear(
                    pb,
                    dy: 0,
                    child: const PlusSceneNote(
                      icon: Icons.lock_outline_rounded,
                      text: 'Worked out on this phone',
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

class _SceneButton extends StatelessWidget {
  const _SceneButton({
    required this.label,
    required this.filled,
    this.glow = 0,
  });
  final String label;
  final bool filled;
  final double glow;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Container(
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: filled ? c.accent : c.surfaceElevated,
        borderRadius: BorderRadius.circular(Radii.pill),
        boxShadow: [
          if (glow > 0)
            BoxShadow(
              color: c.accent.withValues(alpha: .35 * glow),
              blurRadius: 12 * glow,
              spreadRadius: 2 * glow,
            ),
        ],
      ),
      child: Text(
        label,
        style: context.tt.labelLarge!.copyWith(
          color: filled ? c.onAccent : c.textPrimary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
