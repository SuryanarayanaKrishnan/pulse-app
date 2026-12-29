import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/plural.dart';
import '../engine/dates.dart';
import '../theme/tokens.dart';
import '../utils/money.dart';

/// The last [days] days of spending as small bars, today's in white, with a
/// dashed line at today's allowance. No axes and no legend: only the shape
/// of the fortnight and where today stands.
class SpendBars extends StatelessWidget {
  const SpendBars({
    super.key,
    required this.days,
    required this.today,
    required this.pace,
    this.usedLabel,
    this.over = false,
    this.currency = 'AED',
  });

  /// The currency [days] and [pace] are in: the home currency (#583).
  final String currency;

  /// Spending per day, oldest first; the last is today.
  final List<double> days;
  final CalDate today;

  /// Today's allowance, drawn as the dashed line (none when zero).
  final double pace;

  /// "62% used", beside "Today" under the chart.
  final String? usedLabel;

  /// Today is over its allowance: today's bar turns amber.
  final bool over;

  static const height = 40.0;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final caption = context.tt.labelSmall?.copyWith(
      color: c.textTertiary,
      fontSize: 11,
      fontWeight: FontWeight.w500,
    );
    final first = today.addDays(-(days.length - 1));
    final still = MediaQuery.disableAnimationsOf(context);
    final label =
        'Spending over the last ${counted(days.length, 'day')}. Today '
        '${Money.fmt(days.last, currency, decimals: false)}'
        '${pace > 0 ? ', today\'s allowance ${Money.fmt(pace, currency, decimals: false)}' : ''}.';
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: height,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: still ? 1 : 0, end: 1),
              duration: still
                  ? Duration.zero
                  : const Duration(milliseconds: 300),
              curve: Motion.curve,
              builder: (_, t, _) => CustomPaint(
                size: const Size.fromHeight(height),
                painter: _BarsPainter(
                  days: days,
                  pace: pace,
                  grow: t,
                  bar: c.accent.withValues(alpha: 0.42),
                  stub: c.textPrimary.withValues(alpha: 0.16),
                  todayBar: over ? c.warning : c.textPrimary,
                  line: c.accent.withValues(alpha: 0.85),
                ),
              ),
            ),
          ),
          const SizedBox(height: Space.sm - 2),
          Row(
            children: [
              Text(
                DateFormat('d MMM').format(first.toUtcMidnight()),
                style: caption,
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  usedLabel == null ? 'Today' : 'Today · $usedLabel',
                  style: caption?.copyWith(color: c.textSecondary),
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.days,
    required this.pace,
    required this.grow,
    required this.bar,
    required this.stub,
    required this.todayBar,
    required this.line,
  });
  final List<double> days;
  final double pace;
  final double grow;
  final Color bar, stub, todayBar, line;

  @override
  void paint(Canvas canvas, Size size) {
    final n = days.length;
    if (n == 0) return;
    final top = [...days, pace].fold<double>(0, math.max);
    final slot = size.width / n;
    final w = math.min(8.0, slot * 0.5);
    const stubH = 3.0;
    // Room above the tallest bar so the dashed line never sits on the edge.
    final scale = top <= 0 ? 0.0 : (size.height - 2) / top;
    for (var i = 0; i < n; i++) {
      final v = days[i];
      final isToday = i == n - 1;
      if (v <= 0 && !isToday) {
        // A quiet dot for a day with nothing spent.
        canvas.drawCircle(
          Offset(slot * (i + 0.5), size.height - stubH / 2 - 0.5),
          stubH / 2 + 0.5,
          Paint()..color = stub,
        );
        continue;
      }
      final h = v <= 0 ? stubH : math.max(w, v * scale * grow);
      final x = slot * (i + 0.5) - w / 2;
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, size.height - h, w, h),
        Radius.circular(w / 2),
      );
      canvas.drawRRect(
        r,
        Paint()..color = isToday ? todayBar : (v <= 0 ? stub : bar),
      );
    }
    if (pace > 0 && scale > 0) {
      final y = size.height - pace * scale;
      final p = Paint()
        ..color = line
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round;
      const dash = 3.0, gap = 4.0;
      for (var x = 0.0; x < size.width; x += dash + gap) {
        canvas.drawLine(
          Offset(x, y),
          Offset(math.min(x + dash, size.width), y),
          p,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.grow != grow ||
      old.pace != pace ||
      old.days != days ||
      old.todayBar != todayBar;
}
