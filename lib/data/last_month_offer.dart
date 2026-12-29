import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../capture/last_month_mark.dart';
import '../capture/providers.dart' show kvStoreProvider;
import '../core/engine/dates.dart';
import '../core/engine/pay_cycle.dart';
import '../core/engine/spend_report.dart';
import 'providers.dart';
import 'recurring_providers.dart';

export '../capture/last_month_mark.dart';

/// The month (first day, ISO) whose offer was hidden or opened.
const lastMonthHiddenKey = 'reports.last_month_hidden';

/// How long the offer stays up when nobody touches it.
const lastMonthOfferDays = 30;

/// Spending by category in one finished budget month.
class LastMonthSpend {
  const LastMonthSpend(this.month, this.range, this.slices, this.isLast);

  /// The month it is named by, as Reports counts them (first day).
  final CalDate month;
  final ReportRange range;

  /// Largest first.
  final List<SpendSlice> slices;

  /// False when last month has nothing and this is an earlier one.
  final bool isLast;

  int get totalMinor => slices.fold(0, (a, s) => a + s.totalMinor);
  int get count => slices.fold(0, (a, s) => a + s.count);
}

/// The last finished month with spending in it, going back a year at most.
/// Null when there is none.
LastMonthSpend? lastMonthSpendOf(
  List<SpendRow> rows, {
  required CalDate today,
  int payday = 1,
}) {
  final now = payCycleOn(today, payday).start;
  final index = now.year * 12 + now.month - 1;
  for (var back = 1; back <= 12; back++) {
    final i = index - back;
    final month = CalDate(i ~/ 12, i % 12 + 1, 1);
    final range = ReportRange.month(month, payday: payday);
    final slices = spendByCategory(rows, range);
    if (slices.isNotEmpty) {
      return LastMonthSpend(month, range, slices, back == 1);
    }
  }
  return null;
}

final lastMonthSpendProvider = FutureProvider<LastMonthSpend?>((ref) async {
  final rows = await ref.watch(spendRowsProvider.future);
  final cycle = await ref.watch(payCycleProvider.future);
  return lastMonthSpendOf(
    rows,
    today: ref.watch(recurringTodayProvider),
    payday: cycle.payday,
  );
});

/// The month to offer now, or null: nothing came in lately, there is no
/// finished month to show, or it was hidden. Refreshed with the ledger, so
/// the offer shows as soon as the payments are in; the payments are only
/// read when something did come in.
final lastMonthOfferProvider = FutureProvider<LastMonthSpend?>((ref) async {
  final kv = ref.watch(kvStoreProvider);
  final today = ref.watch(recurringTodayProvider);
  try {
    final raw = await kv.read(lastMonthOfferKey);
    final since = raw == null ? null : parseDate(raw);
    if (since == null || today.daysSince(since) >= lastMonthOfferDays) {
      return null;
    }
    final hidden = await kv.read(lastMonthHiddenKey);
    final spend = await ref.watch(lastMonthSpendProvider.future);
    return hidden == spend?.month.toIso() ? null : spend;
  } on Object {
    return null;
  }
});

/// "Hide", or opened: this month is not offered again.
Future<void> hideLastMonthOffer(WidgetRef ref, CalDate month) async {
  try {
    await ref.read(kvStoreProvider).write(lastMonthHiddenKey, month.toIso());
  } on Object {
    // Not worth an error: it shows again next launch.
  }
  ref.invalidate(lastMonthOfferProvider);
}
