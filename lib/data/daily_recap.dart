import '../core/engine/dates.dart';
import '../core/utils/money.dart';
import 'models.dart';
import 'why_number.dart' show countsAsSpend;

/// Yesterday in one sentence, worked out by rules on this phone. No AI: the
/// numbers come from the same spend rule the Budget uses.
class DailyRecap {
  const DailyRecap({
    required this.spent,
    required this.count,
    this.topMerchant,
    this.currency = 'AED',
  });

  /// Spent yesterday in [currency], refunds taken off.
  final double spent;

  /// The home currency [spent] is in (#583).
  final String currency;

  /// Payments that counted.
  final int count;

  /// Where most of it went, when more than one payment was made.
  final String? topMerchant;

  String get line {
    if (count == 0 || spent <= 0) return 'Nothing spent yesterday.';
    final amount = Money.fmt(spent, currency, decimals: false);
    if (count == 1) {
      return topMerchant == null
          ? 'Yesterday you spent $amount.'
          : 'Yesterday you spent $amount at $topMerchant.';
    }
    return topMerchant == null
        ? 'Yesterday you spent $amount on $count payments.'
        : 'Yesterday you spent $amount on $count payments, most at $topMerchant.';
  }
}

/// The recap for the Dubai day before [today].
DailyRecap dailyRecap(List<Transaction> all, {required CalDate today}) {
  final day = today.addDays(-1);
  var spent = 0.0;
  var count = 0;
  final byMerchant = <String, double>{};
  for (final t in all) {
    if (!countsAsSpend(t)) continue;
    if (toDubaiDate(t.date) != day) continue;
    final v = t.spendAmount;
    spent += v;
    if (!t.refund) count++;
    final m = t.merchant.trim();
    if (m.isNotEmpty) byMerchant[m] = (byMerchant[m] ?? 0) + v;
  }
  String? top;
  var best = 0.0;
  for (final e in byMerchant.entries) {
    if (e.value > best) {
      best = e.value;
      top = e.key;
    }
  }
  return DailyRecap(
    spent: spent,
    count: count,
    topMerchant: top,
    // Every payment carries the home currency its spendAmount is in.
    currency: all.isEmpty ? 'AED' : all.first.homeCurrency,
  );
}

/// What counted as spending on each of the [days] Dubai days ending [today],
/// oldest first, so the last value is today. The same spend rule the Budget
/// uses; a day whose refunds outweigh its payments reads as zero.
List<double> spendByDay(
  List<Transaction> all, {
  required CalDate today,
  int days = 14,
}) {
  final out = List<double>.filled(days, 0);
  final first = today.addDays(-(days - 1));
  for (final t in all) {
    if (!countsAsSpend(t)) continue;
    final d = toDubaiDate(t.date);
    if (d < first || d > today) continue;
    out[d.daysSince(first)] += t.spendAmount;
  }
  return [for (final v in out) v < 0 ? 0.0 : v];
}
