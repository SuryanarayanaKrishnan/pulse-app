import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/theme/tokens.dart';
import '../../data/goal_path.dart';
import 'goal_widgets.dart';
import '../../data/home_currency_providers.dart';

/// The plan as a dashed line from the day the goal was set to its date, and
/// what actually went in as a solid line up to today. The gap between them is
/// the catch-up figure, drawn as a short bracket so the number has a place.
class GoalPathChart extends ConsumerWidget {
  const GoalPathChart(this.path, {super.key, this.height = 150});
  final GoalPath path;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ccy = ref.watch(homeCurrencyProvider).code;
    final c = context.pc;
    final behind = path.catchUpMinor > 0;
    final summary = behind
        ? '${homeMinor(path.catchUpMinor, ccy)} behind the plan line'
        : path.aheadMinor > 0
        ? '${homeMinor(path.aheadMinor, ccy)} ahead of the plan line'
        : 'Right on the plan line';
    return Semantics(
      label:
          'Goal path. ${homeMinor(path.actualMinor, ccy)} so far, the plan expects '
          '${homeMinor(path.expectedMinor, ccy)} by today. $summary.',
      excludeSemantics: true,
      child: Column(
        key: const Key('goal_path'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            summary,
            key: const Key('goal_path_summary'),
            style: context.tt.labelMedium!.copyWith(
              color: behind ? c.warning : c.positive,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: Space.sm),
          SizedBox(
            height: height,
            child: CustomPaint(
              painter: _PathPainter(
                path,
                plan: c.textTertiary,
                actual: behind ? c.warning : c.accent,
                grid: c.border,
              ),
            ),
          ),
          const SizedBox(height: Space.xs),
          Row(
            children: [
              Flexible(
                child: Text(
                  monthYear(path.start),
                  overflow: TextOverflow.ellipsis,
                  style: context.tt.labelSmall,
                ),
              ),
              const Spacer(),
              Flexible(
                child: Text(
                  monthYear(path.end),
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: context.tt.labelSmall,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PathPainter extends CustomPainter {
  _PathPainter(
    this.p, {
    required this.plan,
    required this.actual,
    required this.grid,
  });
  final GoalPath p;
  final Color plan, actual, grid;

  @override
  void paint(Canvas canvas, Size size) {
    final span = math.max(1, p.end.daysSince(p.start));
    final top = math.max(p.totalMinor, p.actualMinor).toDouble();
    double x(CalDate d) =>
        (d.daysSince(p.start) / span).clamp(0.0, 1.0) * size.width;
    double y(int minor) => size.height - (minor / top) * (size.height - 6) - 3;

    // Baseline and goal line.
    final g = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, y(0)), Offset(size.width, y(0)), g);
    canvas.drawLine(
      Offset(0, y(p.totalMinor)),
      Offset(size.width, y(p.totalMinor)),
      g,
    );

    // Plan: dashed straight line.
    final dash = Paint()
      ..color = plan
      ..strokeWidth = 1.5;
    final a = Offset(0, y(0)), b = Offset(size.width, y(p.totalMinor));
    const seg = 6.0, gap = 4.0;
    final len = (b - a).distance;
    final dir = (b - a) / len;
    for (var t = 0.0; t < len; t += seg + gap) {
      canvas.drawLine(a + dir * t, a + dir * math.min(t + seg, len), dash);
    }

    // Actual: steps up on each contribution day.
    final line = Path()..moveTo(x(p.points.first.$1), y(p.points.first.$2));
    var last = p.points.first.$2;
    for (final (d, v) in p.points.skip(1)) {
      line.lineTo(x(d), y(last));
      line.lineTo(x(d), y(v));
      last = v;
    }
    final fill = Path.from(line)
      ..lineTo(x(p.today), y(0))
      ..lineTo(0, y(0))
      ..close();
    canvas.drawPath(fill, Paint()..color = actual.withValues(alpha: 0.12));
    canvas.drawPath(
      line,
      Paint()
        ..color = actual
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );

    // Today: the dot, and the gap to the plan as a bracket.
    final tx = x(p.today);
    canvas.drawCircle(
      Offset(tx, y(p.actualMinor)),
      4.5,
      Paint()..color = actual,
    );
    if (p.catchUpMinor > 0) {
      final br = Paint()
        ..color = actual
        ..strokeWidth = 1.5;
      canvas.drawLine(
        Offset(tx, y(p.actualMinor) - 6),
        Offset(tx, y(p.expectedMinor)),
        br,
      );
      canvas.drawCircle(
        Offset(tx, y(p.expectedMinor)),
        3,
        Paint()
          ..color = plan
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_PathPainter o) =>
      o.p != p || o.plan != plan || o.actual != actual || o.grid != grid;
}
