/// Monthly review: what the cards earned in a month and what a better card
/// choice would have added. Pure and deterministic; the data layer feeds it
/// the month's card payments in order.
///
/// Each payment is replayed in date order against fresh cycle state, so caps
/// bind the way they did at the time. Each card counts its own statement
/// cycle ([ReviewCard.from] to [ReviewCard.to]), because that is when its
/// caps reset and what the bank's figures cover. For every payment the
/// card used is compared with the best card the user owns on that day (the
/// same rule as the per-payment check in `card_value.dart`). A tie never
/// counts as a miss, and misses under [minMissedMinor] are ignored.
library;

import 'card_value.dart' show minMissedMinor;
import 'dates.dart';
import 'rewards.dart';

class ReviewCard {
  const ReviewCard({
    required this.id,
    required this.title,
    required this.spec,
    this.order = 0,
    this.unverified = false,
    this.from,
    this.to,
  });
  final String id, title;

  /// The reward cycle counted for this card (its statement cycle). Payments
  /// outside it are left out; null counts everything given.
  final CalDate? from, to;
  final CardSpec spec;
  final int order;

  /// Catalog terms not verified against the issuer.
  final bool unverified;
}

/// One card payment in the month.
class ReviewSpend {
  const ReviewSpend({
    required this.cardId,
    required this.date,
    required this.spend,
    this.merchant = '',
  });
  final String cardId;
  final CalDate date;
  final Spend spend;
  final String merchant;
}

class MissedSpend {
  const MissedSpend({
    this.cardId = '',
    required this.date,
    required this.merchant,
    required this.paidTitle,
    required this.bestTitle,
    required this.spendMinor,
    required this.missedMinor,
  });

  /// Held-card id the spend was paid on ('' in older fixtures).
  final String cardId;
  final CalDate date;
  final String merchant, paidTitle, bestTitle;
  final int spendMinor, missedMinor;
}

class CardEarned {
  const CardEarned(this.id, this.title, this.earnedMinor, this.spendMinor);
  final String id, title;
  final int earnedMinor, spendMinor;
}

class MonthReview {
  const MonthReview({
    this.cards = const [],
    this.earnedMinor = 0,
    this.missedMinor = 0,
    this.missed = const [],
    this.checked = 0,
    this.estimated = false,
    this.currency = 'AED',
  });
  static const empty = MonthReview();

  /// The billing currency of the cards reviewed: every figure is in it.
  final String currency;

  /// This review with its figures marked as [code].
  MonthReview inCurrency(String code) => MonthReview(
    cards: cards,
    earnedMinor: earnedMinor,
    missedMinor: missedMinor,
    missed: missed,
    checked: checked,
    estimated: estimated,
    currency: code,
  );

  /// Per card, most earned first.
  final List<CardEarned> cards;
  final int earnedMinor;

  /// Total left on the table by using a worse card, in fils.
  final int missedMinor;

  /// The biggest misses first (all of them; the screen shows a few).
  final List<MissedSpend> missed;

  /// Payments that were compared (needs two or more cards).
  final int checked;

  /// Some figure rests on unverified catalog terms.
  final bool estimated;

  bool get hasCards => cards.isNotEmpty;
}

MonthReview reviewMonth({
  required List<ReviewCard> cards,
  required List<ReviewSpend> spends,
}) {
  if (cards.isEmpty) return MonthReview.empty;
  final byId = {for (final c in cards) c.id: c};
  final state = {for (final c in cards) c.id: CycleResult()};
  final spentBy = {for (final c in cards) c.id: 0};
  final ordered = [...spends]..sort((a, b) => a.date.compareTo(b.date));
  final missed = <MissedSpend>[];
  var checked = 0, missedTotal = 0;
  var estimated = false;

  bool counts(ReviewSpend s) {
    final card = byId[s.cardId];
    if (card == null || s.spend.amountMinor <= 0) return false;
    final from = card.from, to = card.to;
    return (from == null || s.date >= from) && (to == null || s.date <= to);
  }

  // Each card's total for the cycle, known in hindsight: one that never
  // reached its minimum spend would not have earned either.
  final totals = {for (final c in cards) c.id: 0};
  for (final s in ordered.where(counts)) {
    totals[s.cardId] = totals[s.cardId]! + s.spend.amountMinor;
  }

  for (final s in ordered.where(counts)) {
    final card = byId[s.cardId]!;
    if (cards.length >= 2 && s.spend.isPurchase) {
      final ranked = rankCards(
        [
          for (final c in cards)
            RankableCard(
              id: c.id,
              title: c.title,
              spec: c.spec,
              state: state[c.id]!,
              createdOrder: c.order,
              projectedSpendMinor: totals[c.id],
            ),
        ],
        category: s.spend.category,
        merchantKey: s.spend.merchantKey,
        amountMinor: s.spend.amountMinor,
      );
      final paid = ranked.firstWhere((r) => r.card.id == s.cardId);
      final best = ranked.first;
      if (best.worthMinor > 0 || paid.quote.valueMinor > 0) {
        checked++;
        final miss = best.worthMinor - paid.quote.valueMinor;
        if (miss >= minMissedMinor) {
          missedTotal += miss;
          estimated =
              estimated || card.unverified || byId[best.card.id]!.unverified;
          missed.add(
            MissedSpend(
              cardId: s.cardId,
              date: s.date,
              merchant: s.merchant,
              paidTitle: card.title,
              bestTitle: best.card.title,
              spendMinor: s.spend.amountMinor,
              missedMinor: miss,
            ),
          );
        }
      }
    }
    final st = state[s.cardId]!;
    st.spendMinor += s.spend.amountMinor;
    st.earnedUnits += earn(card.spec, s.spend, st.usage).$1;
    spentBy[s.cardId] = spentBy[s.cardId]! + s.spend.amountMinor;
  }

  final per = [
    for (final c in cards)
      CardEarned(
        c.id,
        c.title,
        state[c.id]!.earnedValueMinor(c.spec),
        spentBy[c.id]!,
      ),
  ]..sort((a, b) => b.earnedMinor.compareTo(a.earnedMinor));
  missed.sort((a, b) => b.missedMinor.compareTo(a.missedMinor));
  return MonthReview(
    cards: per,
    earnedMinor: per.fold(0, (a, c) => a + c.earnedMinor),
    missedMinor: missedTotal,
    missed: missed,
    checked: checked,
    estimated: estimated || cards.any((c) => c.unverified),
  );
}
