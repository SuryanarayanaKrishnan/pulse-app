/// Links a receipt to an existing card charge. Pure Dart.
///
/// Rules: the charge is a debit not yet linked to a receipt; the card's last
/// four digits agree when both sides know them; the amount is the receipt
/// total (or total less a discount line) within a small tolerance, or a bit
/// above it for tip and VAT; the date is within [matchWindowDays]; and the
/// merchant looks alike. A receipt that fits two charges equally well is
/// ambiguous and is never auto-linked.
///
/// Cross-currency (#404): an app receipt in USD/EUR/GBP/SAR/… against the
/// AED charge the bank actually booked is matched on the amount *ratio*
/// against an approximate known rate band (see [approxAedPerUnit]), widened
/// for the bank's FX markup and the same tip/VAT allowance as same-currency.
/// Every other gate (merchant similarity, date window, last-4 agreement,
/// tie = ambiguous) applies unchanged, an unknown currency never matches
/// across currencies, and a receipt with no amount never matches across
/// currencies — there is no ratio to check. Matching only ever links to an
/// existing charge; it never creates a transaction.
library;

import '../fuzzy.dart';
import '../mail_detector.dart' show descriptorAliasesFor;
import '../split_settle.dart' show normaliseName;
import 'receipt_models.dart';

const matchWindowDays = 3;

/// A refund can take a week or more to reach the card after the shop's
/// email says it was issued (#511).
const refundMatchWindowDays = 10;

/// Charge amounts may exceed the receipt by up to this share (tip, VAT).
const tipVatAllowance = 0.15;

/// Rounding tolerance either way, in fils (AED 1).
const amountToleranceMinor = 100;

/// Approximate AED per one unit of a currency, with the fractional drift
/// the centre may be off by when the charge posts. Pegged Gulf currencies
/// (and USD, which the dirham is pegged to) barely move, so their bands
/// are tight; floating currencies get a wider drift so a rate that moved
/// since this table was written still matches — but never so wide that a
/// different purchase of a different size fits. These are matching bands,
/// not prices: nothing is ever converted for display or booked from them.
/// A currency absent here never matches across currencies.
const approxAedPerUnit = <String, ({double rate, double drift})>{
  'AED': (rate: 1, drift: 0),
  'USD': (rate: 3.6725, drift: 0.002),
  'SAR': (rate: 0.979, drift: 0.003),
  'QAR': (rate: 1.008, drift: 0.004),
  'BHD': (rate: 9.74, drift: 0.003),
  'OMR': (rate: 9.54, drift: 0.003),
  'KWD': (rate: 11.95, drift: 0.03),
  'EUR': (rate: 4.25, drift: 0.08),
  'GBP': (rate: 4.90, drift: 0.08),
  'CHF': (rate: 4.60, drift: 0.08),
  'DKK': (rate: 0.57, drift: 0.08),
  'SEK': (rate: 0.39, drift: 0.10),
  'NOK': (rate: 0.365, drift: 0.10),
  'PLN': (rate: 1.01, drift: 0.10),
  'CAD': (rate: 2.62, drift: 0.08),
  'AUD': (rate: 2.42, drift: 0.08),
  'NZD': (rate: 2.13, drift: 0.08),
  'SGD': (rate: 2.85, drift: 0.06),
  'HKD': (rate: 0.47, drift: 0.01),
  'CNY': (rate: 0.515, drift: 0.06),
  'INR': (rate: 0.0415, drift: 0.08),
  'PKR': (rate: 0.0131, drift: 0.12),
  'PHP': (rate: 0.0625, drift: 0.08),
  'BDT': (rate: 0.030, drift: 0.10),
  'LKR': (rate: 0.0122, drift: 0.10),
  'EGP': (rate: 0.077, drift: 0.15),
  'TRY': (rate: 0.086, drift: 0.15),
  'ZAR': (rate: 0.215, drift: 0.10),
};

/// Bank FX markup over spot a converted charge may carry before any tip.
const fxFeeAllowance = 0.035;

String _normCurrency(String c) {
  final u = c.trim().toUpperCase();
  return (u == 'DH' || u == 'DHS') ? 'AED' : u;
}

class Charge {
  const Charge({
    required this.id,
    required this.amountMinor,
    required this.postedAt,
    required this.merchant,
    this.cardLast4,
    this.currency = 'AED',
    this.linked = false,
    this.isDebit = true,
    this.fromReceipt = false,
  });
  final String id;
  final int amountMinor;
  final DateTime postedAt;
  final String merchant;
  final String? cardLast4;
  final String currency;

  /// Already carries a receipt.
  final bool linked;
  final bool isDebit;

  /// Booked from a shop's receipt alone: no card charge has been seen for it
  /// yet (sources are only `email_receipt`).
  final bool fromReceipt;
}

enum MatchKind { matched, ambiguous, none, alreadyLinked }

class MatchResult {
  const MatchResult(
    this.kind, {
    this.charge,
    this.score = 0,
    this.candidates = const [],
  });
  final MatchKind kind;
  final Charge? charge;
  final double score;
  final List<Charge> candidates;
}

const _aliases = {
  MerchantKind.noon: [
    'noon',
    'noon com',
    'noon food',
    'noon supermall',
    'noon minutes',
    'noon dubai',
  ],
  MerchantKind.talabat: [
    'talabat',
    'talabat mart',
    'talabat dubai',
    'talabat uae',
  ],
  MerchantKind.careem: [
    'careem',
    'careem food',
    'careem quik',
    'careem dubai',
    'careem now',
  ],
};

/// 0..100 for how much the bank's merchant text looks like the receipt's.
double merchantSimilarity(ParsedReceipt r, String chargeMerchant) {
  final c = normaliseName(chargeMerchant);
  if (c.isEmpty) return 0;
  var best = 0.0;
  final names = <String>[
    r.merchantName,
    ?r.venue,
    ..._aliases[r.kind] ?? const <String>[],
    // The bank's card text for the shop (#511): "CLAUDE.AI" is Anthropic.
    ...descriptorAliasesFor(r.merchantName),
  ];
  for (final n in names) {
    final nn = normaliseName(n);
    if (nn.isEmpty) continue;
    final base = tokenSetRatio(nn, c);
    // "NOON.COM DUBAI AE" holds the brand as a whole token.
    final contains = RegExp('(^| )${RegExp.escape(nn)}( |\$)').hasMatch(c)
        ? 100.0
        : 0.0;
    final v = base > contains ? base : contains;
    if (v > best) best = v;
  }
  return best;
}

double _amountScore(ParsedReceipt r, int charge) {
  var best = 0.0;
  for (final a in r.chargeCandidates) {
    final d = charge - a;
    if (d.abs() <= amountToleranceMinor || d.abs() <= a * 0.005) {
      best = best > 1 ? best : 1;
    } else if (d > 0 && d <= a * tipVatAllowance) {
      // More than the receipt: tip, VAT or a fee not on it.
      best = best > 0.6 ? best : 0.6;
    }
  }
  return best;
}

/// Amount score when receipt and charge are in different known currencies:
/// the charge must sit at the receipt total converted at the approximate
/// rate, allowing the band's drift, up to [fxFeeAllowance] of bank FX
/// markup, and on top of that the usual tip/VAT allowance. Below the band
/// (a cheaper different purchase, or a part-payment) and above it never
/// match. Closer to spot-plus-a-typical-markup scores higher, so between
/// two candidate charges the plausible conversion wins and only a genuine
/// tie is ambiguous.
double _fxAmountScore(ParsedReceipt r, Charge c) {
  final from = approxAedPerUnit[_normCurrency(r.currency)];
  final to = approxAedPerUnit[_normCurrency(c.currency)];
  if (from == null || to == null) return 0;
  // Drift of a ratio is roughly the sum of both sides' drifts.
  final drift = from.drift + to.drift;
  var best = 0.0;
  for (final a in r.chargeCandidates) {
    if (a <= 0) continue;
    final expected = a * from.rate / to.rate;
    if (expected <= 0) continue;
    final ratio = c.amountMinor / expected;
    // Small charges round (and may carry a minimum fee) in absolute fils,
    // but capped: on a tiny converted amount (INR 100 ≈ AED 4) a flat
    // AED 1 of slack would widen the band enough to fit a different
    // purchase half again as large.
    final rawSlack = amountToleranceMinor / expected;
    final slack = rawSlack > 0.04 ? 0.04 : rawSlack;
    final low = 1 - drift - 0.01 - slack;
    final feeCeil = 1 + drift + fxFeeAllowance + slack;
    final high = feeCeil * (1 + tipVatAllowance);
    double s;
    if (ratio < low || ratio > high) {
      s = 0;
    } else if (ratio <= feeCeil) {
      // Spot plus a typical ~1.5% markup is the most likely booking.
      final off = (ratio - 1.015).abs() / (drift + fxFeeAllowance + slack);
      s = 1 - (off > 1 ? 1 : off) * 0.25;
    } else {
      // Converted, marked up, and tipped: plausible, scores like a tip.
      final into = (ratio - feeCeil) / (high - feeCeil);
      s = 0.65 - into * 0.15;
    }
    if (s > best) best = s;
  }
  return best;
}

double _dayDistance(DateTime a, DateTime b) {
  final x = DateTime(a.year, a.month, a.day),
      y = DateTime(b.year, b.month, b.day);
  return x.difference(y).inDays.abs().toDouble();
}

/// Scores one charge; null when it cannot be the one.
double? scoreCharge(ParsedReceipt r, Charge c) {
  // A refund email (#511) belongs to the money coming back, a purchase to
  // the money going out.
  if (r.isRefund ? c.isDebit : !c.isDebit) return null;
  final sameCurrency = _normCurrency(c.currency) == _normCurrency(r.currency);
  final days = _dayDistance(r.when, c.postedAt);
  if (days > (r.isRefund ? refundMatchWindowDays : matchWindowDays)) {
    return null;
  }
  final sim = merchantSimilarity(r, c.merchant);
  if (sim < 60) return null;
  if (r.cardLast4 != null && c.cardLast4 != null && r.cardLast4 != c.cardLast4)
    return null;
  final cardBonus = (r.cardLast4 != null && c.cardLast4 == r.cardLast4)
      ? 0.15
      : 0.0;
  final dateScore = 1 - days * 0.15;
  if (r.hasAmount) {
    final a = sameCurrency
        ? _amountScore(r, c.amountMinor.abs())
        : _fxAmountScore(r, c);
    if (a == 0) return null;
    return a * 0.5 + dateScore * 0.2 + (sim / 100) * 0.15 + cardBonus + 0.0;
  }
  // No amount means no ratio to check, so currencies must agree exactly.
  if (!sameCurrency) return null;
  // No amount in the email (restaurant "order accepted"): time and merchant
  // only, and only within the same day.
  if (days > 1) return null;
  return dateScore * 0.4 + (sim / 100) * 0.3 + cardBonus;
}

/// Picks the charge for [r] among [charges]. Never links two receipts to one
/// charge: linked charges are skipped, and a tie is reported as ambiguous.
MatchResult matchReceipt(ParsedReceipt r, List<Charge> charges) {
  if (r.stage != ReceiptStage.confirmed && r.stage != ReceiptStage.accepted) {
    return const MatchResult(MatchKind.none);
  }
  final scored = <(Charge, double)>[];
  var linkedFit = false;
  for (final c in charges) {
    final s = scoreCharge(r, c);
    if (s == null) continue;
    if (c.linked) {
      linkedFit = true;
      continue;
    }
    scored.add((c, s));
  }
  if (scored.isEmpty) {
    return MatchResult(linkedFit ? MatchKind.alreadyLinked : MatchKind.none);
  }
  scored.sort((a, b) => b.$2.compareTo(a.$2));
  final top = scored.first;
  final minScore = r.hasAmount ? 0.6 : 0.55;
  if (top.$2 < minScore) return const MatchResult(MatchKind.none);
  final tied = scored.where((s) => top.$2 - s.$2 < 0.08).toList();
  if (tied.length > 1) {
    // Two charges of the same size on the same day: the user decides.
    return MatchResult(
      MatchKind.ambiguous,
      score: top.$2,
      candidates: [for (final t in tied) t.$1],
    );
  }
  return MatchResult(
    MatchKind.matched,
    charge: top.$1,
    score: top.$2,
    candidates: [top.$1],
  );
}

/// True when [c]'s amount is [r]'s total as the card would book it, without
/// any tip allowance: the same figure (within rounding) in the same
/// currency, or the converted figure with at most a bank's FX markup. Used
/// to spot a charge that may be this purchase under another name, whatever
/// the merchant text says.
bool amountFitsClosely(ParsedReceipt r, Charge c) {
  if (!r.hasAmount) return false;
  if (_normCurrency(c.currency) == _normCurrency(r.currency)) {
    for (final a in r.chargeCandidates) {
      final d = (c.amountMinor.abs() - a).abs();
      if (d <= amountToleranceMinor || d <= a * 0.005) return true;
    }
    return false;
  }
  return _fxAmountScore(r, c) >= 0.75;
}
