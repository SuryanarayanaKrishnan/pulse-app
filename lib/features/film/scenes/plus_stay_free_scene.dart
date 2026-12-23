import 'package:material_ui/material_ui.dart';

import '../../../core/entitlement/tier_copy.dart';
import '../../../core/theme/tokens.dart';
import '../film_kit.dart';
import 'plus_scene_kit.dart';

/// The Plus film's last picture: what stays free for everyone, taken from
/// the paywall's own list ([kAlwaysFree]) so the two never disagree.
class PlusStayFreeScene extends StatelessWidget {
  const PlusStayFreeScene({
    super.key,
    required this.progress,
    required this.settled,
  });

  final Animation<double> progress;
  final bool settled;

  /// How many of [kAlwaysFree] the picture has room for.
  static const shown = 4;

  static String get description =>
      'A checklist of what never needs $kPaidTierShortName ticks off: '
      '${kAlwaysFree.take(shown).join(', ')}.';

  @override
  Widget build(BuildContext context) =>
      PlusSceneFrame(progress: progress, settled: settled, builder: _frame);

  Widget _frame(BuildContext context, double t) {
    final c = context.pc;
    final items = kAlwaysFree.take(shown).toList();
    return Center(
      child: FilmAppear(
        seg(t, 0, .2),
        child: Container(
          width: 280,
          padding: const EdgeInsets.all(Space.lg),
          decoration: filmPanel(c),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  PlusSceneWell(
                    Icons.favorite_outline_rounded,
                    color: c.positive,
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Text(
                      'Always free',
                      maxLines: 2,
                      style: context.tt.titleSmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.sm),
              for (var i = 0; i < items.length; i++)
                _Tick(text: items[i], p: seg(t, .2 + i * .12, .36 + i * .12)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tick extends StatelessWidget {
  const _Tick({required this.text, required this.p});
  final String text;
  final double p;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return FilmAppear(
      p,
      dx: -8,
      dy: 0,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.xs + 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Transform.scale(
              scale: .6 + .4 * p,
              child: Icon(
                Icons.check_circle_rounded,
                size: 20,
                color: c.positive,
              ),
            ),
            const SizedBox(width: Space.sm),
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
  }
}
