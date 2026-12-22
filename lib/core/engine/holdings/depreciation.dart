/// Car and vehicle value over time (#544). Pure: no clock, no I/O.
///
/// Three models (see [DepreciationModel]):
///
/// * Declining balance: a fixed share of the value is lost each year,
///   `value = start × (1 − rate)^years`, with years counted as days / 365.25
///   so leap years do not jump.
/// * India IDV: the motor-insurance depreciation table used for the insured
///   declared value. By the car's age from purchase: up to 6 months 5%, over
///   6 months up to 1 year 15%, 1 to 2 years 20%, 2 to 3 years 30%, 3 to 4
///   years 40%, 4 to 5 years 50%. Past 5 years the table says "by agreement
///   with the insurer", so Pulse takes the 5-year value and keeps it falling
///   at the declining-balance rate in [VehicleMeta.yearlyRatePct].
/// * Manual: the value the user set ("Set today's value"), else the purchase
///   price.
///
/// "Set today's value" ([VehicleMeta.anchorValueMinor] on
/// [VehicleMeta.anchorOn]) restarts the curve: from that date on, the value
/// is the anchor times the same relative fall the model gives between the
/// anchor date and the date asked. Before the anchor date the original curve
/// from the purchase price still applies, so history does not move.
///
/// Guarantees: never negative; never above the purchase price before the
/// anchor; a date before the purchase (a purchase in the future) gives the
/// purchase price.
library;

import 'dart:math' as math;

import '../dates.dart';
import 'holding_meta.dart';

const _daysPerYear = 365.25;

/// The car's value on [on] in minor units of the holding's currency.
int? vehicleValueMinor(VehicleMeta m, CalDate on) {
  final price = math.max(0, m.purchasePriceMinor);
  if (on < m.purchasedOn) return price;
  final anchor = m.anchorValueMinor;
  final anchorOn = m.anchorOn;

  if (m.depreciation == DepreciationModel.manual) {
    if (anchor != null && (anchorOn == null || on >= anchorOn)) {
      return math.max(0, anchor);
    }
    return price;
  }

  if (anchor != null && anchorOn != null && on >= anchorOn) {
    final fa = vehicleFactor(m, anchorOn);
    if (fa <= 0) return 0;
    return _clamp(math.max(0, anchor) * vehicleFactor(m, on) / fa, null);
  }
  return _clamp(price * vehicleFactor(m, on), price);
}

int _clamp(double v, int? max) {
  if (!v.isFinite || v <= 0) return 0;
  final r = v.round();
  return max != null && r > max ? max : r;
}

/// The share of the purchase price left on [on] under [m]'s model, ignoring
/// any anchor: 1.0 on the purchase day for declining balance, 0.95 for the
/// India table. Always between 0 and 1.
double vehicleFactor(VehicleMeta m, CalDate on) {
  if (m.depreciation == DepreciationModel.manual) return 1.0;
  final p = m.purchasedOn;
  final keep = 1 - _rate(m);
  if (m.depreciation == DepreciationModel.decliningBalance) {
    return on <= p ? 1.0 : _pow(keep, _years(p, on));
  }
  if (on <= vehicleAddMonths(p, 6)) return 0.95;
  if (on <= vehicleAddMonths(p, 12)) return 0.85;
  if (on <= vehicleAddMonths(p, 24)) return 0.80;
  if (on <= vehicleAddMonths(p, 36)) return 0.70;
  if (on <= vehicleAddMonths(p, 48)) return 0.60;
  final five = vehicleAddMonths(p, 60);
  if (on <= five) return 0.50;
  return 0.50 * _pow(keep, _years(five, on));
}

/// Yearly rate as a fraction, kept between 0 and 1.
double _rate(VehicleMeta m) {
  final r = m.yearlyRatePct;
  if (!r.isFinite || r <= 0) return 0;
  return r >= 100 ? 1 : r / 100;
}

double _years(CalDate from, CalDate to) => to.daysSince(from) / _daysPerYear;

double _pow(double base, double exp) {
  if (base <= 0) return exp > 0 ? 0 : 1;
  return math.pow(base, exp).toDouble();
}

/// [d] moved by [months] calendar months, keeping the day where it can and
/// otherwise using the month's last day (29 Feb plus 12 months is 28 Feb).
CalDate vehicleAddMonths(CalDate d, int months) {
  final total = d.year * 12 + (d.month - 1) + months;
  final y = total ~/ 12, mo = total % 12 + 1;
  final last = DateTime.utc(y, mo + 1, 0).day;
  return CalDate(y, mo, d.day > last ? last : d.day);
}

/// One value a month from [from] for [years] years, both ends included, for
/// the small chart on the car's page.
List<(CalDate, int)> vehicleCurve(
  VehicleMeta m,
  CalDate from, {
  int years = 5,
}) => [
  for (var k = 0; k <= years * 12; k++)
    (
      vehicleAddMonths(from, k),
      vehicleValueMinor(m, vehicleAddMonths(from, k)) ?? 0,
    ),
];

/// The value [years] whole years after [from].
int vehicleValueIn(VehicleMeta m, CalDate from, int years) =>
    vehicleValueMinor(m, vehicleAddMonths(from, years * 12)) ?? 0;
