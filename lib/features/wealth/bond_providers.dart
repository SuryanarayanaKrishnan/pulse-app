/// Bonds on the phone (#546): the list with today's values, saving and
/// deleting with a maturity reminder, and the coupons and maturities due
/// soon for Upcoming. The maths is in `core/engine/holdings/bonds.dart`.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/engine/dates.dart';
import '../../core/utils/app_clock.dart';
import '../../core/engine/holdings/bonds.dart';
import '../../core/engine/holdings/holding_meta.dart';
import '../../core/engine/prices.dart';
import '../../core/engine/valuation.dart';
import '../../data/local/holding_store.dart';
import '../../data/local/reminder_ledger.dart';
import '../../data/local/reminders.dart';
import '../../data/providers.dart';

/// Meta key for the maturity reminder switch (on when absent).
const bondRemindKey = 'remindMaturity';

/// The [ReminderLedger] group bonds are kept under.
const bondLedgerGroup = 'bond';

/// Days before maturity the reminder fires.
const bondReminderDays = 7;

/// The price of a gram of 24K gold in [currency], in major units, from the
/// price book (AED per gram, converted with the book's FX). Null when either
/// price is missing.
double? bondGoldPerGram(PriceBook? book, String currency) {
  final aed = book?.gold24;
  final rate = book?.fx(currency);
  if (aed == null || rate == null || rate <= 0) return null;
  return aed / rate;
}

/// One bond as the screens show it on [on].
class BondView {
  BondView(this.holding, this.meta, this.on, {this.goldPerGram});
  final ManualHolding holding;
  final BondMeta meta;
  final CalDate on;

  /// 24K gold per gram in the bond's currency, for gold-linked bonds.
  final double? goldPerGram;

  String get id => holding.id;
  String get name => holding.name;
  String get currency => holding.currency;
  bool get matured => on > meta.maturesOn;
  bool get remindMaturity => holding.meta[bondRemindKey] != false;

  /// Gold-linked and valued from the gold price (not the face value).
  bool get goldPriced =>
      meta.type == BondType.goldLinked &&
      (meta.gramsPerUnit ?? 0) > 0 &&
      goldPerGram != null;

  late final int valueMinor =
      bondValueMinor(meta, on, gold24PerGram: goldPerGram) ?? 0;
  late final int accruedMinor = accruedInterestMinor(meta, on);
  late final CalDate? nextCouponOn = nextCoupon(meta, on);
  int? get nextCouponMinor {
    final d = nextCouponOn;
    return d == null ? null : couponOnMinor(meta, d);
  }

  late final int incomeLeftMinor = incomeToMaturityMinor(meta, on);
  late final double? ytm = yieldToMaturity(meta, on);

  /// Coupons from [on] (inclusive) up to a year ahead.
  List<(CalDate, int)> get nextYearCoupons {
    final end = CalDate(
      on.year + 1,
      on.month,
      on.month == 2 && on.day == 29 ? 28 : on.day,
    );
    return [
      for (final d in couponDates(meta, from: on))
        if (d >= on && d <= end) (d, couponOnMinor(meta, d)),
    ];
  }
}

/// Every bond with its value today (Dubai), gold-linked ones from the
/// cached gold price.
final bondsProvider = FutureProvider<List<BondView>>((ref) async {
  final store = ref.watch(holdingStoreProvider);
  PriceBook? book;
  try {
    book = await ref.watch(priceBookProvider.future);
  } on Object {
    book = null;
  }
  final today = toDubaiDate(AppClock.now());
  return [
    for (final h in await store.holdings(kind: BondMeta.kind))
      if (h.bond case final m?)
        BondView(h, m, today, goldPerGram: bondGoldPerGram(book, h.currency)),
  ];
});

/// What is coming up on a bond.
enum BondEventKind { coupon, maturity }

/// One coupon or maturity due soon, for the Upcoming list.
class BondUpcoming {
  const BondUpcoming({
    required this.kind,
    required this.refId,
    required this.title,
    required this.detail,
    required this.date,
    required this.amountMinor,
    required this.currency,
    required this.status,
  });
  final BondEventKind kind;

  /// The holding id (open it with [BondDetailScreen]).
  final String refId;
  final String title, detail, currency;
  final CalDate date;
  final int amountMinor;
  final DueStatus status;
}

String _money(String currency, int minor) {
  final whole = (minor / 100).round().toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return '$currency $whole';
}

/// Coupons and maturities from [today] up to [days] days ahead, soonest
/// first. A maturity pays back face value x units (the last coupon is
/// listed on its own).
List<BondUpcoming> bondUpcoming(
  Iterable<BondView> bonds,
  CalDate today, {
  int days = 30,
}) {
  final end = today.addDays(days);
  final out = <BondUpcoming>[];
  for (final b in bonds) {
    final m = b.meta;
    for (final d in couponDates(m, from: today)) {
      if (d < today || d > end) continue;
      final amount = couponOnMinor(m, d);
      if (amount <= 0) continue;
      out.add(
        BondUpcoming(
          kind: BondEventKind.coupon,
          refId: b.id,
          title: b.name,
          detail: 'Coupon of ${_money(b.currency, amount)}',
          date: d,
          amountMinor: amount,
          currency: b.currency,
          status: dueStatus(d, today, soonDays: 7),
        ),
      );
    }
    final mat = m.maturesOn;
    if (mat >= today && mat <= end) {
      final back = (m.faceValueMinor * m.units).round();
      out.add(
        BondUpcoming(
          kind: BondEventKind.maturity,
          refId: b.id,
          title: b.name,
          detail: 'Matures, ${_money(b.currency, back)} paid back',
          date: mat,
          amountMinor: back,
          currency: b.currency,
          status: dueStatus(mat, today, soonDays: 7),
        ),
      );
    }
  }
  out.sort((a, b) => a.date.compareTo(b.date));
  return out;
}

/// Coupons and maturities in the next 30 days.
final bondUpcomingProvider = FutureProvider<List<BondUpcoming>>((ref) async {
  final bonds = await ref.watch(bondsProvider.future);
  return bondUpcoming(bonds, toDubaiDate(AppClock.now()));
});

/// The notification id of a bond's maturity reminder.
int bondReminderId(String holdingId) =>
    notificationIdFor('bond-maturity:$holdingId');

/// Saves and deletes bonds and keeps their maturity reminders in step.
class BondService {
  BondService({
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

  /// Saves [meta] as a bond named [name] in [currency], with today's value
  /// written into the holding's value (what net worth falls back to).
  Future<ManualHolding> save({
    String id = '',
    required String name,
    required String currency,
    required BondMeta meta,
    bool remindMaturity = true,
    double? goldPerGram,
    String owner = 'me',
    bool isPrivate = false,
  }) async {
    final saved = await write(
      id: id,
      name: name,
      currency: currency,
      meta: meta,
      remindMaturity: remindMaturity,
      goldPerGram: goldPerGram,
      owner: owner,
      isPrivate: isPrivate,
    );
    await remind(saved);
    return saved;
  }

  /// Writes the bond row only, with no reminder: for a batch saved in one
  /// transaction ([HoldingStore.transaction]), whose reminders are set with
  /// [remind] once it has committed (#605).
  Future<ManualHolding> write({
    String id = '',
    required String name,
    required String currency,
    required BondMeta meta,
    bool remindMaturity = true,
    double? goldPerGram,
    String owner = 'me',
    bool isPrivate = false,
  }) {
    final today = toDubaiDate(_clock());
    return store.saveHolding(
      ManualHolding(
        id: id,
        kind: BondMeta.kind,
        name: name.trim(),
        currency: currency,
        valueMinor: bondValueMinor(meta, today, gold24PerGram: goldPerGram),
        meta: {...meta.toJson(), bondRemindKey: remindMaturity},
        owner: owner,
        isPrivate: isPrivate,
      ),
    );
  }

  /// Sets the maturity reminder of a saved bond (or takes it off).
  Future<void> remind(ManualHolding h, {bool mark = true}) async {
    final m = h.bond;
    if (m == null) return;
    if (mark) await ledger.mark(bondLedgerGroup, h.id, LedgerMark.scheduled);
    await _schedule(h.id, h.name, m, h.meta[bondRemindKey] != false);
  }

  /// Marks the delete, cancels the reminder, then deletes the row (#600):
  /// killed anywhere in between, the next app start finishes the delete and
  /// leaves no reminder behind ([rescheduleReminders]).
  Future<void> delete(String id) async {
    await ledger.mark(bondLedgerGroup, id, LedgerMark.deleting);
    await reminders.cancel(bondReminderId(id));
    await store.deleteHolding(id);
    await ledger.drop(bondLedgerGroup, id);
  }

  Future<void> _schedule(
    String id,
    String name,
    BondMeta meta,
    bool remind,
  ) async {
    final nid = bondReminderId(id);
    await reminders.cancel(nid);
    if (!remind) return;
    final at = reminderTime(meta.maturesOn, bondReminderDays, _clock());
    if (at == null) return;
    await reminders.schedule(
      id: nid,
      title: '$name matures in a week',
      body: 'It is paid back on ${_dateText(meta.maturesOn)}.',
      at: at,
    );
  }

  /// Re-registers every maturity reminder (after a reboot or a restore).
  /// First clears the reminders of bonds that are gone and finishes a
  /// delete that was cut off ([sweepReminderLedger]).
  Future<void> rescheduleReminders() async {
    final rows = await store.holdings(kind: BondMeta.kind);
    final live = await sweepReminderLedger(
      ledger: ledger,
      group: bondLedgerGroup,
      live: {for (final h in rows) h.id},
      cancel: (id) => reminders.cancel(bondReminderId(id)),
      finishDelete: store.deleteHolding,
    );
    for (final h in rows) {
      if (live.contains(h.id)) await remind(h, mark: false);
    }
  }

  Future<bool> requestReminderPermission() => reminders.requestPermission();
}

String _dateText(CalDate d) {
  const m = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${d.day} ${m[d.month - 1]} ${d.year}';
}

final bondServiceProvider = Provider<BondService>(
  (ref) => BondService(
    store: ref.watch(holdingStoreProvider),
    reminders: ref.watch(remindersProvider),
    ledger: ref.watch(reminderLedgerProvider),
  ),
);

/// Refreshes the bond list, Upcoming and net worth after a change.
void invalidateBonds(WidgetRef ref) {
  ref.invalidate(bondsProvider);
  ref.invalidate(bondUpcomingProvider);
  ref.invalidate(assetsProvider);
  ref.invalidate(netWorthProvider);
}
