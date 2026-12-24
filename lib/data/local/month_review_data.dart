import 'package:drift/drift.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/merchants.dart';
import '../../core/engine/month_review.dart';
import '../../core/engine/pay_cycle.dart';
import '../../core/engine/rewards.dart';
import 'card_cycles.dart';
import '../../core/engine/prices.dart' show PriceBook;
import 'database.dart';
import 'fx_rows.dart';

/// The monthly review for the budget month named by [anyDay]'s month (the
/// calendar month when [payday] is 1; otherwise the cycle that starts on
/// payday in that month), built from the card payments on the device.
///
/// Each card is counted over its own statement cycle, because that is when its
/// caps reset: the cycle containing the budget month's last day, or [today]
/// for the month in progress. A card with no statement day uses the budget
/// month itself.
Future<MonthReview> buildMonthReviewData(
  PulseDatabase db,
  CalDate anyDay,
  CalDate today, {
  int payday = 1,
  PriceBook? fx,
}) async {
  final owned = await loadOwnedCards(db);
  if (owned.isEmpty) return MonthReview.empty;
  // Cards are compared with each other and their earnings added up, so the
  // review covers the cards billed in one currency (the one most cards use),
  // each counted in that billing currency, never in the home currency.
  final currency = dominantCardCurrency(owned);
  final cards = [
    for (final c in owned)
      if (c.currency == currency) c,
  ];
  final period = payCycleStartingIn(anyDay.year, anyDay.month, payday);
  final ref = period.end < today ? period.end : today;
  final windows = {
    for (final c in cards)
      c.account.id: c.account.statementDay == null
          ? (period.start, period.end)
          : cycleBounds(
              ref < period.start ? period.start : ref,
              c.account.statementDay,
            ),
  };
  final spends = <ReviewSpend>[];
  for (final c in cards) {
    final (start, end) = windows[c.account.id]!;
    final rawRows =
        await (db.select(db.transactions)
              ..where(
                (t) =>
                    t.accountId.equals(c.account.id) &
                    t.deletedAt.isNull() &
                    t.direction.equals('debit') &
                    t.postedAt.isBiggerOrEqualValue(
                      atDate(start).subtract(const Duration(hours: 12)),
                    ) &
                    t.postedAt.isSmallerOrEqualValue(
                      atDate(end).add(const Duration(hours: 36)),
                    ),
              )
              ..orderBy([
                (t) => OrderingTerm.asc(t.postedAt),
                (t) => OrderingTerm.asc(t.id),
              ]))
            .get();
    final rows = rowsInCurrency(rawRows, currency, fx, onlyTarget: true);
    for (final t in rows) {
      final d = toDubaiDate(t.postedAt);
      if (d < start || d > end) continue;
      final name = t.merchantNormalized ?? t.merchantRaw ?? '';
      spends.add(
        ReviewSpend(
          cardId: c.account.id,
          date: d,
          spend: Spend(
            t.amountMinor,
            rewardSlug(t.categoryId),
            merchantKey(name),
          ),
          merchant: name,
        ),
      );
    }
  }
  final review = reviewMonth(
    cards: [
      for (final c in cards)
        ReviewCard(
          id: c.account.id,
          title: c.title,
          spec: c.spec,
          order: c.order,
          unverified: c.catalog.verifiedOn == null,
          from: windows[c.account.id]!.$1,
          to: windows[c.account.id]!.$2,
        ),
    ],
    spends: spends,
  );
  return currency == 'AED' ? review : review.inCurrency(currency);
}
