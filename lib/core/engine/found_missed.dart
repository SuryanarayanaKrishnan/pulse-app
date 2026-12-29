/// "Left on the table" for the first look at found history (#337).
///
/// Pure Dart, no Flutter imports. For each card payment found in the
/// window, the cashback the best card the person holds would have earned
/// for it minus what the card used earned, summed. Built on the rewards
/// engine with the same rule as the monthly review (`month_review.dart`):
/// payments are replayed in date order against each card's own reward
/// cycle, so caps bind the way they did at the time; a tie never counts as
/// a miss, and misses under [minMissedMinor] are ignored. Nothing is shown
/// unless at least two of the person's cards earn something, so the figure
/// is never a guess made from one card.
library;

import 'card_value.dart' show minMissedMinor;
import 'dates.dart';
import 'rewards.dart';

/// One card the person holds, with the reward rules its catalog entry
/// gives.
class FoundCard {
  const FoundCard({
    required this.id,
    required this.title,
    required this.spec,
    this.order = 0,
    this.statementDay,
    this.unverified = false,
  });
  final String id, title;
  final CardSpec spec;
  final int order;

  /// The day its statement is cut; caps reset after it. Null: calendar
  /// month.
  final int? statementDay;

  /// The catalog terms were not checked against the issuer.
  final bool unverified;
}

/// One card payment Pulse found.
class FoundCardSpend {
  const FoundCardSpend({
    required this.cardId,
    required this.date,
    required this.spend,
    required this.categoryId,
    required this.categoryLabel,
  });
  final String cardId;
  final CalDate date;

  /// Amount (fils), reward category slug and merchant key, as the rewards
  /// engine reads them.
  final Spend spend;

  /// The app category it is filed under, for the explanation.
  final String categoryId, categoryLabel;
}

/// What a better card choice would have added in one category.
class MissedCategory {
  const MissedCategory({
    required this.categoryId,
    required this.categoryLabel,
    required this.missedMinor,
    required this.payments,
    required this.bestTitle,
  });
  final String categoryId, categoryLabel;
  final int missedMinor;

  /// Payments in this category paid with a card that earned less.
  final int payments;

  /// The card that would have earned the most for the biggest of them.
  final String bestTitle;
}

class FoundMissed {
  const FoundMissed({
    this.totalMinor = 0,
    this.categories = const [],
    this.checked = 0,
    this.estimated = false,
    this.currency = 'AED',
  });
  static const none = FoundMissed();

  /// The billing currency of the cards compared: every figure is in it.
  /// Cards are only compared with cards billed in the same currency.
  final String currency;

  /// This result with its figures marked as [code].
  FoundMissed inCurrency(String code) => FoundMissed(
    totalMinor: totalMinor,
    categories: categories,
    checked: checked,
    estimated: estimated,
    currency: code,
  );

  /// Left on the table across the window, fils.
  final int totalMinor;

  /// Biggest miss first.
  final List<MissedCategory> categories;

  /// Payments compared against the person's other cards.
  final int checked;

  /// Some figure rests on catalog terms not verified with the issuer.
  final bool estimated;

  /// Something real to show: never a zero or a made-up figure.
  bool get show => totalMinor > 0 && categories.isNotEmpty;
}

/// True when the card earns anything at all (a base rate or a rule).
bool earnsRewards(CardSpec spec) =>
    spec.baseRate > 0 || spec.rules.any((r) => r.rate > 0);

/// Left on the table for the payments dated [from] to [to] (inclusive).
/// [spends] may start earlier than [from] (the start of the reward cycle),
/// so caps already used count; only payments inside the window add to the
/// total. Payments on a card not in [cards] are left out.
FoundMissed foundMissedCashback({
  required List<FoundCard> cards,
  required List<FoundCardSpend> spends,
  required CalDate from,
  required CalDate to,
}) {
  if (cards.where((c) => earnsRewards(c.spec)).length < 2) {
    return FoundMissed.none;
  }
  final byId = {for (final c in cards) c.id: c};
  final cycleOf = <String, CalDate>{};
  final state = <String, CycleResult>{};
  // Stable: same day keeps the order given.
  final ordered = [for (final (i, s) in spends.indexed) (i, s)]
    ..sort((a, b) {
      final d = a.$2.date.compareTo(b.$2.date);
      return d != 0 ? d : a.$1.compareTo(b.$1);
    });

  // What each card carried in each of its cycles, known in hindsight: a card
  // that never reached its minimum spend would not have earned either.
  final cycleTotal = <(String, CalDate), int>{};
  for (final s in spends) {
    final card = byId[s.cardId];
    if (card == null || s.spend.amountMinor <= 0) continue;
    final key = (card.id, cycleBounds(s.date, card.statementDay).$1);
    cycleTotal[key] = (cycleTotal[key] ?? 0) + s.spend.amountMinor;
  }

  final perCat =
      <String, ({String label, int missed, int n, int top, String best})>{};
  var total = 0, checked = 0;
  var estimated = false;
  for (final (_, s) in ordered) {
    final card = byId[s.cardId];
    if (card == null || s.spend.amountMinor <= 0) continue;
    for (final c in cards) {
      final start = cycleBounds(s.date, c.statementDay).$1;
      if (cycleOf[c.id] != start) {
        cycleOf[c.id] = start;
        state[c.id] = CycleResult();
      }
    }
    if (s.spend.isPurchase && s.date >= from && s.date <= to) {
      final ranked = rankCards(
        [
          for (final c in cards)
            RankableCard(
              id: c.id,
              title: c.title,
              spec: c.spec,
              state: state[c.id]!,
              createdOrder: c.order,
              projectedSpendMinor: cycleTotal[(c.id, cycleOf[c.id]!)] ?? 0,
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
          total += miss;
          estimated =
              estimated || card.unverified || byId[best.card.id]!.unverified;
          final prev = perCat[s.categoryId];
          perCat[s.categoryId] = (
            label: s.categoryLabel,
            missed: (prev?.missed ?? 0) + miss,
            n: (prev?.n ?? 0) + 1,
            top: prev == null || miss > prev.top ? miss : prev.top,
            best: prev == null || miss > prev.top ? best.card.title : prev.best,
          );
        }
      }
    }
    final st = state[s.cardId]!;
    st.spendMinor += s.spend.amountMinor;
    st.earnedUnits += earn(card.spec, s.spend, st.usage).$1;
  }

  final categories =
      [
        for (final MapEntry(key: id, value: v) in perCat.entries)
          MissedCategory(
            categoryId: id,
            categoryLabel: v.label,
            missedMinor: v.missed,
            payments: v.n,
            bestTitle: v.best,
          ),
      ]..sort((a, b) {
        final m = b.missedMinor.compareTo(a.missedMinor);
        return m != 0 ? m : a.categoryId.compareTo(b.categoryId);
      });
  return FoundMissed(
    totalMinor: total,
    categories: categories,
    checked: checked,
    estimated: estimated,
  );
}
