/// Month-to-date spending against last month by the same day, and against an
/// even pace through the month's budget. Pure Dart: no Flutter, no I/O.
library;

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
/// excluded rows), as a date and a positive amount. [today] decides the month
/// and how many days are shown.
SpendPace spendPace(
  Iterable<({DateTime date, double amount})> spend,
  DateTime today, {
  double? monthlyBudget,
}) {
  final days = today.day;
  final prev = DateTime(today.year, today.month - 1);
  final thisDaily = List<double>.filled(days, 0);
  final lastDaily = List<double>.filled(days, 0);
  for (final s in spend) {
    if (s.amount <= 0) continue;
    if (s.date.year == today.year && s.date.month == today.month) {
      if (s.date.day <= days) thisDaily[s.date.day - 1] += s.amount;
    } else if (s.date.year == prev.year && s.date.month == prev.month) {
      // A day past the end of a shorter month does not exist; the rest of
      // this month simply carries last month's total.
      if (s.date.day <= days) lastDaily[s.date.day - 1] += s.amount;
    }
  }
  List<double> running(List<double> daily) {
    var sum = 0.0;
    return [for (final v in daily) sum += v];
  }

  final dim = daysInMonth(today.year, today.month);
  return SpendPace(
    thisMonth: running(thisDaily),
    lastMonth: running(lastDaily),
    budget: monthlyBudget == null || monthlyBudget <= 0
        ? const []
        : [for (var d = 1; d <= days; d++) monthlyBudget * d / dim],
    days: days,
  );
}
