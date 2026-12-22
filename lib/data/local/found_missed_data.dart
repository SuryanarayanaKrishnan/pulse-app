import 'package:drift/drift.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/found_missed.dart';
import '../../core/engine/merchants.dart';
import '../../core/engine/prices.dart' show PriceBook;
import '../../core/engine/rewards.dart';
import '../models.dart' show SpendCategory;
import 'card_cycles.dart';
import 'database.dart';
import 'fx_rows.dart';

/// "Left on the table" for the card payments found from [from] to [to]
/// (#337): the cards the person holds, their payments from the start of
/// each card's reward cycle (so caps already used count), on the device.
/// Payments taken out of the budget are left out, as on "Everything
/// found". [FoundMissed.none] with fewer than two cards that earn.
Future<FoundMissed> buildFoundMissedData(
  PulseDatabase db,
  CalDate from,
  CalDate to, {
  PriceBook? fx,
}) async {
  final owned = await loadOwnedCards(db);
  // A payment is only compared with cards billed in the same currency: an
  // Indian card's caps and rates are in rupees, a UAE card's in dirhams.
  // The currency with the most earning cards is compared (AED on a tie).
  final currency = dominantCardCurrency(
    owned.where((c) => earnsRewards(c.spec)),
  );
  final cards = [
    for (final c in owned)
      if (c.currency == currency) c,
  ];
  if (cards.where((c) => earnsRewards(c.spec)).length < 2) {
    return FoundMissed.none;
  }
  var earliest = from;
  for (final c in cards) {
    final start = cycleBounds(from, c.account.statementDay).$1;
    if (start < earliest) earliest = start;
  }
  final names = {
    for (final c in await db.select(db.categories).get()) c.id: c.name,
  };
  String label(String? id) =>
      SpendCategory.byId(id)?.label ?? names[id] ?? 'Other';

  // Replay in the order payments actually posted, across all cards: caps
  // fill in that order, so grouping by card would let a later payment on
  // the better card erase an earlier miss (or invent one).
  final spends = <(DateTime, String, FoundCardSpend)>[];
  for (final c in cards) {
    final raw =
        await (db.select(db.transactions)
              ..where(
                (t) =>
                    t.accountId.equals(c.account.id) &
                    t.deletedAt.isNull() &
                    t.direction.equals('debit') &
                    t.excludeFromBudget.equals(false) &
                    t.postedAt.isBiggerOrEqualValue(
                      atDate(earliest).subtract(const Duration(hours: 12)),
                    ) &
                    t.postedAt.isSmallerOrEqualValue(
                      atDate(to).add(const Duration(hours: 36)),
                    ),
              )
              ..orderBy([
                (t) => OrderingTerm.asc(t.postedAt),
                (t) => OrderingTerm.asc(t.id),
              ]))
            .get();
    for (final t in rowsInCurrency(raw, currency, fx, onlyTarget: true)) {
      final d = toDubaiDate(t.postedAt);
      if (d < earliest || d > to) continue;
      final name = t.merchantNormalized ?? t.merchantRaw ?? '';
      spends.add((
        t.postedAt,
        t.id,
        FoundCardSpend(
          cardId: c.account.id,
          date: d,
          spend: Spend(
            t.amountMinor,
            rewardSlug(t.categoryId),
            merchantKey(name),
          ),
          categoryId: t.categoryId ?? 'other',
          categoryLabel: label(t.categoryId),
        ),
      ));
    }
  }
  final out = foundMissedCashback(
    cards: [
      for (final c in cards)
        FoundCard(
          id: c.account.id,
          title: c.title,
          spec: c.spec,
          order: c.order,
          statementDay: c.account.statementDay,
          unverified: c.catalog.verifiedOn == null,
        ),
    ],
    spends: [
      for (final s
          in spends..sort((a, b) {
            final t = a.$1.compareTo(b.$1);
            return t != 0 ? t : a.$2.compareTo(b.$2);
          }))
        s.$3,
    ],
    from: from,
    to: to,
  );
  return currency == 'AED' ? out : out.inCurrency(currency);
}
