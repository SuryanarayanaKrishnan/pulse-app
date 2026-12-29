import 'package:intl/intl.dart';

import '../core/engine/rewards.dart' show wholeAed;
import '../core/source/payment_source.dart' show cardSourceName;
import 'models.dart';
import '../core/engine/card_choice.dart';
import '../core/utils/app_clock.dart';

/// Advertised reward rate (percent) for [category]. Nothing for a category
/// that is not a purchase (a transfer, savings, fees).
double rateFor(CreditCard c, SpendCategory category) =>
    isCardPurchase(category: category.id)
    ? c.categoryRates[category] ?? c.baseRate
    : 0;

/// The rate the next purchase actually earns: the base rate once the
/// category's monthly cap is used up.
double effectiveRate(CreditCard c, SpendCategory category) {
  final cap = c.caps[category];
  if (cap != null && cap.reached) return c.baseRate;
  return rateFor(c, category);
}

/// Reward (AED) for spending [amount] in [category], respecting the cap.
double rewardFor(CreditCard c, SpendCategory category, double amount) {
  final cap = c.caps[category];
  final full = amount * rateFor(c, category) / 100;
  if (cap == null) return full;
  if (cap.reached) return amount * c.baseRate / 100;
  if (full <= cap.remaining) return full;
  // Part at the category rate until the cap, the rest at the base rate.
  final cappedSpend = cap.remaining / (rateFor(c, category) / 100);
  return cap.remaining + (amount - cappedSpend) * c.baseRate / 100;
}

/// Cards ranked best-first for [category], cap-aware. A card that will not
/// reach its minimum spend this month earns nothing, so it goes last (#733).
List<CreditCard> rankCardsFor(List<CreditCard> cards, SpendCategory category) =>
    List.of(cards)..sort((a, b) {
      if (a.earnsNow != b.earnsNow) return a.earnsNow ? -1 : 1;
      return effectiveRate(b, category).compareTo(effectiveRate(a, category));
    });

/// "5%", "4.5%", "1.25%", "0.15%": as the bank states it, with no trailing
/// zeros (a stored 7.000001 reads "7%", not "7.0%").
String formatRate(double r) {
  var t = r.toStringAsFixed(2);
  if (t.contains('.')) t = t.replaceFirst(RegExp(r'\.?0+$'), '');
  return '$t%';
}

/// Pre-purchase advice: which card to use for [category].
class CardAdvice {
  const CardAdvice({
    required this.best,
    required this.rate,
    required this.reason,
    this.runnerUp,
    this.runnerUpRate,
    this.estimate,
  });
  final CreditCard best;
  final double rate;
  final String reason;
  final CreditCard? runnerUp;
  final double? runnerUpRate;

  /// Reward on the given amount, when one was given.
  final double? estimate;
}

CardAdvice? adviseCard(
  List<CreditCard> cards,
  SpendCategory category, {
  double? amount,
}) {
  if (cards.isEmpty || !isCardPurchase(category: category.id)) return null;
  final ranked = rankCardsFor(cards, category);
  final best = ranked.first;
  final rate = effectiveRate(best, category);
  final second = ranked.length > 1 ? ranked[1] : null;
  final cap = best.caps[category];
  final cappedOut = [
    for (final c in cards)
      if (c.caps[category]?.reached ?? false) c,
  ];
  String reason;
  if (!best.earnsNow) {
    reason =
        'Earns nothing this month until you spend '
        '${wholeAed((best.minSpendLeft * 100).round())} more on it';
  } else if (cappedOut.isNotEmpty && !cappedOut.contains(best)) {
    final c = cappedOut.first;
    reason =
        '${c.issuer} ${c.name} has used its ${category.label.toLowerCase()} cap this month';
  } else if (cap != null) {
    reason =
        'AED ${cap.remaining.toStringAsFixed(0)} of reward left before its monthly cap';
  } else {
    reason = 'No cap on ${category.label.toLowerCase()}';
  }
  return CardAdvice(
    best: best,
    rate: rate,
    reason: reason,
    runnerUp: second,
    runnerUpRate: second == null ? null : effectiveRate(second, category),
    estimate: amount == null ? null : rewardFor(best, category, amount),
  );
}

/// What a card tap earned, shown right after capture.
class RewardMoment {
  const RewardMoment({
    required this.merchant,
    required this.amount,
    required this.card,
    required this.category,
    required this.earned,
    required this.rate,
    this.cap,
    this.nudge,
  });
  final String merchant;
  final double amount;
  final CreditCard card;
  final SpendCategory category;
  final double earned;
  final double rate;

  /// The category cap after this purchase.
  final RewardCap? cap;

  /// "Use X for the next dining purchase (+3% vs +0.5%)", when another card
  /// would now earn more.
  final String? nudge;
}

/// Builds the moment for a purchase of [amount] in [category] on [card]
/// (with the card's caps *before* the purchase).
RewardMoment rewardMoment({
  required List<CreditCard> cards,
  required CreditCard card,
  required String merchant,
  required SpendCategory category,
  required double amount,
}) {
  final earned = rewardFor(card, category, amount);
  final capBefore = card.caps[category];
  final capAfter = capBefore?.add(earned);
  final after = capAfter == null
      ? card
      : card.copyWith(caps: {...card.caps, category: capAfter});
  final nextRate = effectiveRate(after, category);
  final others = [
    for (final c in cards)
      if (c.id != card.id) c,
  ];
  String? nudge;
  if (others.isNotEmpty &&
      isCardPurchase(category: category.id, merchant: merchant)) {
    final alt = rankCardsFor(others, category).first;
    final altRate = effectiveRate(alt, category);
    if (alt.earnsNow && altRate > nextRate) {
      final lead = (capAfter?.reached ?? false)
          ? 'Cap reached on this card. '
          : '';
      nudge =
          '${lead}Use ${alt.issuer} ${alt.name} for your next '
          '${category.label.toLowerCase()} purchase '
          '(+${formatRate(altRate)} vs +${formatRate(nextRate)})';
    }
  }
  return RewardMoment(
    merchant: merchant,
    amount: amount,
    card: card,
    category: category,
    earned: earned,
    rate: amount == 0 ? 0 : earned / amount * 100,
    cap: capAfter,
    nudge: nudge,
  );
}

/// Due-date view of a card.
class DueInfo {
  const DueInfo({
    required this.card,
    required this.daysLeft,
    required this.payBy,
    required this.minDue,
    required this.totalDue,
    required this.today,
  });
  final CreditCard card;
  final int daysLeft;
  final DateTime today;

  /// One banking day before the due date, so the payment lands in time.
  final DateTime payBy;
  final double minDue;
  final double totalDue;

  BillState get billState => card.billState;
  bool get billKnown => card.billKnown;

  /// A minimum of zero on a bill means no statement has said it yet, not
  /// that nothing is due: show it as unknown rather than "AED 0". With no
  /// bill in there is no minimum to know either.
  bool get minKnown => billKnown && (minDue > 0 || totalDue <= 0 || minCovered);
  bool get minCovered => card.minCovered;

  bool get urgent => daysLeft <= 5;
  bool get overdue => daysLeft < 0;

  String get nudge {
    if (billState == BillState.paid) return 'Paid up';
    if (!billKnown) {
      return 'Bill not in yet. Add the statement to see what to pay';
    }
    if (overdue) return 'Overdue. Pay at least the minimum today';
    if (daysLeft == 0)
      return 'Due today. Pay the full amount to avoid interest';
    final d = payBy.difference(today).inDays;
    if (d <= 0) return 'Pay today to land before the due date';
    return 'Pay in full within $d ${d == 1 ? 'day' : 'days'} to avoid interest';
  }
}

/// "Bill not in yet, due 5 Jan", or without the date when no due day is set.
/// The one wording for a bill no statement has named yet (#727).
String billNotInYet(CreditCard c) => c.hasDueDate
    ? 'Bill not in yet, due ${DateFormat('d MMM').format(c.dueDate)}'
    : 'Bill not in yet';

/// The card's name on a line that holds money back for it. With no bill in
/// yet the amount is spending so far, and the line says so.
String cardDueTitle(CreditCard c) => c.billKnown
    ? cardSourceName(c)
    : '${cardSourceName(c)}, spent so far (bill not in yet)';

/// What the sum of [CreditCard.totalDue] over [cards] is, said honestly:
/// bills, spending with no bill in yet, or both.
String cardDuesLabel(List<CreditCard> cards) {
  final counted = cards.where((c) => c.totalDue > 0);
  if (counted.every((c) => c.billKnown)) return 'Total due';
  return counted.any((c) => c.billKnown)
      ? 'Bills and spending so far'
      : 'Spent so far';
}

DateTime _today() {
  final n = AppClock.now();
  return DateTime(n.year, n.month, n.day);
}

DueInfo dueInfo(CreditCard c, {DateTime? today}) {
  // Whole days: a caller's clock time must not turn "tomorrow" into "today".
  final t = today == null
      ? _today()
      : DateTime(today.year, today.month, today.day);
  final due = DateTime(c.dueDate.year, c.dueDate.month, c.dueDate.day);
  return DueInfo(
    card: c,
    daysLeft: due.difference(t).inDays,
    payBy: due.subtract(const Duration(days: 1)),
    minDue: c.minDue,
    totalDue: c.totalDue,
    today: t,
  );
}
