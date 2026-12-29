import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/analytics/analytics.dart';
import '../core/engine/dates.dart';
import '../core/engine/merchants.dart' show merchantKey;
import '../core/engine/nw_history.dart';
import '../core/engine/pay_cycle.dart';
import '../core/engine/receipts/mail_renewals.dart';
import '../core/engine/recurring.dart';
import '../core/engine/recurring_overrides.dart';
import '../core/engine/recurring_plan.dart';
import '../core/engine/spend_report.dart';
import '../core/engine/sub_watch.dart';
import '../core/engine/subscriptions.dart';
import '../core/engine/valuation.dart' show notificationIdFor;
import '../core/household/household_engine.dart' show billShares;
import '../core/source/payment_source_provider.dart';
import '../capture/providers.dart' show kvStoreProvider;
import '../household/household_providers.dart';
import 'card_util.dart' show cardDueTitle;
import 'field_origins.dart' show txWires;
import 'providers.dart';
import 'recurring_service.dart';
import 'repository.dart';
import '../core/utils/app_clock.dart';
import 'home_currency_providers.dart';

/// "Today" for these screens (Dubai calendar). Overridden in tests.
final recurringTodayProvider = Provider<CalDate>(
  (ref) => toDubaiDate(AppClock.now()),
);

final recurringStoreProvider = Provider<RecurringStore>((ref) {
  final db = ref.watch(localDatabaseProvider);
  return db == null ? MemoryRecurringStore() : DriftRecurringStore(db);
});

/// Confirm / ignore verdicts, with the setter.
class RecurringChoicesNotifier extends AsyncNotifier<Map<String, RecChoice>> {
  @override
  Future<Map<String, RecChoice>> build() =>
      ref.watch(recurringStoreProvider).choices();

  Future<void> choose(Series s, RecChoice? choice) =>
      chooseKey(s.key, s.merchant, choice, cadence: s.cadence);

  /// Same, for a subscription that is not a series yet (a first charge).
  Future<void> chooseKey(
    String key,
    String merchant,
    RecChoice? choice, {
    String cadence = 'monthly',
  }) async {
    await ref
        .read(recurringStoreProvider)
        .setChoice(key, choice, merchant: merchant);
    state = AsyncData(await ref.read(recurringStoreProvider).choices());
    // The projected bills in Safe to spend depend on what is ignored.
    ref.invalidate(safeToSpendProvider);
    ref.invalidate(cashflowProvider);
    if (choice == RecChoice.confirmed) {
      ref
          .read(analyticsProvider)
          .track(
            AnalyticsEvent.recurringConfirmed(
              customEveryDays(cadence) == null ? cadence : 'custom',
            ),
          );
    }
  }
}

/// Subscriptions added by hand and edits to detected ones, with the setters.
/// Detection is a draft: what is saved here wins everywhere a recurring
/// payment shows (the Recurring screen, Subscriptions, upcoming bills, Safe
/// to spend, renewal reminders).
class RecurringOverridesNotifier extends AsyncNotifier<List<RecOverride>> {
  @override
  Future<List<RecOverride>> build() =>
      ref.watch(recurringStoreProvider).overrides();

  RecurringStore get _store => ref.read(recurringStoreProvider);

  Future<void> _changed() async {
    state = AsyncData(await _store.overrides());
    ref.invalidate(safeToSpendProvider);
    ref.invalidate(cashflowProvider);
  }

  /// Saves [o] (a new hand-added subscription, or an edit).
  Future<void> save(RecOverride o) async {
    await _store.saveOverride(o);
    await _changed();
  }

  /// Removes the override for [key]: a hand-added subscription is deleted, an
  /// edited one goes back to what Pulse found. Returns what was there, for
  /// Undo ([save] it again).
  Future<RecOverride?> remove(String key) async {
    final was = (await _store.overrides())
        .where((o) => o.key == key)
        .firstOrNull;
    await _store.deleteOverride(key);
    await _changed();
    return was;
  }

  /// "I stopped it" (or, with [stopped] false, "it is still going") for [s].
  /// A charge after the stop day means it is running again.
  Future<void> setStopped(Series s, bool stopped) async {
    final was = (await _store.overrides())
        .where((o) => o.key == s.key)
        .firstOrNull;
    final today = ref.read(recurringTodayProvider);
    final base = was ?? RecOverride(key: s.key, manual: s.manual);
    final next = stopped
        // Stopped for good: a pause on it ends.
        ? base.copyWith(clearStopped: true).copyWith(stoppedOn: today)
        : base.copyWith(clearStopped: true);
    final empty =
        !next.manual &&
        next.stoppedOn == null &&
        next.name == null &&
        next.amountMinor == null &&
        next.cadence == null &&
        next.nextOn == null &&
        next.accountId == null &&
        next.categoryId == null;
    if (empty) {
      await _store.deleteOverride(s.key);
    } else {
      await _store.saveOverride(next);
    }
    await _changed();
  }

  /// Pauses [s] from today until [until], when it starts again: it leaves
  /// totals, upcoming bills and reminders until then. Resume early with
  /// [setStopped] false.
  Future<void> setPaused(Series s, CalDate until) async {
    final was = (await _store.overrides())
        .where((o) => o.key == s.key)
        .firstOrNull;
    final today = ref.read(recurringTodayProvider);
    final base = was ?? RecOverride(key: s.key, manual: s.manual);
    await _store.saveOverride(
      base.copyWith(stoppedOn: today, pausedUntil: until),
    );
    await _changed();
  }

  /// The key a new hand-added subscription called [name] is kept under.
  Future<String> keyFor(String name) async {
    final taken = {for (final o in await _store.overrides()) o.key};
    return manualKey(
      merchantKey(name),
      taken,
      DateTime.now().microsecondsSinceEpoch.toRadixString(36),
    );
  }
}

final recurringOverridesProvider =
    AsyncNotifierProvider<RecurringOverridesNotifier, List<RecOverride>>(
      RecurringOverridesNotifier.new,
    );

final recurringChoicesProvider =
    AsyncNotifierProvider<RecurringChoicesNotifier, Map<String, RecChoice>>(
      RecurringChoicesNotifier.new,
    );

final recurringChargesProvider = FutureProvider<List<Charge>>(
  (ref) async => chargesFrom(await ref.watch(transactionsProvider.future)),
);

/// Detected series with the user's edits applied, plus the subscriptions
/// added by hand.
final recurringSeriesProvider = FutureProvider<List<Series>>((ref) async {
  final (charges, overrides) = await (
    ref.watch(recurringChargesProvider.future),
    ref.watch(recurringOverridesProvider.future),
  ).wait;
  final today = ref.watch(recurringTodayProvider);
  return applyOverrides(detect(charges, today), overrides, today);
});

/// The card or account each recurring payment was last paid from, by its
/// merchant key: "renews 3 Jan · monthly · FAB Cashback ••4421".
final subBilledToProvider = FutureProvider<Map<String, (String, String)>>((
  ref,
) async {
  final txs = await ref.watch(transactionsProvider.future);
  final latest = <String, DateTime>{};
  final out = <String, (String, String)>{};
  for (final t in txs) {
    if (t.isIncome || t.excluded) continue;
    final key = merchantKey(t.merchant);
    if (key == null) continue;
    final seen = latest[key];
    if (seen == null || t.date.isAfter(seen)) {
      latest[key] = t.date;
      out[key] = (t.cardId, t.accountLabel);
    }
  }
  return out;
});

/// The channels (stored wire names) that saw each merchant's payments, by
/// merchant key: where a subscription was found ("From a bank text").
final subSourcesProvider = FutureProvider<Map<String, Set<String>>>((
  ref,
) async {
  final txs = await ref.watch(transactionsProvider.future);
  final out = <String, Set<String>>{};
  for (final t in txs) {
    if (t.isIncome) continue;
    final key = merchantKey(t.merchant);
    if (key == null) continue;
    (out[key] ??= <String>{}).addAll(txWires(t));
  }
  return out;
});

/// The (card id, account label) a subscription was last billed to, or null.
/// A card the user picked for it ([accountId]) comes first.
(String, String)? billedToId(
  Map<String, (String, String)>? billed,
  String subKey, {
  String? accountId,
}) => accountId != null ? (accountId, '') : billed?[subKey.split('#').first];

/// Upcoming renewals the connected mailboxes announced (#511): "your plan
/// will renew on 15 January". Re-read after every receipt scan (the scan
/// refreshes [receiptsWaitingProvider]).
final mailRenewalsProvider = FutureProvider<List<MailRenewal>>((ref) async {
  ref.watch(receiptsWaitingProvider);
  return await ref.watch(receiptServiceProvider)?.upcomingRenewals() ??
      const <MailRenewal>[];
});

/// The flat Subscriptions list: detected series, first charges and trials
/// that turned paid, with what deserves a look, and the renewals emails
/// say are coming.
final subRadarProvider = FutureProvider<SubRadar>((ref) async {
  final (series, charges, choices) = await (
    ref.watch(recurringSeriesProvider.future),
    ref.watch(recurringChargesProvider.future),
    ref.watch(recurringChoicesProvider.future),
  ).wait;
  final today = ref.watch(recurringTodayProvider);
  final dismissed = await ref.watch(subWatchDismissedProvider.future);
  final radar = buildRadar(
    series: series,
    candidates: detectCandidates(
      charges,
      today,
      seriesKeys: {for (final s in series) s.key.split('#').first},
    ),
    today: today,
    choices: choices,
    dismissed: dismissed,
  );
  List<MailRenewal> renewals;
  try {
    renewals = await ref.watch(mailRenewalsProvider.future);
  } on Object {
    renewals = const [];
  }
  return withMailRenewals(
    radar,
    renewals,
    today: today,
    ignoredKeys: {
      for (final e in choices.entries)
        if (e.value == RecChoice.ignored) e.key.split('#').first,
    },
  );
});

/// A stored on/off or set, in the small key-value store (never synced).
const _watchDismissedKey = 'subs.watch_dismissed';
const _headsUpKey = 'subs.renewal_heads_up';

/// The subscription-watch pairs the person said "Keep both" to (#285).
class SubWatchDismissedNotifier extends AsyncNotifier<Set<String>> {
  @override
  Future<Set<String>> build() async {
    try {
      final raw = await ref.read(kvStoreProvider).read(_watchDismissedKey);
      if (raw == null || raw.isEmpty) return {};
      return raw.split('\n').where((s) => s.isNotEmpty).toSet();
    } on Object {
      return {};
    }
  }

  Future<void> keepBoth(String id) async {
    final next = {...(await future), id};
    state = AsyncData(next);
    try {
      await ref
          .read(kvStoreProvider)
          .write(_watchDismissedKey, next.join('\n'));
    } on Object {
      // No storage: it stays dismissed until the app restarts.
    }
  }
}

final subWatchDismissedProvider =
    AsyncNotifierProvider<SubWatchDismissedNotifier, Set<String>>(
      SubWatchDismissedNotifier.new,
    );

/// "Renewal heads-up" in Settings: a notification a few days before each
/// subscription renews. On unless the person turns it off.
class RenewalHeadsUpNotifier extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async {
    try {
      return await ref.read(kvStoreProvider).read(_headsUpKey) != 'off';
    } on Object {
      return true;
    }
  }

  Future<void> set(bool on) async {
    state = AsyncData(on);
    try {
      await ref.read(kvStoreProvider).write(_headsUpKey, on ? 'on' : 'off');
    } on Object {
      // No storage: the choice holds until the app restarts.
    }
    await ref.read(rescheduleSubscriptionRemindersProvider)();
  }
}

final renewalHeadsUpProvider =
    AsyncNotifierProvider<RenewalHeadsUpNotifier, bool>(
      RenewalHeadsUpNotifier.new,
    );

/// The same service paid twice, or two services doing the same job (#285):
/// one calm card each in Subscriptions.
final subWatchesProvider = FutureProvider<List<SubWatch>>((ref) async {
  final (radar, txs, choices, dismissed) = await (
    ref.watch(subRadarProvider.future),
    ref.watch(transactionsProvider.future),
    ref.watch(recurringChoicesProvider.future),
    ref.watch(subWatchDismissedProvider.future),
  ).wait;
  return subWatches(
    radar: radar,
    charges: [
      for (final t in txs)
        if (!t.isIncome && !t.excluded && !t.category.isIncome)
          if (merchantKey(t.merchant) case final key?)
            CardCharge(
              toDubaiDate(t.date),
              (t.amount * 100).round(),
              t.merchant,
              key,
              t.cardId,
            ),
    ],
    today: ref.watch(recurringTodayProvider),
    dismissed: dismissed,
    ignoredKeys: {
      for (final e in choices.entries)
        if (e.value == RecChoice.ignored) subMerchantKey(e.key),
    },
  );
});

/// Re-registers the renewal reminders (a few days before each renewal).
/// Safe to call on every app open: each call replaces the last. Stopped or
/// hidden subscriptions have theirs cancelled, and with "Renewal heads-up"
/// off none is set.
final rescheduleSubscriptionRemindersProvider =
    Provider<Future<void> Function()>(
      (ref) =>
          () => _rescheduleSubscriptionReminders(ref),
    );

Future<void> _rescheduleSubscriptionReminders(Ref ref) async {
  final reminders = ref.read(remindersProvider);
  final radar = await ref.read(subRadarProvider.future);
  final series = await ref.read(recurringSeriesProvider.future);
  final choices = await ref.read(recurringChoicesProvider.future);
  for (final k in {
    ...choices.keys,
    for (final s in series) s.key,
    for (final i in radar.items) i.key,
  }) {
    await reminders.cancel(notificationIdFor('sub-renew:$k'));
  }
  if (!await ref.read(renewalHeadsUpProvider.future)) return;
  // The card each renewal will hit, by the same naming rule as the list.
  Map<String, (String, String)>? billed;
  try {
    await (
      ref.read(myCardsProvider.future),
      ref.read(bankAccountsProvider.future),
    ).wait;
    billed = await ref.read(subBilledToProvider.future);
  } on Object {
    billed = null;
  }
  final book = ref.read(paymentSourcesProvider);
  String? cardOf(SubItem i) {
    final b = billedToId(billed, i.key, accountId: i.series?.accountId);
    if (b == null) return null;
    final s = book.account(b.$1, captured: b.$2);
    return s.unknown ? null : s.label;
  }

  final today = ref.read(recurringTodayProvider);
  for (final r in renewalReminders(
    radar,
    today: today,
    now: AppClock.now(),
    // Renewals are in the home currency (#583), like the list.
    currency: ref.read(homeCurrencyProvider).code,
    cardOf: cardOf,
  )) {
    await reminders.schedule(
      id: notificationIdFor('sub-renew:${r.key}'),
      title: r.title,
      body: r.body,
      at: r.at,
    );
  }
}

/// The month the Recurring screen shows (first of month).
class RecurringMonthNotifier extends Notifier<CalDate> {
  @override
  CalDate build() => monthStart(ref.watch(recurringTodayProvider));
  void set(CalDate d) => state = monthStart(d);
}

final recurringMonthSelectionProvider =
    NotifierProvider<RecurringMonthNotifier, CalDate>(
      RecurringMonthNotifier.new,
    );

final recurringMonthProvider = FutureProvider<RecurringMonth>((ref) async {
  final today = ref.watch(recurringTodayProvider);
  final month = ref.watch(recurringMonthSelectionProvider);
  final (series, charges, choices, cards, joint) = await (
    ref.watch(recurringSeriesProvider.future),
    ref.watch(recurringChargesProvider.future),
    ref.watch(recurringChoicesProvider.future),
    ref.watch(myCardsProvider.future),
    ref.watch(jointDataProvider.future),
  ).wait;
  // The month is in the home currency (#583): the charges already are, and
  // card dues and household bill shares (kept in AED) are converted, so the
  // paid and still-to-come totals add up. The same figures for AED.
  final hm = ref.watch(homeMoneyProvider);
  int home(int aedMinor) => hm.minorFrom(aedMinor, 'AED') ?? aedMinor;
  return planMonth(
    series: series,
    charges: charges,
    today: today,
    anyDay: month,
    choices: choices,
    cardDues: [
      for (final c in cards)
        if (c.totalDue > 0)
          CardDueInput(
            c.id,
            cardDueTitle(c),
            toDubaiDate(c.dueDate),
            home((c.totalDue * 100).round()),
          ),
    ],
    bills: [
      if (joint != null)
        for (final b in joint.bills)
          BillInput(b.id, b.name, b.dueDay, home(billShares(b)[joint.me] ?? 0)),
    ],
  );
});

/// Net worth by day: the repository's own history, or the month-end series
/// spread across days.
final netWorthHistoryProvider = FutureProvider<List<NwPoint>>((ref) async {
  final repo = ref.watch(repositoryProvider);
  if (repo is NetWorthHistorySource)
    return (repo as NetWorthHistorySource).netWorthHistory();
  final nw = await ref.watch(netWorthProvider.future);
  final today = ref.watch(recurringTodayProvider);
  final n = nw.series.length;
  return [
    for (var i = 0; i < n; i++)
      NwPoint(
        CalDate(
          today.year,
          today.month - (n - 1 - i),
          1,
        ).addDays(i == n - 1 ? today.day - 1 : 27),
        (nw.series[i] * 100).round(),
        0,
      ),
  ];
});

class NwRangeNotifier extends Notifier<NwRange> {
  @override
  NwRange build() => NwRange.m6;
  void set(NwRange r) => state = r;
}

/// The chip the net worth chart is on; it stays while the app is open.
final nwRangeProvider = NotifierProvider<NwRangeNotifier, NwRange>(
  NwRangeNotifier.new,
);

/// Reports: the chosen span and how many months back it ends.
class ReportSpanNotifier extends Notifier<ReportSpan> {
  @override
  ReportSpan build() => ReportSpan.month;
  void set(ReportSpan s) => state = s;
}

final reportSpanProvider = NotifierProvider<ReportSpanNotifier, ReportSpan>(
  ReportSpanNotifier.new,
);

class ReportEndNotifier extends Notifier<CalDate> {
  @override
  CalDate build() {
    // The budget month today is in: with payday the 25th, 10 December is
    // still in the cycle that began in November.
    final today = ref.watch(recurringTodayProvider);
    final p = ref.watch(payCycleProvider).value;
    return monthStart(payCycleOn(today, p?.payday ?? 1).start);
  }

  void set(CalDate d) => state = monthStart(d);
}

/// The last month of the range (first of that month).
final reportEndProvider = NotifierProvider<ReportEndNotifier, CalDate>(
  ReportEndNotifier.new,
);

final spendRowsProvider = FutureProvider<List<SpendRow>>(
  (ref) async => spendRowsFrom(await ref.watch(transactionsProvider.future)),
);
