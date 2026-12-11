import 'dart:math' as math;

import '../core/engine/dates.dart';
import '../core/engine/goals.dart';
import '../core/utils/app_clock.dart';
import 'goal_models.dart';

/// Where a dated goal should be today if it moved in a straight line from the
/// day it was set to its target date, and how far it is from that line.
///
/// "Progress" here is always money towards the goal: saved for a save goal,
/// paid off for a pay down goal, so one chart and one sentence work for both.
class GoalPath {
  const GoalPath({
    required this.start,
    required this.end,
    required this.today,
    required this.totalMinor,
    required this.expectedMinor,
    required this.actualMinor,
    required this.points,
  });

  final CalDate start, end, today;

  /// The whole distance: target minus starting amount, or the debt to clear.
  final int totalMinor;

  /// Progress the plan line expects by today.
  final int expectedMinor;

  /// Progress made so far.
  final int actualMinor;

  /// Progress over time, oldest first, one point per contribution day,
  /// starting at [start] and ending at [today].
  final List<(CalDate, int)> points;

  /// Money to put in now to be back on the line (0 when on or ahead),
  /// rounded up to a whole dirham so it is an amount people actually move.
  int get catchUpMinor {
    final gap = expectedMinor - actualMinor;
    return gap <= 0 ? 0 : (gap + 99) ~/ 100 * 100;
  }

  /// Money ahead of the line (0 when behind).
  int get aheadMinor => math.max(0, actualMinor - expectedMinor);

  /// 0..1 of the way through the time.
  double get timeElapsed {
    final span = end.daysSince(start);
    if (span <= 0) return 1;
    return (today.daysSince(start) / span).clamp(0.0, 1.0).toDouble();
  }
}

/// The plan line and the progress line for [v], or null when the goal has no
/// target date, follows a linked account, or is already done.
GoalPath? goalPath(GoalView v, {CalDate? today}) {
  final rec = v.record;
  final end = rec.targetDate;
  if (end == null || v.linked || v.state.done) return null;
  final start = v.input.createdOn;
  final now = today ?? toDubaiDate(AppClock.now());
  // Pay down: the target is the balance to reach (0 = cleared).
  final total = math.max(
    0,
    v.isPaydown
        ? rec.startMinor - rec.targetMinor
        : rec.targetMinor - rec.startMinor,
  );
  if (total <= 0 || end <= start) return null;

  final span = end.daysSince(start);
  final elapsed = now.daysSince(start).clamp(0, span);
  final expected = (total * elapsed / span).round();

  // Contributions are newest first on the view; walk them oldest first.
  final byDay = <CalDate, int>{};
  for (final c in v.contributions) {
    byDay.update(
      c.date,
      (a) => a + c.amountMinor,
      ifAbsent: () => c.amountMinor,
    );
  }
  final days = byDay.keys.where((d) => d <= now).toList()..sort();
  var run = 0;
  final points = <(CalDate, int)>[(start, 0)];
  for (final d in days) {
    run += byDay[d]!;
    points.add((d < start ? start : d, math.max(0, run)));
  }
  final actual = math.max(
    0,
    v.isPaydown
        ? rec.startMinor - v.state.currentMinor
        : v.state.currentMinor - rec.startMinor,
  );
  points.add((now, actual));

  return GoalPath(
    start: start,
    end: end,
    today: now,
    totalMinor: total,
    expectedMinor: expected,
    actualMinor: actual,
    points: points,
  );
}

/// Quick amounts for the contribution sheet, most useful first, no repeats:
/// what closes today's gap, the monthly plan, and what finishes the goal.
List<(String, int)> quickAmounts(GoalView v, {CalDate? today}) {
  final out = <(String, int)>[];
  final seen = <int>{};
  void add(String label, int? minor) {
    if (minor == null || minor <= 0 || !seen.add(minor)) return;
    out.add((label, minor));
  }

  add('Catch up', goalPath(v, today: today)?.catchUpMinor);
  add('Monthly plan', v.plannedMinor);
  add(v.isPaydown ? 'Pay it all' : 'Finish it', v.state.remainingMinor);
  return out;
}

/// The paces where a goal sits under its line.
bool isBehind(GoalView v) => v.pace == GoalPace.behind;
