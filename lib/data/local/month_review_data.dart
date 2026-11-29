import 'package:drift/drift.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/merchants.dart';
import '../../core/engine/month_review.dart';
import '../../core/engine/pay_cycle.dart';
import '../../core/engine/rewards.dart';
import 'card_cycles.dart';
import 'database.dart';

/// The monthly review for the budget month named by [anyDay]'s month (the
/// calendar month when [payday] is 1; otherwise the cycle that starts on
/// payday in that month), built from the card payments on the device.
/// Cashback caps in the replay start fresh with the window, as before.
Future<MonthReview> buildMonthReviewData(
  PulseDatabase db,
  CalDate anyDay, {
  int payday = 1,
}) async {
  final cards = await loadOwnedCards(db);
  if (cards.isEmpty) return MonthReview.empty;
  final cycle = payCycleStartingIn(anyDay.year, anyDay.month, payday);
  final start = cycle.start;
  final end = cycle.end;
  final spends = <ReviewSpend>[];
  for (final c in cards) {
    final rows =
        await (db.select(db.transactions)
              ..where(
                (t) =>
                    t.accountId.equals(c.account.id) &
                    t.deletedAt.isNull() &
                    t.direction.equals('debit') &
                    t.currency.equals('AED') &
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
  return reviewMonth(
    cards: [
      for (final c in cards)
        ReviewCard(
          id: c.account.id,
          title: c.title,
          spec: c.spec,
          order: c.order,
          unverified: c.catalog.verifiedOn == null,
        ),
    ],
    spends: spends,
  );
}
