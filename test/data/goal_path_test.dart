import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/goals.dart';
import 'package:pulse/data/goal_models.dart';
import 'package:pulse/data/goal_path.dart';

GoalView view({
  GoalKind kind = GoalKind.save,
  int target = 1200000,
  int start = 0,
  int current = 0,
  CalDate? date = const CalDate(2027, 1, 1),
  List<GoalContribution> contributions = const [],
  bool done = false,
  String? linked,
  int planned = 100000,
  GoalPace pace = GoalPace.onTrack,
}) {
  final rec = GoalRecord(
    id: 'g',
    name: 'Trip',
    kind: kind,
    targetMinor: target,
    startMinor: start,
    targetDate: date,
    linkedRef: linked,
    createdAt: DateTime(2026, 1, 1),
  );
  final remaining = kind == GoalKind.save ? target - current : current;
  return GoalView(
    record: rec,
    input: GoalInput(
      id: 'g',
      kind: kind,
      targetMinor: target,
      startMinor: start,
      createdOn: const CalDate(2026, 1, 1),
    ),
    state: GoalState(
      currentMinor: current,
      remainingMinor: remaining < 0 ? 0 : remaining,
      progress: 0,
      done: done,
    ),
    pace: pace,
    plannedMinor: planned,
    suggestedMinor: null,
    reservedMinor: 0,
    contributions: contributions,
  );
}

GoalContribution add(int minor, CalDate d) =>
    GoalContribution(id: '$minor-$d', goalId: 'g', amountMinor: minor, date: d);

int ceilAed(int minor) => (minor + 99) ~/ 100 * 100;

void main() {
  // 365 days from 1 Jan 2026 to 1 Jan 2027; 1 Jul is day 181.
  const july = CalDate(2026, 7, 1);

  test('a save goal behind the line owes the gap', () {
    final p = goalPath(
      view(
        current: 400000,
        contributions: [
          add(150000, const CalDate(2026, 5, 1)),
          add(250000, const CalDate(2026, 2, 1)),
        ],
      ),
      today: july,
    )!;
    expect(p.totalMinor, 1200000);
    expect(p.expectedMinor, (1200000 * 181 / 365).round());
    expect(p.actualMinor, 400000);
    expect(p.catchUpMinor, ceilAed(p.expectedMinor - 400000));
    expect(p.aheadMinor, 0);
    expect(p.timeElapsed, closeTo(181 / 365, 1e-9));
    // Starts at zero, steps on each contribution day (oldest first), ends today.
    expect(p.points.map((e) => e.$2), [0, 250000, 400000, 400000]);
    expect(p.points.first.$1, const CalDate(2026, 1, 1));
    expect(p.points.last.$1, july);
  });

  test('a goal ahead of the line owes nothing', () {
    final p = goalPath(view(current: 900000), today: july)!;
    expect(p.catchUpMinor, 0);
    expect(p.aheadMinor, 900000 - p.expectedMinor);
  });

  test('a starting balance is not counted as progress', () {
    final p = goalPath(
      view(start: 200000, current: 200000, target: 1200000),
      today: july,
    )!;
    expect(p.totalMinor, 1000000);
    expect(p.actualMinor, 0);
  });

  test('pay down: progress is what has been paid off', () {
    final p = goalPath(
      view(kind: GoalKind.paydown, target: 0, start: 500000, current: 400000),
      today: july,
    )!;
    expect(p.totalMinor, 500000);
    expect(p.actualMinor, 100000);
    expect(p.catchUpMinor, ceilAed((500000 * 181 / 365).round() - 100000));
  });

  test('no date, linked, done or a finished line gives no path', () {
    expect(goalPath(view(date: null), today: july), isNull);
    expect(goalPath(view(linked: 'acct'), today: july), isNull);
    expect(goalPath(view(done: true), today: july), isNull);
    expect(
      goalPath(view(date: const CalDate(2025, 12, 1)), today: july),
      isNull,
    );
  });

  test('after the date the whole goal is expected', () {
    final p = goalPath(view(current: 0), today: const CalDate(2027, 3, 1))!;
    expect(p.expectedMinor, 1200000);
    expect(p.timeElapsed, 1);
  });

  test('quick amounts: catch up, plan and finish, without repeats', () {
    final v = view(current: 400000, planned: 100000);
    final q = quickAmounts(v, today: july);
    expect(q.map((e) => e.$1), ['Catch up', 'Monthly plan', 'Finish it']);
    expect(q.last.$2, 800000);

    // On track: no catch-up; same plan and remainder appear once.
    final even = quickAmounts(
      view(current: 1100000, planned: 100000),
      today: july,
    );
    expect(even.map((e) => e.$1), ['Monthly plan']);

    final pay = quickAmounts(
      view(
        kind: GoalKind.paydown,
        target: 0,
        start: 500000,
        current: 300000,
        planned: 0,
      ),
      today: july,
    );
    expect(pay.map((e) => e.$1), ['Catch up', 'Pay it all']);
  });
}
