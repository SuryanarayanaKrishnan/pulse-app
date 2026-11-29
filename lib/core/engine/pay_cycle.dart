/// Salary-cycle ("payday to payday") maths, pure. UAE pay lands between the
/// 25th and the 1st, so a budget that resets on the 1st splits one salary
/// across two budgets. A cycle runs from one payday to the day before the
/// next, and is named by the month it starts in (the 25 Nov to 24 Dec cycle
/// is "November"), which is also how the budget keys its months.
///
/// Card cashback caps and statement cycles do not use this: they follow each
/// card's own statement date.
library;

import 'dart:math' as math;

import 'dates.dart';
import 'flex_budget.dart' show monthKeyOf;
import 'rewards.dart' show daysInMonth;

/// Where the payday behind the cycle came from.
enum PayCycleSource {
  /// Chosen by hand in settings.
  chosen,

  /// Found from salary credits in the ledger.
  detected,

  /// The payday typed in with the salary.
  salary,

  /// Nothing known: the calendar month.
  calendar,
}

/// One cycle: [start] to [end], both inclusive.
class PayCycle {
  const PayCycle(this.start, this.nextStart);

  /// The payday that opened this cycle.
  final CalDate start;

  /// The next payday, which opens the following cycle.
  final CalDate nextStart;

  CalDate get end => nextStart.addDays(-1);
  int get lengthDays => nextStart.daysSince(start);

  /// Days from [today] to the end of the cycle, today included. At least 1.
  int daysLeft(CalDate today) => math.max(1, nextStart.daysSince(today));

  /// Days until the next payday (0 on payday itself is never returned: on
  /// payday a new cycle has just started).
  int daysUntilPayday(CalDate today) => nextStart.daysSince(today);

  bool contains(CalDate d) => d >= start && d < nextStart;

  /// The budget month this cycle is filed under (`YYYY-MM-01`).
  String get key => monthKeyOf(start.year * 12 + start.month - 1);
}

/// [payday] (1 to 31) in a month, shortened to the month's last day.
CalDate _paydayIn(int year, int month, int payday) {
  final idx = year * 12 + month - 1;
  final y = idx ~/ 12, m = idx % 12 + 1;
  return CalDate(y, m, math.min(payday, daysInMonth(y, m)));
}

/// The cycle that contains [d] when pay lands on [payday].
PayCycle payCycleOn(CalDate d, int payday) {
  final p = payday.clamp(1, 31);
  final thisMonth = _paydayIn(d.year, d.month, p);
  if (d >= thisMonth) {
    return PayCycle(thisMonth, _paydayIn(d.year, d.month + 1, p));
  }
  return PayCycle(_paydayIn(d.year, d.month - 1, p), thisMonth);
}

/// The cycle filed under [month] of [year]: the one that starts on payday in
/// that month.
PayCycle payCycleStartingIn(int year, int month, int payday) =>
    payCycleOn(_paydayIn(year, month, payday.clamp(1, 31)), payday);

/// The budget month (`YYYY-MM-01`) that [d] falls in. With payday 1 this is
/// the calendar month.
String cycleKeyFor(CalDate d, int payday) => payCycleOn(d, payday).key;

/// The payday day (1 to 31) the salary credits point to: the middle of the
/// first-credit days over the last [months] months. Null with fewer than two
/// months of evidence. [credits] are dates of salary credits.
int? detectPayday(Iterable<CalDate> credits, CalDate today, {int months = 4}) {
  final firstOfMonth = <int, int>{};
  final since = today.addDays(-31 * months);
  for (final d in credits) {
    if (d < since || d > today) continue;
    final k = d.year * 12 + d.month - 1;
    final cur = firstOfMonth[k];
    if (cur == null || d.day < cur) firstOfMonth[k] = d.day;
  }
  if (firstOfMonth.length < 2) return null;
  final days = firstOfMonth.values.toList()..sort();
  return days[days.length ~/ 2];
}

/// What the app runs on: the payday and why.
class PayCycleInfo {
  const PayCycleInfo(this.payday, this.source);

  /// Calendar months.
  static const calendar = PayCycleInfo(1, PayCycleSource.calendar);

  final int payday;
  final PayCycleSource source;

  /// True when budgets run on the calendar month.
  bool get isCalendar => payday == 1;

  PayCycle on(CalDate today) => payCycleOn(today, payday);
}

/// Picks the payday: the one chosen by hand, else the one the ledger shows,
/// else the day typed in with the salary, else the calendar month. A chosen
/// 1 means "calendar month on purpose".
PayCycleInfo resolvePayCycle({int? chosen, int? detected, int? salaryDay}) {
  if (chosen != null && chosen >= 1 && chosen <= 31) {
    return PayCycleInfo(chosen, PayCycleSource.chosen);
  }
  if (detected != null) return PayCycleInfo(detected, PayCycleSource.detected);
  if (salaryDay != null && salaryDay >= 1 && salaryDay <= 31) {
    return PayCycleInfo(salaryDay, PayCycleSource.salary);
  }
  return PayCycleInfo.calendar;
}
