import '../core/engine/cap_tracker.dart';
import 'card_util.dart';
import 'models.dart';

/// One card's month in a single line: when it is due, what it has paid back
/// this cycle, how much cashback room is left before its cap, and what it is
/// the best card for. Built for the Wallet's "Card by card" list so the three
/// questions people open Cards for (what do I owe, what did I earn, which card
/// now) are answered without opening a single card.
class CardGlance {
  const CardGlance({
    required this.card,
    required this.earnedAed,
    this.due,
    this.capAed,
    this.capLeftAed,
    this.capLabel,
    this.exhausted = false,
    this.bestFor = const [],
    this.currency = 'AED',
  });

  final CreditCard card;

  /// The card's billing currency: [earnedAed], [capAed] and [capLeftAed] are
  /// in it (rupees for an Indian card), never in the home currency.
  final String currency;

  /// Null when the card has no due day set.
  final DueInfo? due;

  /// Cashback or reward value earned in the current cycle (AED).
  final double earnedAed;

  /// The cap closest to running out, when the card has one.
  final double? capAed;
  final double? capLeftAed;

  /// Which cap that is ("Groceries", or null for the card-wide cap).
  final String? capLabel;

  /// The card cannot earn more this cycle.
  final bool exhausted;

  /// Everyday categories where this is the best card you hold.
  final List<String> bestFor;

  bool get hasCap => capAed != null && capAed! > 0;

  /// 0..1 of the tightest cap used.
  double get capUsed => !hasCap
      ? 0
      : ((capAed! - (capLeftAed ?? 0)) / capAed!).clamp(0.0, 1.0).toDouble();

  /// Under a fifth of the cap left: worth a nudge.
  bool get nearCap => hasCap && !exhausted && capUsed >= 0.8;
}

/// Joins cards, their cap status and the best-card picks into one row each.
///
/// Order: cards with a due date first, soonest (and overdue) at the top, so
/// the list doubles as the payment schedule; then cards with no due day, the
/// ones that earned most first.
List<CardGlance> cardGlances({
  required List<CreditCard> cards,
  List<CardCapStatus> caps = const [],
  List<(SpendCategory, String, BestCardPick?)> best = const [],
  DateTime? today,
}) {
  final capById = {for (final s in caps) s.cardId: s};
  final out = <CardGlance>[];
  for (final k in cards) {
    final s = capById[k.id];
    final worst = s?.worst;
    out.add(
      CardGlance(
        card: k,
        due: k.hasDueDate ? dueInfo(k, today: today) : null,
        earnedAed: s?.earnedAed ?? k.rewardValueAed,
        capAed: worst?.capAed,
        capLeftAed: worst?.remainingAed,
        capLabel: worst == null || worst.isTotal ? null : worst.label,
        exhausted: s?.isExhausted ?? false,
        currency: s?.currency ?? 'AED',
        bestFor: [
          for (final (_, label, pick) in best)
            if (pick?.cardId == k.id && pick!.earnsNow) label,
        ],
      ),
    );
  }
  out.sort((a, b) {
    final ad = a.due, bd = b.due;
    if (ad != null && bd != null) {
      final byDay = ad.daysLeft.compareTo(bd.daysLeft);
      if (byDay != 0) return byDay;
      // Same day: the bigger bill first, so the one that matters leads.
      final byAmount = bd.totalDue.compareTo(ad.totalDue);
      if (byAmount != 0) return byAmount;
    } else if (ad != null) {
      return -1;
    } else if (bd != null) {
      return 1;
    }
    final byEarned = b.earnedAed.compareTo(a.earnedAed);
    return byEarned != 0 ? byEarned : a.card.id.compareTo(b.card.id);
  });
  return out;
}

/// Totals for the list header: earned across cards and cashback room left.
/// Cards billed in different currencies cannot be added up, so the figures
/// cover the cards in the [currency] most of them bill in (AED on a tie);
/// [nearCap] counts every card.
({double earned, double capLeft, int nearCap, String currency}) glanceTotals(
  List<CardGlance> list,
) {
  final n = <String, int>{};
  for (final g in list) {
    n[g.currency] = (n[g.currency] ?? 0) + 1;
  }
  var currency = 'AED';
  var most = n['AED'] ?? 0;
  for (final e in n.entries) {
    if (e.value > most) (currency, most) = (e.key, e.value);
  }
  final same = list.where((g) => g.currency == currency);
  return (
    earned: same.fold(0, (a, g) => a + g.earnedAed),
    capLeft: same.fold(0, (a, g) => a + (g.hasCap ? g.capLeftAed ?? 0 : 0)),
    nearCap: list.where((g) => g.nearCap || g.exhausted).length,
    currency: currency,
  );
}
