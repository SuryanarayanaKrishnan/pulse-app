import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/engine/dates.dart';
import '../core/engine/rewards.dart' show daysInMonth;
import '../core/engine/salary.dart';
import '../core/engine/subscriptions.dart';
import 'models.dart';
import 'providers.dart';
import 'recurring_providers.dart';

/// Setup filled in from history Pulse already read (#337): "We found salary
/// of AED X on the 25th, right?" instead of typing it. Built only from
/// salary credits the ledger already holds (the repository files a credit
/// as salary when its wording says so, `salary.dart`); the salary Pulse
/// plans from a typed-in figure is never evidence. Nothing here is saved:
/// the setup screen saves only once the person confirms.
class DetectedSalary {
  const DetectedSalary({
    required this.amountMinor,
    required this.day,
    required this.lastPaid,
    this.employer,
  });

  /// The latest month's salary credits, fils (AED).
  final int amountMinor;

  /// The day of the month it usually lands.
  final int day;

  /// The latest payday on or before today (the start of the budget month).
  final CalDate lastPaid;
  final String? employer;
}

/// Salary credits older than this are not offered: pay may have changed.
const detectedSalaryDays = 100;

/// Pure: the salary the ledger shows, or null when none landed in the last
/// [detectedSalaryDays] days, in the home currency (#579); a credit with no
/// rate to it is left out.
DetectedSalary? detectedSalaryOf(List<Transaction> txs, CalDate today) {
  final since = today.addDays(-detectedSalaryDays);
  final pays = [
    for (final t in txs)
      if (t.isIncome &&
          !t.excluded &&
          t.category.id == SpendCategory.salary.id &&
          !t.id.startsWith('salary-plan-') &&
          t.inHome &&
          // The floor is an AED figure; [Transaction.amount] is AED for every
          // payment that has a rate.
          (t.currency != 'AED' || (t.amount * 100).round() >= minSalaryMinor) &&
          toDubaiDate(t.date) >= since &&
          toDubaiDate(t.date) <= today)
        SalaryPayment(
          toDubaiDate(t.date),
          (t.homeAmount! * 100).round(),
          t.merchant.trim().isEmpty ? null : t.merchant.trim(),
          t.homeCurrency,
        ),
  ];
  if (pays.isEmpty) return null;
  final s = summariseSalary(pays, today);
  final day = s.typicalDay;
  final amount = s.latestMonthMinor;
  if (day == null || amount == null || amount <= 0) return null;
  CalDate onDay(int y, int m) =>
      CalDate(y, m, math.min(day, daysInMonth(y, m)));
  var last = onDay(today.year, today.month);
  if (last > today) {
    last = onDay(
      today.month == 1 ? today.year - 1 : today.year,
      today.month == 1 ? 12 : today.month - 1,
    );
  }
  final employer = s.employers.isEmpty ? null : s.employers.first.$1;
  return DetectedSalary(
    amountMinor: amount,
    day: day,
    lastPaid: last,
    employer: employer,
  );
}

final detectedSalaryProvider = FutureProvider<DetectedSalary?>((ref) async {
  final txs = await ref.watch(transactionsProvider.future);
  return detectedSalaryOf(txs, ref.watch(recurringTodayProvider));
});

/// Subscriptions Pulse found that the person has not answered yet, for the
/// keep / remove step in setup. Soonest renewal first.
final setupSubscriptionsProvider = FutureProvider<List<SubItem>>((ref) async {
  final radar = await ref.watch(subRadarProvider.future);
  return [
    for (final i in radar.items)
      if (!i.confirmed) i,
  ]..sort((a, b) {
    final c = a.nextOn.compareTo(b.nextOn);
    return c != 0 ? c : a.merchant.compareTo(b.merchant);
  });
});
