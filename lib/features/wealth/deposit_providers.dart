/// Fixed deposits (#545): storage through [HoldingStore], values from the
/// deposit engine, maturity reminders through [Reminders], and the
/// maturities for the Upcoming list. Everything stays on the phone.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/holdings/deposits.dart';
import '../../core/engine/holdings/holding_meta.dart';
import '../../core/engine/valuation.dart';
import '../../core/utils/app_clock.dart';
import '../../core/utils/money.dart';
import '../../core/utils/money_format.dart';
import '../../data/local/holding_store.dart';
import '../../data/local/reminder_ledger.dart';
import '../../data/local/reminders.dart';
import '../../data/providers.dart';

/// The [ReminderLedger] group deposits are kept under.
const depositLedgerGroup = 'fd';

/// Days before maturity that a reminder fires.
const depositReminderDays = [7, 1];

/// Distinct notification id for one maturity reminder of one deposit.
int depositNotificationId(String holdingId, int daysBefore) =>
    notificationIdFor('fd-maturity:$holdingId:$daysBefore');

/// "AED 1,234" / "₹1,23,456" style amount for a deposit's own currency,
/// the same way every holding in another currency reads (#543).
String depositMoney(int minor, String currency, {bool decimals = false}) {
  if (currency == 'AED') return Money.aed(minor / 100, decimals: decimals);
  return formatMoney(decimals ? minor : (minor / 100).round() * 100, currency);
}

/// One deposit as the screens see it.
class DepositView {
  const DepositView({
    required this.holding,
    required this.meta,
    required this.today,
  });
  final ManualHolding holding;
  final DepositMeta meta;
  final CalDate today;

  String get id => holding.id;
  String get currency => holding.currency;
  String get title => meta.bank.isEmpty ? holding.name : meta.bank;

  int get valueMinor => depositValueMinor(meta, today) ?? meta.principalMinor;
  int get maturityMinor => depositMaturityValueMinor(meta);

  /// Kept in the deposit (cumulative) or paid out so far (periodic), on the
  /// same day count as [valueMinor] (value minus principal when cumulative).
  int get interestSoFarMinor => interestEarnedMinor(meta, meta.startOn, today);

  /// Interest in the current Indian financial year (1 April to 31 March).
  int get interestThisFyMinor =>
      indiaFyInterestMinor(meta, indiaFyStartYear(today));

  int get daysToMaturity => meta.maturesOn.daysSince(today);
  bool get matured => daysToMaturity <= 0;
}

/// An FD maturity for the Wealth Upcoming list.
class DepositUpcoming {
  const DepositUpcoming({
    required this.holdingId,
    required this.title,
    required this.detail,
    required this.date,
    required this.status,
    required this.maturityMinor,
    required this.currency,
  });
  final String holdingId, title, detail, currency;
  final CalDate date;
  final DueStatus status;
  final int maturityMinor;
}

List<DepositView> _views(List<ManualHolding> rows, CalDate today) => [
  for (final h in rows)
    if (h.deposit case final m?) DepositView(holding: h, meta: m, today: today),
];

/// Saves, renews and removes deposits and keeps their reminders in step.
class DepositService {
  DepositService({
    required this.store,
    Reminders? reminders,
    ReminderLedger? ledger,
    DateTime Function()? clock,
  }) : reminders = reminders ?? const NoopReminders(),
       ledger = ledger ?? MemoryReminderLedger(),
       _clock = clock ?? AppClock.now;

  final HoldingStore store;
  final Reminders reminders;
  final ReminderLedger ledger;
  final DateTime Function() _clock;

  CalDate get today => toDubaiDate(_clock());

  Future<List<DepositView>> deposits() async =>
      _views(await store.holdings(kind: DepositMeta.kind), today);

  /// Saves [meta] (new when [id] is null) with today's computed value in
  /// `valueMinor`, and reschedules its reminders.
  Future<ManualHolding> save({
    String? id,
    required DepositMeta meta,
    required String currency,
    String owner = 'me',
    bool isPrivate = false,
  }) async {
    final saved = await store.saveHolding(
      ManualHolding(
        id: id ?? '',
        kind: DepositMeta.kind,
        name: meta.bank.trim().isEmpty ? 'Fixed deposit' : meta.bank.trim(),
        currency: currency,
        valueMinor: depositValueMinor(meta, today) ?? meta.principalMinor,
        meta: meta.toJson(),
        owner: owner,
        isPrivate: isPrivate,
      ),
    );
    await _schedule(saved);
    return saved;
  }

  /// Rolls a matured deposit into a new term from the old maturity date,
  /// for the same length, at the same rate. A cumulative deposit carries its
  /// maturity value over as the new principal.
  Future<ManualHolding> renew(DepositView v) {
    final m = v.meta;
    final months = wholeMonthsBetween(m.startOn, m.maturesOn);
    final start = m.maturesOn;
    final end = months != null
        ? depositAddMonths(start, months)
        : start.addDays(m.maturesOn.daysSince(m.startOn).clamp(1, 36500));
    return save(
      id: v.id,
      currency: v.currency,
      owner: v.holding.owner,
      isPrivate: v.holding.isPrivate,
      meta: DepositMeta(
        bank: m.bank,
        principalMinor: m.payout == DepositPayout.cumulative
            ? depositMaturityValueMinor(m)
            : m.principalMinor,
        rateBps: m.rateBps,
        startOn: start,
        maturesOn: end,
        compounding: m.compounding,
        payout: m.payout,
        autoRenew: m.autoRenew,
        documentId: m.documentId,
      ),
    );
  }

  /// Marks the delete, cancels the reminders, then deletes the row (#600):
  /// killed anywhere in between, the next app start finishes the delete and
  /// leaves no reminder behind ([rescheduleAll]).
  Future<void> delete(String id) async {
    await ledger.mark(depositLedgerGroup, id, LedgerMark.deleting);
    await cancelReminders(id);
    await store.deleteHolding(id);
    await ledger.drop(depositLedgerGroup, id);
  }

  Future<void> cancelReminders(String id) async {
    for (final d in depositReminderDays) {
      await reminders.cancel(depositNotificationId(id, d));
    }
  }

  Future<void> _schedule(ManualHolding h, {bool mark = true}) async {
    if (mark) {
      await ledger.mark(depositLedgerGroup, h.id, LedgerMark.scheduled);
    }
    await cancelReminders(h.id);
    final m = h.deposit;
    if (m == null) return;
    final bank = m.bank.isEmpty ? 'Your' : m.bank;
    final amount = depositMoney(depositMaturityValueMinor(m), h.currency);
    for (final d in depositReminderDays) {
      final at = reminderTime(m.maturesOn, d, _clock());
      if (at == null) continue;
      await reminders.schedule(
        id: depositNotificationId(h.id, d),
        title:
            '$bank fixed deposit matures ${d == 1 ? 'tomorrow' : 'in $d days'}',
        body: m.payout == DepositPayout.cumulative
            ? 'About $amount at maturity. Decide whether to renew it or take the money.'
            : '$amount comes back at maturity. Decide whether to renew it or take the money.',
        at: at,
      );
    }
  }

  /// Re-registers every deposit's reminders; safe on each app open. First
  /// clears the reminders of deposits that are gone and finishes a delete
  /// that was cut off ([sweepReminderLedger]).
  Future<void> rescheduleAll() async {
    final rows = await store.holdings(kind: DepositMeta.kind);
    final live = await sweepReminderLedger(
      ledger: ledger,
      group: depositLedgerGroup,
      live: {for (final h in rows) h.id},
      cancel: cancelReminders,
      finishDelete: store.deleteHolding,
    );
    for (final h in rows) {
      if (live.contains(h.id)) await _schedule(h, mark: false);
    }
  }
}

/// Re-registers every deposit's maturity reminders (call on app start).
Future<void> rescheduleDepositReminders(
  HoldingStore store,
  Reminders reminders, {
  ReminderLedger? ledger,
  DateTime Function()? clock,
}) => DepositService(
  store: store,
  reminders: reminders,
  ledger: ledger,
  clock: clock,
).rescheduleAll();

/// Deposit maturities within [withinDays] of [today], soonest first, plus
/// any that matured and still wait for "Renewed or paid out?".
Future<List<DepositUpcoming>> depositUpcoming(
  HoldingStore store, {
  required CalDate today,
  int withinDays = 60,
}) async {
  final out = <DepositUpcoming>[];
  for (final v in _views(await store.holdings(kind: DepositMeta.kind), today)) {
    final days = v.daysToMaturity;
    if (days > withinDays) continue;
    out.add(
      DepositUpcoming(
        holdingId: v.id,
        title: '${v.title} fixed deposit',
        detail: days <= 0
            ? 'Matured. Renewed or paid out?'
            : 'Matures ${dueText(v.meta.maturesOn, today)} · ${depositMoney(v.maturityMinor, v.currency)}',
        date: v.meta.maturesOn,
        status: dueStatus(v.meta.maturesOn, today, soonDays: 7),
        maturityMinor: v.maturityMinor,
        currency: v.currency,
      ),
    );
  }
  out.sort((a, b) => a.date.compareTo(b.date));
  return out;
}

final depositServiceProvider = Provider<DepositService>(
  (ref) => DepositService(
    store: ref.watch(holdingStoreProvider),
    reminders: ref.watch(remindersProvider),
    ledger: ref.watch(reminderLedgerProvider),
  ),
);

final depositsProvider = FutureProvider<List<DepositView>>(
  (ref) => ref.watch(depositServiceProvider).deposits(),
);

/// Maturities in the next 60 days (and matured ones waiting for an answer).
final depositUpcomingProvider = FutureProvider<List<DepositUpcoming>>((ref) {
  final svc = ref.watch(depositServiceProvider);
  return depositUpcoming(svc.store, today: svc.today);
});

/// Refreshes the deposit lists and net worth after a change.
void invalidateDeposits(WidgetRef ref) {
  ref.invalidate(depositsProvider);
  ref.invalidate(depositUpcomingProvider);
  invalidateWealth(ref);
}
