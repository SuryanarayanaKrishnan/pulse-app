import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../film_kit.dart';
import 'plus_scene_kit.dart';

/// Niche card intel: a rare two-card combo, its steps, the date its offer
/// ends and where it was checked, the way the Cards tab shows one.
class PlusCardIntelScene extends StatelessWidget {
  const PlusCardIntelScene({
    super.key,
    required this.progress,
    required this.settled,
  });

  final Animation<double> progress;
  final bool settled;

  static const description =
      'A card combo marked Plus: pay with one example card, then top it up '
      'from another. A note says the offer runs until the end of March, and '
      'a line says it was verified this week from two sources.';

  @override
  Widget build(BuildContext context) =>
      PlusSceneFrame(progress: progress, settled: settled, builder: _frame);

  Widget _frame(BuildContext context, double t) {
    final c = context.pc;
    Widget step(String n, String text, double p) => FilmAppear(
      p,
      dx: -10,
      dy: 0,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.surfaceElevated,
                shape: BoxShape.circle,
              ),
              child: Text(n, style: context.tt.labelMedium),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.tt.bodyMedium,
              ),
            ),
          ],
        ),
      ),
    );
    // The card peeks out above the combo, the way a combo names the cards
    // it uses.
    return Stack(
      alignment: Alignment.bottomCenter,
      children: [
        Positioned(
          top: 0,
          child: FilmAppear(
            seg(t, 0, .2),
            child: Transform.rotate(
              angle: -.05,
              child: const FilmMiniCard(
                name: 'Example Rewards',
                tint: Color(0xFF2F6E5A),
                last4: '4021',
              ),
            ),
          ),
        ),
        FilmAppear(
          seg(t, .15, .35),
          dy: 14,
          child: Container(
            width: 280,
            padding: const EdgeInsets.all(Space.lg),
            decoration: filmPanel(c),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    PlusSceneWell(Icons.layers_outlined, color: c.accent),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: Text(
                        'Stack two cards at the supermarket',
                        maxLines: 2,
                        style: context.tt.titleSmall,
                      ),
                    ),
                    const SizedBox(width: Space.sm),
                    const PlusScenePill('Plus'),
                  ],
                ),
                const SizedBox(height: Space.xs),
                step('1', 'Pay with Example Rewards', seg(t, .32, .48)),
                step('2', 'Top up from Example Cash', seg(t, .42, .58)),
                FilmAppear(
                  seg(t, .56, .7),
                  dy: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Space.sm,
                      vertical: Space.xs,
                    ),
                    decoration: BoxDecoration(
                      color: c.warning.withValues(alpha: .14),
                      borderRadius: BorderRadius.circular(Radii.sm),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.schedule_rounded,
                          size: 14,
                          color: c.warning,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Offer ends 31 March',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.tt.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: Space.sm),
                FilmAppear(
                  seg(t, .66, .8),
                  dy: 0,
                  child: const PlusSceneNote(
                    icon: Icons.verified_outlined,
                    text: 'Verified this week · 2 sources',
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
