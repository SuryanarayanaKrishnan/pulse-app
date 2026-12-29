import '../core/engine/dates.dart';
import 'kv_store.dart';

/// The last day a statement, or the first read of past bank texts, brought
/// payments in. "Where last month went" is offered from it (#729).
const lastMonthOfferKey = 'reports.last_month_offer';

/// Remembers that past payments came in on [today].
Future<void> offerLastMonth(KvStore kv, CalDate today) async {
  try {
    await kv.write(lastMonthOfferKey, today.toIso());
  } on Object {
    // Storage unreadable: it is just not offered. Reports is on Budget.
  }
}
