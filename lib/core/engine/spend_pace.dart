/// Month-to-date spending against last month by the same day, and against an
/// even pace through the month's budget. Pure Dart: no Flutter, no I/O.
library;

import 'dates.dart';
import 'pay_cycle.dart';

class SpendPace {
  const SpendPace({
    required this.thisMonth,
    required this.lastMonth,
    required this.budget,
    required this.days,
  });

  /// Cumulative spend at the end of each day 1..[days] of this month.
  final List<double> thisMonth;

  /// Cumulative spend last month over the same days.
  final List<double> lastMonth;

  /// An even pace through the monthly budget, same days. Empty without one.
  final List<double> budget;

  /// Days so far this month (today included).
  final int days;

  double get spentSoFar => thisMonth.isEmpty ? 0 : thisMonth.last;
  double get lastMonthSameDay => lastMonth.isEmpty ? 0 : lastMonth.last;

  /// Positive: spending more than last month by this day.
  double get vsLastMonth => spentSoFar - lastMonthSameDay;

  /// Positive: ahead of an even pace through the budget (spending too fast).
  double? get vsBudgetPace => budget.isEmpty ? null : spentSoFar - budget.last;

  /// A chart needs two points to draw a line.
  bool get drawable => days >= 2;
}

int daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

/// [spend] is every payment that counts as spending (no income, transfers or
/// excluded rows), as a date and a positive amount. [today] decides the
/// budget month and how many days are shown. The budget month is the pay
/// cycle [payday] opens (the calendar month for payday 1), the same period
/// the budget it is drawn against is set for: on 2 Dec with payday 25 "this
/// month" is the cycle that began on 25 Nov, not December.
SpendPace spendPace(
  Iterable<({DateTime date, double amount})> spend,
  DateTime today, {
  double? monthlyBudget,
  int payday = 1,
}) {
  final day = toDubaiDate(today);
  final cycle = payCycleOn(day, payday);
  final prev = payCycleOn(cycle.start.addDays(-1), payday);
  final days = day.daysSince(cycle.start) + 1;
  final thisDaily = List<double>.filled(days, 0);
  final lastDaily = List<double>.filled(days, 0);
  for (final s in spend) {
    // A refund (negative) takes its amount back off the day it came.
    if (s.amount == 0) continue;
    final d = toDubaiDate(s.date);
    if (cycle.contains(d)) {
      final i = d.daysSince(cycle.start);
      if (i < days) thisDaily[i] += s.amount;
    } else if (prev.contains(d)) {
      // A day past the end of a shorter cycle does not exist; the rest of
      // this cycle simply carries last cycle's total.
      final i = d.daysSince(prev.start);
      if (i < days) lastDaily[i] += s.amount;
    }
  }
  List<double> running(List<double> daily) {
    var sum = 0.0;
    return [for (final v in daily) sum += v];
  }

  final dim = cycle.lengthDays;
  return SpendPace(
    thisMonth: running(thisDaily),
    lastMonth: running(lastDaily),
    budget: monthlyBudget == null || monthlyBudget <= 0
        ? const []
        : [for (var d = 1; d <= days; d++) monthlyBudget * d / dim],
    days: days,
  );
}
