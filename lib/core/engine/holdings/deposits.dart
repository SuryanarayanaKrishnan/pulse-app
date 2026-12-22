/// Fixed deposit interest and maturity (#545). Pure.
///
/// Conventions (the common Indian and UAE bank ones; banks differ a little,
/// so the app calls these values estimates):
/// - Compounding monthly, quarterly, half-yearly or yearly: interest is added
///   at the end of each whole period counted in calendar months from the
///   start date; the broken part of a period earns simple interest on the
///   actual days / 365.
/// - [Compounding.atMaturity]: simple interest on the actual days / 365.
/// - [DepositPayout.periodic]: interest is paid out as it comes, so the
///   balance stays the principal and the interest is simple.
/// - Before the start the value is the principal; from the maturity date on
///   it is the maturity value (it stops growing).
/// - A value on a date counts the days before that date (the start date earns
///   nothing yet), so interest between two dates covers [from, to).
///
/// The maths is exact (rational, with [BigInt]); the result is rounded half
/// to even once, at the end, to whole minor units.
library;

import '../dates.dart';
import 'holding_meta.dart';

/// [d] plus [months] calendar months, the day clamped to the month's end
/// (31 Jan + 1 month = 28 or 29 Feb).
CalDate depositAddMonths(CalDate d, int months) {
  final total = d.year * 12 + (d.month - 1) + months;
  final y = total ~/ 12, m = total % 12 + 1;
  final last = DateTime.utc(y, m + 1, 0).day;
  return CalDate(y, m, d.day > last ? last : d.day);
}

/// Whole calendar months from [start] to [end] when [end] is exactly that
/// many months after [start] (as [depositAddMonths] counts), else null.
int? wholeMonthsBetween(CalDate start, CalDate end) {
  if (end <= start) return null;
  var n = (end.year - start.year) * 12 + end.month - start.month;
  if (depositAddMonths(start, n) > end) n--;
  return n > 0 && depositAddMonths(start, n) == end ? n : null;
}

int? _monthsPerPeriod(Compounding c) => switch (c) {
  Compounding.monthly => 1,
  Compounding.quarterly => 3,
  Compounding.halfYearly => 6,
  Compounding.yearly => 12,
  Compounding.atMaturity => null,
};

final _bpsYearDays = BigInt.from(10000 * 365);

/// [num] / [den] rounded half to even.
int _roundHalfEven(BigInt num, BigInt den) {
  final neg = (num.isNegative != den.isNegative) && num != BigInt.zero;
  final n = num.abs(), d = den.abs();
  var q = n ~/ d;
  final r2 = (n - q * d) * BigInt.two;
  if (r2 > d || (r2 == d && q.isOdd)) q += BigInt.one;
  return (neg ? -q : q).toInt();
}

/// [on] clamped into [start, maturity].
CalDate _clamp(DepositMeta m, CalDate on) {
  if (on <= m.startOn || m.maturesOn <= m.startOn) return m.startOn;
  return on >= m.maturesOn ? m.maturesOn : on;
}

/// Exact value of a cumulative deposit on [on], as a fraction.
(BigInt, BigInt) _cumulative(DepositMeta m, CalDate on) {
  final p = BigInt.from(m.principalMinor);
  final bps = BigInt.from(m.rateBps);
  final d = _clamp(m, on);
  final pm = _monthsPerPeriod(m.compounding);
  if (pm == null) {
    final days = BigInt.from(d.daysSince(m.startOn));
    return (p * (_bpsYearDays + bps * days), _bpsYearDays);
  }
  // Whole periods done by d.
  var k = 0;
  while (depositAddMonths(m.startOn, (k + 1) * pm) <= d) {
    k++;
  }
  final broken = BigInt.from(d.daysSince(depositAddMonths(m.startOn, k * pm)));
  // One period's growth is 1 + rate / n, with n = 12 / pm periods a year;
  // in basis points that is (perBase + bps) / perBase.
  final perBase = BigInt.from(10000 * 12 ~/ pm);
  return (
    p * (perBase + bps).pow(k) * (_bpsYearDays + bps * broken),
    perBase.pow(k) * _bpsYearDays,
  );
}

/// Simple interest from the start to [on] for a periodic payout deposit,
/// rounded.
int _periodicInterest(DepositMeta m, CalDate on) {
  final days = _clamp(m, on).daysSince(m.startOn);
  return _roundHalfEven(
    BigInt.from(m.principalMinor) * BigInt.from(m.rateBps) * BigInt.from(days),
    _bpsYearDays,
  );
}

/// The deposit's value on [on]: principal plus interest earned and kept.
/// For a periodic payout deposit it stays the principal. Null when the
/// details cannot be valued (no principal).
int? depositValueMinor(DepositMeta m, CalDate on) {
  if (m.principalMinor <= 0) return null;
  if (m.payout == DepositPayout.periodic || m.rateBps <= 0) {
    return m.principalMinor;
  }
  final (n, d) = _cumulative(m, on);
  return _roundHalfEven(n, d);
}

/// What the bank pays back at maturity. For a periodic payout deposit that
/// is the principal (the interest was paid along the way).
int depositMaturityValueMinor(DepositMeta m) =>
    depositValueMinor(m, m.maturesOn) ?? m.principalMinor;

/// Interest earned over [from, to): kept in the deposit when cumulative,
/// paid out when periodic. Zero when [to] is not after [from].
int interestEarnedMinor(DepositMeta m, CalDate from, CalDate to) {
  if (to <= from || m.principalMinor <= 0 || m.rateBps <= 0) return 0;
  if (m.payout == DepositPayout.periodic) {
    return _periodicInterest(m, to) - _periodicInterest(m, from);
  }
  return depositValueMinor(m, to)! - depositValueMinor(m, from)!;
}

/// Interest earned in the Indian financial year that runs from 1 April
/// [fyStartYear] to 31 March the year after.
int indiaFyInterestMinor(DepositMeta m, int fyStartYear) => interestEarnedMinor(
  m,
  CalDate(fyStartYear, 4, 1),
  CalDate(fyStartYear + 1, 4, 1),
);

/// The year the Indian financial year holding [d] starts in.
int indiaFyStartYear(CalDate d) => d.month >= 4 ? d.year : d.year - 1;
