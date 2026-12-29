/// Premium matching (#552): which ledger payments look like a policy's
/// premium. Pure logic, no storage. A match never adds money anywhere: the
/// payment stays the one row it already is, and linking only tags it.
library;

import 'dart:math' as math;

import '../../data/insurance_models.dart';
import 'dates.dart';

/// A payment out of the ledger, as the matcher sees it.
class LedgerDebit {
  const LedgerDebit({
    required this.id,
    required this.merchant,
    required this.date,
    required this.amountMinor,
    this.currency = 'AED',
    this.description,
    this.originalCurrency,
    this.originalMinor,
  });
  final String id;
  final String merchant;

  /// The raw text as captured (bank text line), when there is one.
  final String? description;
  final CalDate date;

  /// What the row says, in [currency], minor units.
  final int amountMinor;
  final String currency;

  /// The row's own record of what was charged in another currency (its fx
  /// tag), used before any converted rate.
  final String? originalCurrency;
  final int? originalMinor;
}

/// Days either side of a due date a premium payment may land.
const premiumWindowDays = 20;

/// Days after a due date before a missing premium earns a note.
const premiumGraceDays = 15;

/// How far a payment may be from the premium, as a fraction.
const premiumAmountTolerance = 0.05;

/// The lowest name likeness that can still be a match.
const premiumMinNameScore = 0.6;

/// At or above this, a policy the person already confirmed once links by
/// itself.
const premiumAutoLinkScore = 0.85;

/// Words that say nothing about which insurer it is.
const _noise = {
  'insurance',
  'insurances',
  'ins',
  'insur',
  'takaful',
  'general',
  'co',
  'company',
  'pjsc',
  'psc',
  'ltd',
  'limited',
  'llc',
  'plc',
  'pvt',
  'private',
  'the',
  'and',
  'of',
  'assurance',
  'gic',
  'dubai',
  'uae',
  'india',
  'payment',
  'premium',
  'policy',
  'renewal',
  'online',
  'pos',
  'purchase',
  'payu',
  'razorpay',
  'billdesk',
  'ccavenue',
  'paytm',
  'www',
  'com',
};

/// Names that mean the same insurer, first one the canonical. Kept to the
/// brands the vault hints know plus the big Indian insurers.
const _aliases = <List<String>>[
  ['daman', 'national health'],
  ['sukoon', 'oman'],
  ['gig', 'axa', 'gig gulf'],
  ['adnic', 'abu dhabi national'],
  ['orient'],
  ['lic', 'life corporation'],
  ['hdfc ergo', 'hdfcergo'],
  ['icici lombard', 'icicilombard'],
  ['star health', 'starhealth'],
  ['niva bupa', 'max bupa', 'nivabupa'],
  ['sbi life', 'sbilife'],
  ['sbi general'],
  ['tata aig', 'tataaig'],
  ['bajaj allianz', 'bajajallianz'],
  ['care health', 'religare'],
];

/// Lower case words without punctuation or the [_noise] words.
List<String> insurerTokens(String s) => [
  for (final w
      in s
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
          .trim()
          .split(' '))
    if (w.isNotEmpty && !_noise.contains(w) && !RegExp(r'^\d+$').hasMatch(w)) w,
];

/// The canonical alias for [s], or null when it names none of them.
String? _canonical(List<String> tokens) {
  final joined = ' ${tokens.join(' ')} ';
  final compact = tokens.join();
  for (final group in _aliases) {
    for (final a in group) {
      if (joined.contains(' $a ') ||
          (a.length >= 5 && compact.contains(a.replaceAll(' ', '')))) {
        return group.first;
      }
    }
  }
  return null;
}

/// How alike two insurer names are, 0 to 1. "Sukoon Insurance PJSC" and
/// "SUKOON INS DUBAI" score 1; "Daman" and "Orient" score 0.
double insurerSimilarity(String policyInsurer, String merchant) {
  final a = insurerTokens(policyInsurer), b = insurerTokens(merchant);
  if (a.isEmpty || b.isEmpty) return 0;
  final ca = _canonical(a), cb = _canonical(b);
  if (ca != null && cb != null) return ca == cb ? 1 : 0;
  final ja = a.join(), jb = b.join();
  if (ja == jb) return 1;
  // One name written inside the other ("HDFCERGO" in "PAYU HDFCERGO").
  if (ja.length >= 4 && jb.contains(ja)) return 0.95;
  if (jb.length >= 4 && ja.contains(jb)) return 0.9;
  final sa = a.toSet(), sb = b.toSet();
  final common = sa.intersection(sb).length;
  if (common == 0) return 0;
  // Every word of the policy's insurer is in the payment.
  if (common == sa.length) return 0.9;
  return common / math.max(sa.length, sb.length);
}

/// A premium due date: [anchor] stepped [k] times by [step] months.
CalDate _plusMonths(CalDate anchor, int months) {
  final idx = anchor.year * 12 + anchor.month - 1 + months;
  final y = idx ~/ 12, m = idx % 12 + 1;
  final dim = DateTime.utc(y, m + 1, 0).day;
  return CalDate(y, m, math.min(anchor.day, dim));
}

int? _stepMonths(PremiumFrequency f) => switch (f) {
  PremiumFrequency.monthly => 1,
  PremiumFrequency.quarterly => 3,
  PremiumFrequency.halfYearly => 6,
  PremiumFrequency.yearly => 12,
  PremiumFrequency.single || PremiumFrequency.none => null,
};

/// True when the policy has a premium the person pays.
/// An ended policy (#627) pays none any more.
bool paysPremium(InsurancePolicy p) =>
    !p.isEnded &&
    !p.employerProvided &&
    (p.premiumMinor ?? 0) > 0 &&
    p.premiumFrequency != PremiumFrequency.none;

/// The premium due date closest to [date]: stepped from the start date, or
/// from the renewal date when there is no start. Null when the policy has
/// neither or pays no premium.
CalDate? premiumDueNear(InsurancePolicy p, CalDate date) {
  if (!paysPremium(p)) return null;
  final anchor = p.startOn ?? p.renewsOn;
  if (anchor == null) return null;
  final step = _stepMonths(p.premiumFrequency);
  if (step == null) return anchor;
  final months =
      (date.year * 12 + date.month) - (anchor.year * 12 + anchor.month);
  final k = (months / step).floor();
  CalDate? best;
  for (var i = k - 1; i <= k + 1; i++) {
    final d = _plusMonths(anchor, i * step);
    // A plan pays nothing before it starts or after it matures.
    if (p.startOn != null && d < p.startOn!) continue;
    if (p.maturesOn != null && d > p.maturesOn!) continue;
    if (best == null || d.daysSince(date).abs() < best.daysSince(date).abs()) {
      best = d;
    }
  }
  return best;
}

/// The most recent premium due date on or before [today], or null.
CalDate? lastPremiumDue(InsurancePolicy p, CalDate today) {
  final near = premiumDueNear(p, today);
  if (near == null) return null;
  if (near <= today) return near;
  final step = _stepMonths(p.premiumFrequency);
  if (step == null) return null;
  final prev = _plusMonths(near, -step);
  if (p.startOn != null && prev < p.startOn!) return null;
  return prev;
}

/// One payment that may be this policy's premium.
class PremiumCandidate {
  const PremiumCandidate({
    required this.debit,
    required this.score,
    required this.nameScore,
    required this.amountInPolicyMinor,
    required this.dueOn,
    required this.reasons,
  });
  final LedgerDebit debit;

  /// 0 to 1; higher is surer.
  final double score;
  final double nameScore;

  /// The payment in the policy's currency.
  final int amountInPolicyMinor;
  final CalDate dueOn;

  /// Plain words on why it matched, for the card and tests.
  final List<String> reasons;
}

/// The payment's amount in [currency], minor units, or null when no rate is
/// known. The row's own fx tag comes first, then [fx] (AED per unit).
int? amountIn(
  LedgerDebit d,
  String currency,
  double? Function(String currency) fx,
) {
  final want = currency.toUpperCase();
  if (d.currency.toUpperCase() == want) return d.amountMinor;
  if (d.originalCurrency?.toUpperCase() == want && d.originalMinor != null) {
    return d.originalMinor;
  }
  final from = fx(d.currency), to = fx(want);
  if (from == null || to == null || to == 0) return null;
  return (d.amountMinor * from / to).round();
}

/// Scores one payment against the policy. Null when it is not a match: the
/// name is too far off, the amount is more than 5% away, it falls outside
/// 20 days of a due date, or no rate converts it.
PremiumCandidate? scorePremium(
  InsurancePolicy p,
  LedgerDebit d, {
  required double? Function(String currency) fx,
}) {
  if (!paysPremium(p)) return null;
  final premium = p.premiumMinor!;
  final name = math.max(
    insurerSimilarity(p.insurer, d.merchant),
    d.description == null ? 0.0 : insurerSimilarity(p.insurer, d.description!),
  );
  if (name < premiumMinNameScore) return null;
  final amount = amountIn(d, p.currency, fx);
  if (amount == null) return null;
  final off = (amount - premium).abs() / premium;
  if (off > premiumAmountTolerance) return null;
  final due = premiumDueNear(p, d.date);
  if (due == null) return null;
  final days = d.date.daysSince(due).abs();
  if (days > premiumWindowDays) return null;
  final amountScore = 1 - off / premiumAmountTolerance * 0.5;
  final dateScore = 1 - days / premiumWindowDays * 0.5;
  final score = name * 0.5 + amountScore * 0.3 + dateScore * 0.2;
  final converted = d.currency.toUpperCase() != p.currency.toUpperCase();
  return PremiumCandidate(
    debit: d,
    score: score,
    nameScore: name,
    amountInPolicyMinor: amount,
    dueOn: due,
    reasons: [
      name >= 0.99 ? 'Same insurer' : 'Insurer name looks the same',
      off == 0
          ? 'Same amount${converted ? ' after conversion' : ''}'
          : 'Amount within ${(off * 100).toStringAsFixed(1)}%'
                '${converted ? ' after conversion' : ''}',
      days == 0
          ? 'Paid on the due date'
          : '$days ${days == 1 ? 'day' : 'days'} from the due date',
    ],
  );
}

/// Every payment that may be the policy's premium, surest first.
/// [exclude] holds ids that must not be offered (already linked, or ignored).
List<PremiumCandidate> matchPremiums(
  InsurancePolicy p,
  Iterable<LedgerDebit> debits, {
  required double? Function(String currency) fx,
  Set<String> exclude = const {},
}) {
  final out = <PremiumCandidate>[
    for (final d in debits)
      if (!exclude.contains(d.id)) ?scorePremium(p, d, fx: fx),
  ];
  out.sort((a, b) {
    final s = b.score.compareTo(a.score);
    return s != 0 ? s : b.debit.date.compareTo(a.debit.date);
  });
  return out;
}

/// A gentle note that a premium has not shown up.
class PremiumNote {
  const PremiumNote({
    required this.policyId,
    required this.dueOn,
    required this.amountMinor,
    required this.currency,
    required this.text,
  });
  final String policyId;
  final CalDate dueOn;
  final int amountMinor;
  final String currency;
  final String text;
}

/// A note when the last premium due date is more than [premiumGraceDays]
/// behind [today] and no linked payment sits within the window of it. Only
/// for a policy whose payments are being tracked (at least one linked), so
/// a policy paid some other way is never nagged about. Null otherwise.
PremiumNote? missedPremiumNote(
  InsurancePolicy p, {
  required List<CalDate> linkedDates,
  required CalDate today,
  required String title,
  required String Function(String currency, int minor) money,
  required String Function(CalDate d) date,
}) {
  if (!paysPremium(p) || linkedDates.isEmpty) return null;
  final due = lastPremiumDue(p, today);
  if (due == null) return null;
  final late = today.daysSince(due);
  // Past the grace period, and not so old that it is stale news.
  if (late <= premiumGraceDays || late > 90) return null;
  final paid = linkedDates.any(
    (d) => d.daysSince(due).abs() <= premiumWindowDays,
  );
  if (paid) return null;
  return PremiumNote(
    policyId: p.id,
    dueOn: due,
    amountMinor: p.premiumMinor!,
    currency: p.currency,
    text:
        'Your $title premium of ${money(p.currency, p.premiumMinor!)} was due on ${date(due)}. '
        'We have not seen the payment yet. If you paid it another way, you can link it here.',
  );
}
