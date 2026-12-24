/// Bond coupons, accrued interest, value and yield (#546). Pure.
///
/// Covers corporate bonds and Indian NCDs, sukuk, government bonds and
/// gold-linked bonds (like India's sovereign gold bonds). Money is integer
/// minor units in the bond's own currency.
///
/// Conventions, all estimates the screens label as such:
/// * Coupon dates run backwards from maturity in steps of 12 / couponsPerYear
///   months. A day that does not exist in a month is clamped to the month's
///   last day, and a bond that matures on a month's last day pays on every
///   month's last day.
/// * Accrued interest uses a 30/360 day count. Markets differ (Indian bonds
///   use actual/actual, many sukuk 30/360), so it is an estimate.
/// * Prices per unit (purchase and market) are read as quoted prices, before
///   accrued interest, which is how bond prices are usually quoted.
library;

import 'dart:math' as math;

import '../dates.dart';
import 'holding_meta.dart';

/// Where a schedule starts when the bond has neither an issue nor a purchase
/// date and no `from` date is given (#609). A fixed date rather than a
/// number of years before maturity, so a bond maturing in 2110 still lists
/// every coupon from today on.
const _noStartFloor = CalDate(1970, 1, 1);

int _daysInMonth(int y, int m) => DateTime.utc(y, m + 1, 0).day;

bool _isMonthEnd(CalDate d) => d.day == _daysInMonth(d.year, d.month);

/// Months between coupons; 0 for a zero-coupon bond.
int _stepMonths(BondMeta m) {
  final f = m.couponsPerYear;
  if (f <= 0) return 0;
  return math.max(1, (12 / f).round());
}

/// The coupon date [k] periods before maturity (k = 0 is maturity itself).
/// Always computed from maturity, so a clamped day never drifts.
CalDate _periodsBack(BondMeta m, int k) {
  final mat = m.maturesOn;
  final total = mat.year * 12 + (mat.month - 1) - k * _stepMonths(m);
  final y = total ~/ 12, mo = total % 12 + 1;
  final last = _daysInMonth(y, mo);
  final day = _isMonthEnd(mat) ? last : math.min(mat.day, last);
  return CalDate(y, mo, day);
}

/// Where the schedule starts: the issue date, else the purchase date.
CalDate? _start(BondMeta m) => m.issuedOn ?? m.purchasedOn;

/// Days between two dates by 30/360 (the European 30E/360 rule: a 31st
/// counts as the 30th).
int days30360(CalDate a, CalDate b) {
  final d1 = math.min(a.day, 30), d2 = math.min(b.day, 30);
  return 360 * (b.year - a.year) + 30 * (b.month - a.month) + (d2 - d1);
}

/// Every coupon date after the start (issue date, else purchase date) up to
/// and including maturity, oldest first. Empty for a zero-coupon bond.
///
/// With [from], only the dates on or after it, generated forward from the
/// coupon period [from] falls in, so the work does not depend on how far
/// away maturity is (#609).
List<CalDate> couponDates(BondMeta m, {CalDate? from}) {
  if (_stepMonths(m) == 0) return const [];
  final start = _start(m);
  if (from != null) {
    if (from > m.maturesOn) return const [];
    // Periods back from maturity of the first coupon on or after [from].
    final (_, next) = _periodOf(m, from)!;
    var k = 0;
    while (_periodsBack(m, k) > next) {
      k++;
    }
    final out = <CalDate>[];
    for (; k >= 0; k--) {
      final d = _periodsBack(m, k);
      if (start != null && d <= start) continue;
      out.add(d);
    }
    return out;
  }
  final floor = start ?? _noStartFloor;
  final out = <CalDate>[];
  for (var k = 0; ; k++) {
    final d = _periodsBack(m, k);
    if (d <= floor) break;
    out.add(d);
  }
  return out.reversed.toList();
}

/// The regular coupon period that [on] falls in: (start, end) with
/// start < on <= end (the start may be before the issue date). Null for a
/// zero-coupon bond or once [on] is past maturity.
(CalDate, CalDate)? _periodOf(BondMeta m, CalDate on) {
  final step = _stepMonths(m);
  if (step == 0 || on > m.maturesOn) return null;
  // A guess of how many periods back, then walk to the exact one.
  final monthsLeft =
      (m.maturesOn.year - on.year) * 12 + (m.maturesOn.month - on.month);
  var k = math.max(0, monthsLeft ~/ step - 1);
  while (k > 0 && _periodsBack(m, k) < on) {
    k--;
  }
  while (_periodsBack(m, k + 1) >= on) {
    k++;
  }
  return (_periodsBack(m, k + 1), _periodsBack(m, k));
}

/// The share of a regular coupon earned from the start of the period [on]
/// falls in (or the issue date, when later) up to [on], by 30/360. Between
/// 0 and 1.
double _accruedShare(BondMeta m, CalDate on) {
  final issued = m.issuedOn;
  if (issued != null && on <= issued) return 0;
  final period = _periodOf(m, on);
  if (period == null) return 0;
  final (prev, next) = period;
  final whole = days30360(prev, next);
  if (whole <= 0) return 0;
  final from = issued != null && issued > prev ? issued : prev;
  return days30360(from, on).clamp(0, whole) / whole;
}

/// The share of a regular coupon paid on coupon date [date]: less than 1
/// only for a short first coupon after an issue date inside a period.
double _couponShare(BondMeta m, CalDate date) {
  final issued = m.issuedOn;
  if (issued == null) return 1;
  final period = _periodOf(m, date);
  if (period == null) return 0;
  final (from, to) = period;
  if (issued <= from) return 1;
  final whole = days30360(from, to);
  if (whole <= 0) return 1;
  return days30360(issued, to).clamp(0, whole) / whole;
}

/// The next coupon on or after [on] (a coupon paid today counts), or null
/// for a zero-coupon bond or after the last coupon.
CalDate? nextCoupon(BondMeta m, CalDate on) {
  for (final d in couponDates(m, from: on)) {
    if (d >= on) return d;
  }
  return null;
}

/// One regular coupon for all units held. 0 for a zero-coupon bond.
int couponAmountMinor(BondMeta m) => _couponExact(m).round();

double _couponExact(BondMeta m) {
  final f = m.couponsPerYear;
  if (f <= 0 || m.couponRateBps <= 0) return 0;
  return m.faceValueMinor * m.units * m.couponRateBps / 10000 / f;
}

/// The coupon paid on [date], one of [couponDates], for all units. A first
/// coupon after an issue date that falls inside a period is short and paid
/// pro rata (30/360); every other coupon is [couponAmountMinor].
int couponOnMinor(BondMeta m, CalDate date) =>
    (_couponExact(m) * _couponShare(m, date)).round();

/// Interest earned since the last coupon (or the issue date, for the first
/// one) up to [on], for all units: an estimate on a 30/360 day count. 0 for
/// a zero-coupon bond, before issue and after maturity.
int accruedInterestMinor(BondMeta m, CalDate on) =>
    (_couponExact(m) * _accruedShare(m, on)).round();

/// Coupons still to come after [on] up to maturity (interest only; the face
/// value paid back at maturity is not income). 0 for a zero-coupon bond.
int incomeToMaturityMinor(BondMeta m, CalDate on) {
  var sum = 0;
  for (final d in couponDates(m, from: on)) {
    if (d > on) sum += couponOnMinor(m, d);
  }
  return sum;
}

/// The yearly yield to maturity, in percent (9.03 for 9.03%), locked in by
/// the purchase price on the purchase date (or on [on] when there is none).
/// Coupons compound at the coupon frequency (yearly for a zero-coupon
/// bond), the usual bond-equivalent yield. Solved with Newton's method,
/// falling back to bisection. Null without a purchase price, at or after
/// maturity, or when it cannot be solved.
double? yieldToMaturity(BondMeta m, CalDate on) {
  final price = m.purchasePriceMinor;
  if (price == null || price <= 0 || m.faceValueMinor <= 0) return null;
  final settle = m.purchasedOn ?? on;
  if (settle >= m.maturesOn) return null;

  // Per unit: the price paid plus accrued interest, against the flows after.
  final face = m.faceValueMinor.toDouble();
  final f = m.couponsPerYear > 0 ? m.couponsPerYear : 1;
  final coupon = m.couponsPerYear > 0
      ? face * m.couponRateBps / 10000 / m.couponsPerYear
      : 0.0;
  // Bought on a coupon date, that coupon goes to the seller and the buyer
  // pays no accrued interest (the value of a holding on its coupon day
  // still counts the coupon due that day). Counting it made a bond bought
  // at par on a coupon date yield less than its coupon.
  final onCouponDay = _periodOf(m, settle)?.$2 == settle;
  final dirty = price + (onCouponDay ? 0 : coupon * _accruedShare(m, settle));
  final periodDays = 360 / f;
  final flows = <(double, double)>[]; // (periods from settlement, amount)
  if (coupon > 0) {
    for (final d in couponDates(m, from: settle)) {
      if (d <= settle) continue;
      flows.add((
        days30360(settle, d) / periodDays,
        coupon * _couponShare(m, d),
      ));
    }
  }
  flows.add((days30360(settle, m.maturesOn) / periodDays, face));

  double gap(double r) {
    var s = 0.0;
    for (final (t, a) in flows) {
      s += a / math.pow(1 + r, t);
    }
    return s - dirty;
  }

  double slope(double r) {
    var s = 0.0;
    for (final (t, a) in flows) {
      s -= t * a / math.pow(1 + r, t + 1);
    }
    return s;
  }

  // Per-period rate, kept inside sane bounds.
  const lo = -0.95, hi = 5.0;
  final tol = 1e-9 * dirty;
  double? solved;
  var r = (m.couponRateBps / 10000 / f).clamp(0.0001, 1.0).toDouble();
  for (var i = 0; i < 50; i++) {
    final y = gap(r);
    if (y.abs() < tol) {
      solved = r;
      break;
    }
    final d = slope(r);
    if (d == 0 || !d.isFinite) break;
    final next = r - y / d;
    if (!next.isFinite || next <= lo || next >= hi) break;
    r = next;
  }
  if (solved == null) {
    // Bisection: the gap falls as the rate rises.
    var a = lo, b = hi;
    final fa0 = gap(a), fb0 = gap(b);
    if (!fa0.isFinite || !fb0.isFinite || fa0.sign == fb0.sign) return null;
    var fa = fa0;
    for (var i = 0; i < 200 && solved == null; i++) {
      final mid = (a + b) / 2;
      final fm = gap(mid);
      if (fm.abs() < tol || (b - a) < 1e-13) {
        solved = mid;
      } else if (fm.sign == fa.sign) {
        a = mid;
        fa = fm;
      } else {
        b = mid;
      }
    }
    if (solved == null) return null;
  }
  return solved * f * 100;
}

/// The holding's value on [on] in its own currency: market price x units
/// when a market price is entered, else face value x units, plus accrued
/// interest. A zero-coupon bond with a purchase price and date and no
/// market price grows from the price paid to its face value at the yield
/// locked in. Gold-linked bonds are worth units x grams per unit x
/// [gold24PerGram] (the price of a gram of 24K gold in the bond's currency,
/// in major units) plus the accrued coupon on face value; without a gold
/// price they fall back to face value. 0 after maturity, because the bond
/// was paid back.
int? bondValueMinor(BondMeta m, CalDate on, {double? gold24PerGram}) {
  if (on > m.maturesOn) return 0;
  final accrued = accruedInterestMinor(m, on);
  final grams = m.gramsPerUnit;
  if (m.type == BondType.goldLinked &&
      grams != null &&
      grams > 0 &&
      gold24PerGram != null &&
      gold24PerGram > 0) {
    return (m.units * grams * gold24PerGram * 100).round() + accrued;
  }
  final market = m.marketPriceMinor;
  if (market != null && market > 0) {
    return (market * m.units).round() + accrued;
  }
  if (m.couponsPerYear <= 0) {
    final grown = _zeroCouponPrice(m, on);
    if (grown != null) return (grown * m.units).round();
  }
  return (m.faceValueMinor * m.units).round() + accrued;
}

/// A zero-coupon bond's price per unit on [on], grown from the price paid at
/// the yield it locked in. Null without a purchase price and date.
double? _zeroCouponPrice(BondMeta m, CalDate on) {
  final bought = m.purchasedOn;
  if (m.purchasePriceMinor == null || bought == null || on < bought) {
    return null;
  }
  final y = yieldToMaturity(m, on);
  if (y == null) return null;
  final years = days30360(on, m.maturesOn) / 360;
  return m.faceValueMinor / math.pow(1 + y / 100, years);
}
