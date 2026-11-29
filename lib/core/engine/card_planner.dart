/// Card churn planner: which welcome-bonus card to apply for next, in what
/// order, and when the bonus lands. Pure Dart, deterministic, no guesses.
///
/// Every figure comes from the catalog's own welcome offer (minimum spend,
/// window, value, fee, credit delay, deadline, hold rule) or from the user's
/// own data (salary, monthly spend, DBR). Whatever the catalog does not say
/// stays null and is reported in [ChurnOption.caveats]:
///
/// * a bonus date needs both the spend window and the bank's credit delay;
/// * an earliest safe cancel date exists ONLY when the offer carries a sourced
///   `cancel_rule` (`min_hold_days` + `source_url`). Nobody publishes this for
///   most cards, so the app says "not published" instead of inventing it;
/// * the DBR effect of a new card needs its limit, which is only known after
///   approval, so the plan reports the room left, not a made-up limit.
///
/// Planning rule: spend is the scarce thing. The next card is applied for
/// when the previous card's minimum spend is met, because the same monthly
/// spend cannot qualify two cards at once.
library;

import 'dates.dart';
import 'dbr.dart';
import 'next_best.dart' show LedgerSpend;
import 'welcome_offers.dart';

/// Why an offer was left out of the plan.
enum ChurnBlocker {
  /// The card's minimum salary is above the user's.
  salaryTooLow,

  /// Debt burden is already at or over the cap, so a new limit would not fit.
  dbrFull,

  /// The minimum spend cannot be met inside the offer window at the user's
  /// monthly spend.
  spendUnreachable,

  /// The apply-by date passes before the user's spend is free for this card.
  endsBeforeStart,
}

String blockerText(ChurnBlocker b) => switch (b) {
  ChurnBlocker.salaryTooLow => 'Your salary is below the card\'s minimum',
  ChurnBlocker.dbrFull => 'Your debt burden has no room for another limit',
  ChurnBlocker.spendUnreachable =>
    'Your usual spend would not reach the minimum in time',
  ChurnBlocker.endsBeforeStart =>
    'The offer ends before your spend is free for it',
};

/// When it is safe to close the card after the bonus.
class CancelAdvice {
  const CancelAdvice({this.earliest, required this.text, this.sourceUrl});

  /// Null unless the bank's own hold rule is on file.
  final DateTime? earliest;
  final String text;
  final String? sourceUrl;
  bool get sourced => earliest != null;
}

/// One thing the bank's own terms say about closing the card or keeping the
/// bonus, with the bank's wording and page.
class BankNote {
  const BankNote({
    required this.text,
    required this.quote,
    required this.sourceUrl,
  });
  final String text;
  final String quote;
  final String sourceUrl;
}

/// The offer's `cancel_notes`; an entry without a quote or an https source is
/// dropped, never shown.
List<BankNote> bankNotes(WelcomeOffer o) {
  final raw = o.card.perks['welcome_offer'];
  final list = raw is Map ? raw['cancel_notes'] : null;
  if (list is! List) return const [];
  final out = <BankNote>[];
  for (final n in list) {
    if (n is! Map) continue;
    final text = (n['text'] as String?)?.trim() ?? '';
    final quote = (n['quote'] as String?)?.trim() ?? '';
    final url = (n['source_url'] as String?) ?? '';
    if (text.isEmpty || quote.isEmpty || !url.startsWith('https://')) continue;
    out.add(BankNote(text: text, quote: quote, sourceUrl: url));
  }
  return out;
}

class ChurnOption {
  const ChurnOption({
    required this.offer,
    required this.applyOn,
    required this.spendTargetMinor,
    required this.daysToQualify,
    required this.spendDoneBy,
    required this.bonusLandsBy,
    required this.firstYearFeeMinor,
    required this.netValueAed,
    required this.cancel,
    this.notes = const [],
    required this.feeAnniversary,
    required this.caveats,
  });

  final WelcomeOffer offer;

  /// The day to apply (a plan step), or today for a stand-alone view.
  final DateTime applyOn;

  /// Null when the bank publishes no minimum spend.
  final int? spendTargetMinor;

  /// Days of the user's usual spend needed; null when no minimum is known.
  final int? daysToQualify;
  final DateTime? spendDoneBy;

  /// Latest day the bank says the bonus is credited: needs the window and the
  /// credit delay, both from the offer. Null when either is not published.
  final DateTime? bonusLandsBy;

  /// Annual fee (and joining fee) owed in year one.
  final int firstYearFeeMinor;

  /// Offer value less year-one fees; null without a catalog value.
  final double? netValueAed;
  final CancelAdvice cancel;

  /// What the bank's terms say about closing the card (sourced quotes).
  final List<BankNote> notes;

  /// When year two's fee falls due at the earliest (one year after issue);
  /// null when no fee follows.
  final DateTime? feeAnniversary;
  final List<String> caveats;
}

class SkippedOffer {
  const SkippedOffer(this.offer, this.blocker);
  final WelcomeOffer offer;
  final ChurnBlocker blocker;
}

class ChurnPlan {
  const ChurnPlan({
    required this.steps,
    required this.skipped,
    required this.monthlySpendMinor,
    required this.dbr,
    required this.totalNetValueAed,
  });

  /// In the order to apply.
  final List<ChurnOption> steps;
  final List<SkippedOffer> skipped;
  final int monthlySpendMinor;
  final DbrReport? dbr;
  final double totalNetValueAed;
  bool get isEmpty => steps.isEmpty;
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime _plus(DateTime d, int days) => DateTime(d.year, d.month, d.day + days);

/// "credited within 90 days" in the offer text, else null. Read from the
/// bank-sourced offer wording, never assumed.
int? creditDelayDays(String text) {
  final m = RegExp(
    r'credited[^.;]*?within\s+(\d{1,3})\s+days',
    caseSensitive: false,
  ).firstMatch(text);
  return m == null ? null : int.parse(m.group(1)!);
}

int _firstYearFee(WelcomeOffer o) {
  final perks = o.card.perks;
  final joining = (perks['joining_fee_minor'] as num?)?.toInt() ?? 0;
  final waiver = perks['fee_waiver'];
  final firstFree = waiver is Map && waiver['first_year_free'] == true;
  final annual = firstFree && !o.requiresFeePayment ? 0 : o.card.annualFeeMinor;
  return joining + annual;
}

CancelAdvice _cancelAdvice(WelcomeOffer o, DateTime? creditedBy) {
  final raw = o.card.perks['welcome_offer'];
  final rule = raw is Map ? raw['cancel_rule'] : null;
  if (rule is Map) {
    final days = (rule['min_hold_days'] as num?)?.toInt();
    final url = rule['source_url'] as String?;
    final text = rule['text'] as String?;
    if (days != null && url != null && url.isNotEmpty) {
      final from = creditedBy;
      return CancelAdvice(
        earliest: from == null ? null : _plus(from, days),
        text: from == null
            ? 'The bank asks you to keep the card $days days; the bonus date is not published.'
            : (text ?? 'The bank asks you to keep the card $days days.'),
        sourceUrl: url,
      );
    }
  }
  return const CancelAdvice(
    text:
        'The bank does not publish a minimum holding period. Ask before you '
        'cancel: a bonus can be taken back if the card is closed early.',
  );
}

/// Builds the plan.
///
/// [monthlySpendMinor] is the user's usual monthly card spend (fils).
/// [salaryMinor] and [dbr] are optional: without them the matching check is
/// skipped and noted, never assumed.
ChurnPlan planChurn({
  required List<WelcomeOffer> offers,
  required int monthlySpendMinor,
  required DateTime now,
  int? salaryMinor,
  DbrReport? dbr,
  int maxSteps = 3,
}) {
  final today = _day(now);
  final perDay = monthlySpendMinor > 0 ? monthlySpendMinor / 30 : 0.0;
  final skipped = <SkippedOffer>[];
  final candidates = <WelcomeOffer>[];
  final dbrFull = dbr?.headroomMinor != null && dbr!.headroomMinor! <= 0;

  for (final o in offers) {
    final minSalary = o.card.minSalaryMinor;
    if (salaryMinor != null &&
        salaryMinor > 0 &&
        minSalary != null &&
        minSalary > salaryMinor) {
      skipped.add(SkippedOffer(o, ChurnBlocker.salaryTooLow));
    } else if (dbrFull) {
      skipped.add(SkippedOffer(o, ChurnBlocker.dbrFull));
    } else {
      candidates.add(o);
    }
  }

  double net(WelcomeOffer o) =>
      o.valueAed == null ? -1e9 : o.valueAed! - _firstYearFee(o) / 100;
  candidates.sort((a, b) {
    final r = net(b).compareTo(net(a));
    return r != 0 ? r : a.card.id.compareTo(b.card.id);
  });

  final steps = <ChurnOption>[];
  var cursor = today;
  for (final o in candidates) {
    if (steps.length >= maxSteps) break;
    final target = o.minSpendMinor;
    int? days;
    if (target != null) {
      if (perDay <= 0) {
        skipped.add(SkippedOffer(o, ChurnBlocker.spendUnreachable));
        continue;
      }
      days = (target / perDay).ceil();
      final window = o.windowDays;
      if (window != null && days > window) {
        skipped.add(SkippedOffer(o, ChurnBlocker.spendUnreachable));
        continue;
      }
    }
    final until = o.validUntil == null ? null : _day(o.validUntil!);
    if (until != null && cursor.isAfter(until)) {
      skipped.add(SkippedOffer(o, ChurnBlocker.endsBeforeStart));
      continue;
    }
    final fee = _firstYearFee(o);
    final doneBy = days == null ? null : _plus(cursor, days);
    final delay = creditDelayDays(o.text);
    DateTime? lands;
    if (o.windowDays != null && delay != null) {
      lands = _plus(cursor, o.windowDays! + delay);
    }
    final caveats = <String>[
      if (target == null) 'The bank does not publish a minimum spend.',
      if (target != null && o.windowDays == null)
        'The spend window is not published.',
      if (delay == null)
        'The bank does not publish when the bonus is credited.',
      if (salaryMinor == null && o.card.minSalaryMinor != null)
        'Needs a salary of AED ${o.card.minSalaryMinor! ~/ 100}; add yours to check.',
      if (o.evidence != OfferEvidence.bank)
        'Not confirmed on a bank page: check the terms first.',
      if (o.stale) 'Last checked a while ago.',
    ];
    final waiver = o.card.perks['fee_waiver'];
    final nextFee = waiver is Map && waiver['first_year_free'] == true
        ? o.card.annualFeeMinor
        : 0;
    steps.add(
      ChurnOption(
        offer: o,
        applyOn: cursor,
        spendTargetMinor: target,
        daysToQualify: days,
        spendDoneBy: doneBy,
        bonusLandsBy: lands,
        firstYearFeeMinor: fee,
        netValueAed: o.valueAed == null ? null : o.valueAed! - fee / 100,
        cancel: _cancelAdvice(o, lands),
        notes: bankNotes(o),
        feeAnniversary: nextFee > 0
            ? DateTime(cursor.year + 1, cursor.month, cursor.day)
            : null,
        caveats: caveats,
      ),
    );
    // The next card can start once this card's spend is done.
    if (doneBy != null) cursor = doneBy;
  }

  return ChurnPlan(
    steps: steps,
    skipped: skipped,
    monthlySpendMinor: monthlySpendMinor,
    dbr: dbr,
    totalNetValueAed: steps.fold(0.0, (a, s) => a + (s.netValueAed ?? 0)),
  );
}

/// The user's usual monthly spend (fils): the median of up to the last
/// [maxMonths] full calendar months after the month of the first recorded
/// spend (that month is likely partial). Null with fewer than two full months:
/// the planner then asks for a figure instead of guessing one.
int? usualMonthlySpendMinor(
  List<LedgerSpend> history,
  CalDate today, {
  int maxMonths = 3,
}) {
  CalDate? first;
  for (final s in history) {
    if (s.amountMinor > 0 && (first == null || s.date < first)) first = s.date;
  }
  if (first == null) return null;
  final totals = <int>[];
  var y = today.year, m = today.month;
  for (var k = 0; k < maxMonths; k++) {
    m -= 1;
    if (m == 0) {
      m = 12;
      y -= 1;
    }
    // Skip the month of the first spend and anything before it.
    if (y < first.year || (y == first.year && m <= first.month)) break;
    var t = 0;
    for (final s in history) {
      if (s.amountMinor > 0 && s.date.year == y && s.date.month == m) {
        t += s.amountMinor;
      }
    }
    totals.add(t);
  }
  if (totals.length < 2) return null;
  totals.sort();
  final mid = totals.length ~/ 2;
  return totals.length.isOdd
      ? totals[mid]
      : ((totals[mid - 1] + totals[mid]) / 2).round();
}
