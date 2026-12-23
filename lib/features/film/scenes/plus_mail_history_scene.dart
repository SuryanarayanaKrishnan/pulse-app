import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../film_kit.dart';
import 'plus_scene_kit.dart';

/// Your full email history: the free first scan's 30 days, then the Plus
/// look-back reaching across the year, with older bank alerts arriving.
class PlusMailHistoryScene extends StatelessWidget {
  const PlusMailHistoryScene({
    super.key,
    required this.progress,
    required this.settled,
  });

  final Animation<double> progress;
  final bool settled;

  static const description =
      'A timeline of a mailbox. A short stretch marked Free covers the last '
      '30 days, then a longer stretch marked Plus reaches back 12 months, and '
      'bank alerts from earlier months arrive in a list.';

  @override
  Widget build(BuildContext context) =>
      PlusSceneFrame(progress: progress, settled: settled, builder: _frame);

  Widget _frame(BuildContext context, double t) {
    final c = context.pc;
    final pFree = seg(t, .1, .28);
    final pPlus = seg(t, .32, .62, Curves.easeInOutCubic);
    return Center(
      child: FilmAppear(
        seg(t, 0, .12),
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
                  PlusSceneWell(Icons.mail_outline_rounded, color: c.accent),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Text('Your Gmail', style: context.tt.titleSmall),
                  ),
                ],
              ),
              const SizedBox(height: Space.lg),
              // Newest on the right: the free stretch is the last 30 days,
              // and the Plus stretch grows back toward the left.
              SizedBox(
                height: 10,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final w = box.maxWidth;
                    final freeW = w * .12;
                    return Stack(
                      children: [
                        Container(
                          decoration: BoxDecoration(
                            color: c.surfaceElevated,
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                        PositionedDirectional(
                          end: 0,
                          top: 0,
                          bottom: 0,
                          width: freeW + (w - freeW) * pPlus,
                          child: Container(
                            decoration: BoxDecoration(
                              color: c.accent,
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                        ),
                        PositionedDirectional(
                          end: 0,
                          top: 0,
                          bottom: 0,
                          width: freeW * pFree,
                          child: Container(
                            decoration: BoxDecoration(
                              color: c.positive,
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: Space.sm),
              Row(
                children: [
                  Expanded(
                    child: Opacity(
                      opacity: pPlus,
                      child: Text(
                        'Plus · 12 months',
                        style: context.tt.labelMedium!.copyWith(
                          color: c.accent,
                        ),
                      ),
                    ),
                  ),
                  Opacity(
                    opacity: pFree,
                    child: Text(
                      'Free · 30 days',
                      style: context.tt.labelMedium!.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.md),
              for (final (i, m) in const ['November', 'March'].indexed)
                PlusSceneRow(
                  p: seg(t, .58 + i * .1, .74 + i * .1),
                  icon: Icons.account_balance_outlined,
                  color: c.textSecondary,
                  title: 'Example Bank card alert',
                  subtitle: 'Found in $m',
                ),
            ],
          ),
        ),
      ),
    );
  }
}
