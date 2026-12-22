/// Retirement and small-savings balances: PPF, EPF, NPS, SSY, gratuity
/// (#547, #548). Pure.
///
/// These accounts have no market price. The user types the balance from
/// their latest statement and the date of it; PPF, EPF and Sukanya
/// Samriddhi are then grown at the rate the user entered (yearly
/// compounding, with the yearly contribution added on each anniversary of
/// the balance date). NPS and "other" keep the typed balance: there is no
/// free NAV feed here, so Pulse does not guess.
library;

import '../dates.dart';
import 'gratuity.dart' show gratuityValueMinor;
import 'holding_meta.dart';

/// Rates Pulse suggests when an account is added, with the date each was
/// published. SUGGESTIONS ONLY: rates change (PPF and Sukanya every
/// quarter, EPF every year), so the form shows them as editable values with
/// their date and the user must confirm or change them. Never value an
/// account from this table; the engine only uses the rate saved on the
/// account. Update the values and dates together when a new rate is
/// published.
const suggestedRetirementRates = <RetirementScheme, SuggestedRate>{
  // Small savings rates for Oct to Dec 2025, announced 30 Sep 2025.
  RetirementScheme.ppf: SuggestedRate(710, CalDate(2025, 9, 30)),
  RetirementScheme.ssy: SuggestedRate(820, CalDate(2025, 9, 30)),
  // EPF rate for FY 2024-25, recommended by the EPFO board 28 Feb 2025.
  RetirementScheme.epf: SuggestedRate(825, CalDate(2025, 2, 28)),
};

class SuggestedRate {
  const SuggestedRate(this.rateBps, this.publishedOn);
  final int rateBps;
  final CalDate publishedOn;
}

/// Schemes whose balance grows by a declared rate.
bool retirementGrows(RetirementScheme s) =>
    s == RetirementScheme.ppf ||
    s == RetirementScheme.epf ||
    s == RetirementScheme.ssy;

/// The account's value on [on] in its own currency. Gratuity is valued from
/// salary and years of service (#548); null when its inputs are missing.
int? retirementValueMinor(RetirementMeta m, CalDate on) {
  if (m.scheme == RetirementScheme.gratuity) return gratuityValueMinor(m, on);
  if (!retirementGrows(m.scheme)) return m.balanceMinor;
  return _grow(m, on);
}

/// An estimate of the balance on [to] (usually the maturity date), or null
/// when the scheme is not projected (NPS, other, gratuity).
int? projectRetirementMinor(RetirementMeta m, CalDate to) {
  if (!retirementGrows(m.scheme)) return null;
  return _grow(m, to);
}

/// [d] moved by [years], with 29 Feb landing on 28 Feb in other years.
CalDate _addYears(CalDate d, int years) {
  final y = d.year + years;
  final leap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;
  final day = d.month == 2 && d.day == 29 && !leap ? 28 : d.day;
  return CalDate(y, d.month, day);
}

/// Balance as of balanceOn, compounded once a year at the entered rate. The
/// contribution is added on each anniversary of balanceOn up to [on], but
/// not after the account's maturity (interest still accrues after it). For
/// a part year, simple interest on the last anniversary's balance is added,
/// so the value moves smoothly between statements.
int _grow(RetirementMeta m, CalDate on) {
  if (on <= m.balanceOn) return m.balanceMinor;
  final r = (m.rateBps ?? 0) / 10000;
  final contribution = m.yearlyContributionMinor ?? 0;
  final maturity = retirementMaturity(m);
  var value = m.balanceMinor.toDouble();
  var last = m.balanceOn;
  for (var k = 1; ; k++) {
    final next = _addYears(m.balanceOn, k);
    if (next > on) break;
    value *= 1 + r;
    if (maturity == null || next <= maturity) value += contribution;
    last = next;
  }
  final span = _addYears(last, 1).daysSince(last);
  value *= 1 + r * on.daysSince(last) / span;
  return value.round();
}

// ---- PPF ---------------------------------------------------------------------

/// Last day of the Indian financial year (1 Apr to 31 Mar) holding [d].
CalDate indiaFinancialYearEnd(CalDate d) =>
    CalDate(d.month >= 4 ? d.year + 1 : d.year, 3, 31);

/// PPF extension blocks chosen so far (each adds 5 years).
int ppfExtendedBlocks(RetirementMeta m) {
  final v = m.details['extendedBlocks'];
  final n = v is int ? v : (v is num ? v.round() : 0);
  return n < 0 ? 0 : n;
}

/// The first day a PPF account opened on [openedOn] can be closed: after 15
/// full financial years from the end of the year it was opened in, plus 5
/// years for each extension block. Opened 10 Jun 2020 (FY 2020-21, which
/// ends 31 Mar 2021) matures 1 Apr 2036.
CalDate ppfMaturity(CalDate openedOn, {int extendedBlocks = 0}) {
  final end = indiaFinancialYearEnd(openedOn);
  return CalDate(end.year + 15 + 5 * extendedBlocks, 4, 1);
}

/// When the account matures, extensions included, or null when unknown.
/// PPF: from the opened date when there is one, else the entered maturity,
/// plus 5 years per extension block. Sukanya Samriddhi: 21 years from
/// opening when no maturity was entered. Others: the entered maturity.
CalDate? retirementMaturity(RetirementMeta m) {
  switch (m.scheme) {
    case RetirementScheme.ppf:
      final blocks = ppfExtendedBlocks(m);
      if (m.openedOn != null) {
        return ppfMaturity(m.openedOn!, extendedBlocks: blocks);
      }
      final base = m.maturesOn;
      return base == null ? null : _addYears(base, 5 * blocks);
    case RetirementScheme.ssy:
      return m.maturesOn ??
          (m.openedOn == null ? null : _addYears(m.openedOn!, 21));
    default:
      return m.maturesOn;
  }
}

/// [m] with one more (or, with a negative [by], one fewer) PPF extension.
RetirementMeta withPpfExtension(RetirementMeta m, {int by = 1}) {
  final n = (ppfExtendedBlocks(m) + by).clamp(0, 20);
  final details = {...m.details}..remove('extendedBlocks');
  if (n > 0) details['extendedBlocks'] = n;
  return RetirementMeta(
    scheme: m.scheme,
    provider: m.provider,
    openedOn: m.openedOn,
    balanceMinor: m.balanceMinor,
    balanceOn: m.balanceOn,
    yearlyContributionMinor: m.yearlyContributionMinor,
    rateBps: m.rateBps,
    rateOn: m.rateOn,
    maturesOn: m.maturesOn,
    details: details,
  );
}

// ---- Nudge -------------------------------------------------------------------

/// True when the balance is more than 12 months old, so the account asks
/// for this year's statement. Statements come once a year, so this fires
/// at most once a year per account. Gratuity is worked out from salary and
/// has no statement, so it never asks.
bool needsBalanceUpdate(RetirementMeta m, CalDate today) {
  if (m.scheme == RetirementScheme.gratuity) return false;
  return today > _addYears(m.balanceOn, 1);
}
