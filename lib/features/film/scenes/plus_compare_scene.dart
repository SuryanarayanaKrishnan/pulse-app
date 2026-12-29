import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../film_kit.dart';
import 'plus_scene_kit.dart';

/// Free and Plus side by side, for the intro film's closing chapter: the
/// free column fills first, then the Plus column adds to it. Shows what
/// each plan does, never what it costs.
class PlusCompareScene extends StatelessWidget {
  const PlusCompareScene({
    super.key,
    required this.progress,
    required this.settled,
    required this.freeTitle,
    required this.free,
    required this.paidTitle,
    required this.paid,
  });

  final Animation<double> progress;
  final bool settled;
  final String freeTitle;
  final List<String> free;
  final String paidTitle;
  final List<String> paid;

  /// Rows each column has room for.
  static const maxRows = 5;

  @override
  Widget build(BuildContext context) =>
      PlusSceneFrame(progress: progress, settled: settled, builder: _frame);

  Widget _frame(BuildContext context, double t) {
    final c = context.pc;
    final glow = seg(t, .6, .85);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: FilmAppear(
            seg(t, 0, .2),
            child: _Column(
              title: freeTitle,
              items: free.take(maxRows).toList(),
              icon: Icons.check_circle_rounded,
              color: c.positive,
              titleColor: c.textPrimary,
              t: t,
              from: .12,
              border: c.border,
            ),
          ),
        ),
        const SizedBox(width: Space.md),
        Expanded(
          child: FilmAppear(
            seg(t, .3, .5),
            child: _Column(
              title: paidTitle,
              items: paid.take(maxRows).toList(),
              icon: Icons.add_circle_rounded,
              color: c.accent,
              titleColor: c.accent,
              t: t,
              from: .42,
              border: Color.lerp(c.border, c.accent, glow)!,
              borderWidth: .5 + glow,
            ),
          ),
        ),
      ],
    );
  }
}

class _Column extends StatelessWidget {
  const _Column({
    required this.title,
    required this.items,
    required this.icon,
    required this.color,
    required this.titleColor,
    required this.t,
    required this.from,
    required this.border,
    this.borderWidth = .5,
  });

  final String title;
  final List<String> items;
  final IconData icon;
  final Color color;
  final Color titleColor;
  final double t;
  final double from;
  final Color border;
  final double borderWidth;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Container(
      height: 280,
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: border, width: borderWidth),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.tt.titleSmall!.copyWith(color: titleColor),
          ),
          const SizedBox(height: Space.sm),
          for (var i = 0; i < items.length; i++)
            FilmAppear(
              seg(t, from + i * .07, from + .14 + i * .07),
              dy: 6,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.xs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, size: 16, color: color),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        items[i],
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.tt.bodySmall!.copyWith(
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
