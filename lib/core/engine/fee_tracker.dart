import '../utils/money.dart';
import 'dates.dart';

/// Annual-fee tracking per card: the fee, the waiver rule from the catalog,
/// how far the user is toward it in the current fee year, when the fee posts,
/// and the nudge to send before it does.
///
/// Pure functions only. The waiver rule is whatever the catalog states
/// (`perks.fee_waiver`); it is [FeeRule.confirmed] only when the card's
/// catalog entry was verified against an issuer page. The fee date is told by
/// the user (it is on the statement), because the bank's anniversary is not
/// something we can read from capture.

/// The catalog's fee and waiver terms for one card.
class FeeRule {
  const FeeRule({
    required this.feeMinor,
    this.spendMinor,
    this.firstYearFree = false,
    this.text,
    this.confirmed = false,
    this.sourceUrl,
    this.verifiedOn,
    this.quote,
    this.currency = 'AED',
  });

  /// The card's billing currency: the fee, the waiver threshold and the spend
  /// toward it are all in it (an Indian card's fee is in rupees).
  final String currency;

  final int feeMinor;

  /// Spend in a fee year that waives the fee; null when the card has no spend
  /// waiver we know of.
  final int? spendMinor;
  final bool firstYearFree;

  /// The rule as the catalog words it, shown verbatim.
  final String? text;

  /// True when the waiver itself carries an official source and the day it
  /// was read there. A card-level check does not count: the page it was
  /// verified against may say nothing about the waiver.
  final bool confirmed;
  final String? sourceUrl;
  final String? verifiedOn;

  /// The bank's own words for the rule, when sourced.
  final String? quote;

  bool get hasSpendWaiver => spendMinor != null && spendMinor! > 0;
}

/// Reads the fee rule from a catalog card; null when the card has no fee.
FeeRule? parseFeeRule({
  required int annualFeeMinor,
  required Map<String, Object?> perks,
  int? specWaiverSpendMinor,
  String currency = 'AED',
}) {
  if (annualFeeMinor <= 0) return null;
  final raw = perks['fee_waiver'];
  final w = raw is Map ? Map<String, Object?>.from(raw) : <String, Object?>{};
  final spend = (w['spend_minor'] as num?)?.toInt() ?? specWaiverSpendMinor;
  final text = w['text'];
  final url = w['source_url'], on = w['verified_on'], quote = w['quote'];
  final sourced =
      url is String &&
      url.startsWith('https://') &&
      on is String &&
      quote is String &&
      quote.trim().isNotEmpty;
  return FeeRule(
    feeMinor: annualFeeMinor,
    spendMinor: (spend != null && spend > 0) ? spend : null,
    firstYearFree: w['first_year_free'] == true,
    text: text is String && text.trim().isNotEmpty ? text.trim() : null,
    confirmed: sourced,
    sourceUrl: sourced ? url : null,
    verifiedOn: sourced ? on : null,
    quote: sourced ? quote.trim() : null,
    currency: currency.toUpperCase(),
  );
}

bool _isLeap(int y) => (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;

CalDate _inYear(CalDate d, int year) => CalDate(
  year,
  d.month,
  d.month == 2 && d.day == 29 && !_isLeap(year) ? 28 : d.day,
);

/// The next time the fee posts: [anchor] itself while it is still ahead,
/// otherwise its next anniversary on or after [today].
CalDate nextFeeDate(CalDate anchor, CalDate today) {
  if (anchor >= today) return anchor;
  final thisYear = _inYear(anchor, today.year);
  return thisYear >= today ? thisYear : _inYear(anchor, today.year + 1);
}

enum FeeState {
  /// Spend already reaches the waiver threshold.
  waived,

  /// There is a spend waiver and the user has not reached it yet.
  needsSpend,

  /// No spend waiver on file: the user must ask the bank or close the card.
  noSpendWaiver,
}

class FeeOutlook {
  const FeeOutlook({
    required this.rule,
    required this.state,
    required this.spentMinor,
    required this.remainingMinor,
    this.feeDate,
    this.daysToFee,
    this.periodStart,
    this.perDayMinor,
    this.onPace = false,
  });

  final FeeRule rule;
  final FeeState state;

  /// Spend counted toward the waiver in the current fee year.
  final int spentMinor;
  final int remainingMinor;

  /// Null until the user tells us when the fee posts.
  final CalDate? feeDate;
  final int? daysToFee;
  final CalDate? periodStart;

  /// Spend a day that still reaches the threshold in time (rounded up).
  final int? perDayMinor;

  /// True when the pace so far would reach the threshold by the fee date.
  final bool onPace;

  double get fraction {
    final t = rule.spendMinor;
    if (t == null || t <= 0) return 0;
    return (spentMinor / t).clamp(0, 1).toDouble();
  }
}

/// One spend in the card's billing currency, with its date (Dubai).
class FeeSpendItem {
  const FeeSpendItem(this.date, this.amountMinor);
  final CalDate date;
  final int amountMinor;
}

/// Where the card stands on its annual fee as of [today].
///
/// With a [feeDate] the spend counts from a year before the next fee date;
/// without one it falls back to the trailing 12 months and has no countdown.
FeeOutlook feeOutlook({
  required FeeRule rule,
  required CalDate today,
  required List<FeeSpendItem> spends,
  CalDate? feeDate,
}) {
  final next = feeDate == null ? null : nextFeeDate(feeDate, today);
  final start = next == null
      ? today.addDays(-364)
      : _inYear(next, next.year - 1);
  var spent = 0;
  for (final s in spends) {
    if (s.date >= start && s.date <= today) spent += s.amountMinor;
  }
  final target = rule.spendMinor;
  final days = next?.daysSince(today);
  FeeOutlook make(
    FeeState state,
    int remaining, {
    int? perDay,
    bool onPace = false,
  }) => FeeOutlook(
    rule: rule,
    state: state,
    spentMinor: spent,
    remainingMinor: remaining,
    feeDate: next,
    daysToFee: days,
    periodStart: start,
    perDayMinor: perDay,
    onPace: onPace,
  );
  if (target == null) return make(FeeState.noSpendWaiver, 0);
  final remaining = target > spent ? target - spent : 0;
  if (remaining == 0) return make(FeeState.waived, 0);
  int? perDay;
  var onPace = false;
  if (days != null) {
    perDay = days > 0 ? (remaining + days - 1) ~/ days : remaining;
    final elapsed = today.daysSince(start).clamp(1, 366);
    onPace = spent * days ~/ elapsed >= remaining;
  }
  return make(FeeState.needsSpend, remaining, perDay: perDay, onPace: onPace);
}

/// Days before the fee at which the user is nudged, earliest first.
const feeNudgeStages = [60, 30, 14, 7, 2];

class FeeNudge {
  const FeeNudge({
    required this.key,
    required this.stage,
    required this.title,
    required this.body,
  });

  /// One per card, fee date and stage, so each is sent once.
  final String key;
  final int stage;
  final String title, body;
}

const _monthNames = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String feeDateLabel(CalDate d) => '${d.day} ${_monthNames[d.month - 1]}';

/// "AED 1,234" from fils, rounded to whole dirhams.
String feeAed(int minor) {
  final s = ((minor + 50) ~/ 100).toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return 'AED $b';
}

/// [minor] in [currency], rounded to whole units: exactly [feeAed] for AED,
/// "₹2,500" (Indian grouping) for INR.
String feeMoney(int minor, String currency) => currency.toUpperCase() == 'AED'
    ? feeAed(minor)
    : Money.fmt((minor + 50) ~/ 100, currency, decimals: false);

/// The nudge due today for [o], or null when there is none (fee waived, no
/// fee date, or the fee is more than 60 days away).
FeeNudge? feeNudge({
  required String cardKey,
  required String cardTitle,
  required FeeOutlook o,
}) {
  final days = o.daysToFee;
  final date = o.feeDate;
  if (days == null || date == null || days < 0) return null;
  if (o.state == FeeState.waived) return null;
  int? stage;
  // The tightest stage the fee date has reached.
  for (final s in feeNudgeStages.reversed) {
    if (days <= s) {
      stage = s;
      break;
    }
  }
  if (stage == null) return null;
  String money(int minor) => feeMoney(minor, o.rule.currency);
  final fee = money(o.rule.feeMinor);
  final when = feeDateLabel(date);
  final check = o.rule.confirmed
      ? ''
      : ' We could not confirm this rule with the bank, so check it.';
  final String body;
  if (o.state == FeeState.needsSpend) {
    final more = money(o.remainingMinor);
    final pace = o.onPace
        ? ' You are on pace.'
        : (days > 0 && o.perDayMinor != null
              ? ' That is about ${money(o.perDayMinor!)} a day.'
              : '');
    final fallback = days <= 14
        ? ' If that is not realistic, ask the bank to waive it or close the card before $when.'
        : '';
    body = '$more more spend by $when waives the $fee fee.$pace$fallback$check';
  } else {
    body =
        'The $fee fee posts on $when and we know of no spend waiver. '
        'Ask the bank to waive it, or close the card before then.$check';
  }
  return FeeNudge(
    key: 'fee.$cardKey.${date.toIso()}.$stage',
    stage: stage,
    title: days == 0
        ? '$cardTitle fee posts today'
        : '$cardTitle fee in $days ${days == 1 ? 'day' : 'days'}',
    body: body,
  );
}

// ---------------------------------------------------------------------------
// Guessing the fee date
// ---------------------------------------------------------------------------

/// A debit on the card that might be the annual fee.
class FeeEvidence {
  const FeeEvidence(this.date, this.amountMinor, this.text);
  final CalDate date;
  final int amountMinor;
  final String text;
}

enum FeeGuessKind {
  /// A past annual-fee charge on this card was found.
  charge,

  /// Only the first transaction we saw on the card: a rough guess.
  firstSeen,
}

class FeeDateGuess {
  const FeeDateGuess(this.date, this.kind, {this.amountMinor});

  /// The date the fee last posted (charge) or the card's first transaction.
  final CalDate date;
  final FeeGuessKind kind;
  final int? amountMinor;
}

final _feeText = RegExp(
  r'(annual|yearly|renewal)\s+(card\s+)?(membership\s+)?(fee|charge)|'
  r'card\s+(annual\s+)?fee|membership\s+fee',
  caseSensitive: false,
);
final _notAnnual = RegExp(
  r'late|over.?limit|cash\s*advance|interest|finance|sms|statement|joining|'
  r'replacement|issuance|supplementary|add.?on',
  caseSensitive: false,
);

/// Whether [e] reads like the card's annual fee: the wording says so and the
/// amount is within a fifth of the catalog fee (VAT and rounding differ by
/// bank). The wording alone is not enough; many fees share it.
bool looksLikeAnnualFee(FeeEvidence e, FeeRule rule) {
  if (!_feeText.hasMatch(e.text) || _notAnnual.hasMatch(e.text)) return false;
  final lo = rule.feeMinor * 0.8, hi = rule.feeMinor * 1.2;
  return e.amountMinor >= lo && e.amountMinor <= hi;
}

/// Days of history the first transaction must have before it is offered as a
/// guess; a newer first transaction mostly means the app was installed then.
const minFirstSeenDays = 60;

/// Best guess at when the fee posts, for the user to confirm. A past fee
/// charge wins; otherwise the card's first transaction when it is old enough
/// to be more than the install date. Null when there is nothing to go on.
FeeDateGuess? inferFeeDate({
  required FeeRule rule,
  required CalDate today,
  required List<FeeEvidence> charges,
  CalDate? firstSeen,
}) {
  FeeEvidence? best;
  for (final c in charges) {
    if (c.date > today || !looksLikeAnnualFee(c, rule)) continue;
    if (best == null || c.date > best.date) best = c;
  }
  if (best != null) {
    return FeeDateGuess(
      best.date,
      FeeGuessKind.charge,
      amountMinor: best.amountMinor,
    );
  }
  if (firstSeen != null && today.daysSince(firstSeen) >= minFirstSeenDays) {
    return FeeDateGuess(firstSeen, FeeGuessKind.firstSeen);
  }
  return null;
}
