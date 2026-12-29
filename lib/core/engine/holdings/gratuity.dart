/// UAE private-sector end-of-service gratuity, estimated from the joining
/// date and the basic monthly salary (#548). Pure.
///
/// The rule, from Federal Decree-Law No. 33 of 2021 (the UAE labour law,
/// Article 51) as the UAE government portal states it:
/// https://beta.government.ae/information-and-services/jobs/end-of-service-benefits-for-employees-in-the-private-sector
/// and Dubai's portal, https://www.dubai.ae/living/jobs-employment/end-of-service-gratuity
/// (both checked Dec 2026)
///
/// * no gratuity before one year of continuous service;
/// * 21 days' basic wage for each of the first five years;
/// * 30 days' basic wage for each year after the fifth;
/// * the served fraction of a year counts pro rata (once the first year is
///   done);
/// * days of unpaid absence do not count as service;
/// * the total never exceeds two years' wage.
///
/// What the official page does not spell out, kept simple here and labelled
/// an estimate everywhere it shows:
/// * the daily wage is taken as basic monthly / 30 (the usual practice; the
///   page only says "days' salary" on the basic salary);
/// * the two-year cap is 24 x the basic monthly wage;
/// * a part year is the days served since the last work anniversary over the
///   length of that anniversary year (365 or 366), so the 3rd anniversary
///   is exactly 3 years;
/// * contract type, the reason for leaving, free-zone rules and deductions
///   the employer may make are not modelled.
///
/// An employer savings scheme (DIFC DEWS or a company scheme) replaces the
/// formula: the balance the user enters is the value.
library;

import '../dates.dart';
import 'holding_meta.dart';

/// Keys in [RetirementMeta.details] for a gratuity holding.
abstract final class GratuityKeys {
  static const joinedOn = 'joinedOn';
  static const basicMonthlyMinor = 'basicMonthlyMinor';
  static const schemeBalanceMinor = 'schemeBalanceMinor';
  static const unpaidLeaveDays = 'unpaidLeaveDays';
  static const employer = 'employer';
}

/// Days of basic wage for each of the first five years.
const gratuityDaysFirstFive = 21;

/// Days of basic wage for each year after the fifth.
const gratuityDaysAfterFive = 30;

/// The cap, in months of basic wage (two years).
const gratuityCapMonths = 24;

/// How an estimate was reached, for the one-line explanation.
class GratuityEstimate {
  const GratuityEstimate({
    required this.valueMinor,
    required this.years,
    required this.capped,
    required this.fromScheme,
  });

  final int valueMinor;

  /// Service counted, in years (with the part year as a fraction). Zero for
  /// a scheme balance.
  final double years;

  /// True when the two-year cap cut the formula's total.
  final bool capped;

  /// True when the value is the employer scheme's balance, not the formula.
  final bool fromScheme;

  /// Under one year of service: nothing is owed yet.
  bool get beforeFirstYear => !fromScheme && years < 1;
}

int? _int(Object? v) => v is int ? v : (v is num ? v.round() : null);

CalDate? _date(Object? v) {
  if (v is! String || v.isEmpty) return null;
  try {
    return CalDate.parse(v);
  } catch (_) {
    return null;
  }
}

CalDate _anniversary(CalDate joined, int years) {
  final y = joined.year + years;
  // 29 Feb joiners: the anniversary in a common year is 28 Feb.
  final leapDay = joined.month == 2 && joined.day == 29;
  final isLeap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;
  return CalDate(y, joined.month, leapDay && !isLeap ? 28 : joined.day);
}

/// Service in years from [joined] to [on], with the part year as a
/// fraction of that anniversary year. Zero when [on] is not after [joined].
double serviceYears(CalDate joined, CalDate on) {
  if (on <= joined) return 0;
  var whole = on.year - joined.year;
  if (_anniversary(joined, whole) > on) whole -= 1;
  final from = _anniversary(joined, whole);
  final to = _anniversary(joined, whole + 1);
  return whole + on.daysSince(from) / to.daysSince(from);
}

/// The formula on [basicMonthlyMinor] for [years] of service: the total in
/// minor units and whether the cap applied.
(int, bool) gratuityFormulaMinor(int basicMonthlyMinor, double years) {
  if (years < 1 || basicMonthlyMinor <= 0) return (0, false);
  final first = years < 5 ? years : 5.0;
  final later = years > 5 ? years - 5 : 0.0;
  final days = first * gratuityDaysFirstFive + later * gratuityDaysAfterFive;
  final raw = (basicMonthlyMinor * days / 30).round();
  final cap = basicMonthlyMinor * gratuityCapMonths;
  return raw > cap ? (cap, true) : (raw, false);
}

/// The estimate for [m] on [on], or null without a joining date and a basic
/// salary (and no scheme balance).
GratuityEstimate? gratuityEstimate(RetirementMeta m, CalDate on) {
  final d = m.details;
  final scheme = _int(d[GratuityKeys.schemeBalanceMinor]);
  if (scheme != null) {
    return GratuityEstimate(
      valueMinor: scheme < 0 ? 0 : scheme,
      years: 0,
      capped: false,
      fromScheme: true,
    );
  }
  final joined = _date(d[GratuityKeys.joinedOn]);
  final basic = _int(d[GratuityKeys.basicMonthlyMinor]);
  if (joined == null || basic == null || basic <= 0) return null;
  final unpaid = _int(d[GratuityKeys.unpaidLeaveDays]) ?? 0;
  final counted = on.addDays(-(unpaid < 0 ? 0 : unpaid));
  final years = serviceYears(joined, counted);
  final (value, capped) = gratuityFormulaMinor(basic, years);
  return GratuityEstimate(
    valueMinor: value,
    years: years,
    capped: capped,
    fromScheme: false,
  );
}

/// The gratuity's value on [on] in AED minor units: the scheme balance when
/// one is entered, else the labour-law estimate (0 before one year). Null
/// without the inputs. Called from `retirement.dart` for
/// [RetirementScheme.gratuity].
int? gratuityValueMinor(RetirementMeta m, CalDate on) =>
    gratuityEstimate(m, on)?.valueMinor;
