/// The user's word on recurring payments: subscriptions added by hand, and
/// edits to the ones Pulse found. Detection is a draft; what the user says
/// wins. Pure and deterministic: the same series, overrides and date give the
/// same list.
library;

import 'dates.dart';
import 'recurring.dart';
import 'typed_bills.dart';
import 'types.dart' show stableSorted;

/// One override, as stored on the phone. For a series Pulse found, [key] is
/// its series key; for one added by hand it is the merchant key of its name
/// (so the charges of that merchant count as its payments, and once Pulse
/// finds the series too, the two are one), or `manual:<id>` when that key is
/// taken. Null fields keep what was detected.
class RecOverride {
  const RecOverride({
    required this.key,
    this.manual = false,
    this.name,
    this.amountMinor,
    this.cadence,
    this.nextOn,
    this.accountId,
    this.categoryId,
    this.stoppedOn,
    this.pausedUntil,
  });

  final String key;

  /// Added by hand.
  final bool manual;
  final String? name;
  final int? amountMinor;

  /// A [detect] cadence, `half_yearly`, or a [customCadence].
  final String? cadence;

  /// The next charge date the user gave.
  final CalDate? nextOn;

  /// The card or account it is billed to ([PulseRepository] ids).
  final String? accountId;
  final String? categoryId;

  /// The day the user said they stopped it. A charge after that day means it
  /// is running again.
  final CalDate? stoppedOn;

  /// With [stoppedOn]: paused on that day, not stopped. It starts again on
  /// this day: left out of totals until then, then back with its next
  /// charge on this day. A charge between the two ends the pause early.
  final CalDate? pausedUntil;

  /// Paused rather than stopped.
  bool get paused => stoppedOn != null && pausedUntil != null;

  RecOverride copyWith({
    String? name,
    int? amountMinor,
    String? cadence,
    CalDate? nextOn,
    String? accountId,
    String? categoryId,
    CalDate? stoppedOn,
    CalDate? pausedUntil,
    bool clearStopped = false,
  }) => RecOverride(
    key: key,
    manual: manual,
    name: name ?? this.name,
    amountMinor: amountMinor ?? this.amountMinor,
    cadence: cadence ?? this.cadence,
    nextOn: nextOn ?? this.nextOn,
    accountId: accountId ?? this.accountId,
    categoryId: categoryId ?? this.categoryId,
    stoppedOn: clearStopped ? null : (stoppedOn ?? this.stoppedOn),
    // Stopping or resuming clears a pause; a new pause sets it again.
    pausedUntil: clearStopped ? null : (pausedUntil ?? this.pausedUntil),
  );
}

/// [detected] with the user's [overrides] applied, plus the subscriptions
/// added by hand, next-expected first (as [detect] sorts).
///
/// * An edited series takes the name, price, cadence, card and category the
///   user gave. A next date the user gave counts until a charge lands on or
///   after it; then the next one follows from that charge.
/// * A hand-added subscription with no series yet starts on the date given
///   and keeps renewing: its next date rolls forward past [today].
/// * A stopped one (and no charge since) is `lapsed` and [Series.stopped],
///   so it is left out of every total, list of upcoming bills and reminder.
/// * Rent, a loan or money sent home typed by hand gives way to the series
///   Pulse finds for it, so the bill is never listed twice (#724).
List<Series> applyOverrides(
  List<Series> detected,
  Iterable<RecOverride> overrides,
  CalDate today,
) {
  final byKey = {for (final o in overrides) o.key: o};
  final out = <Series>[];
  final used = <String>{};
  for (final s in detected) {
    final o = byKey[s.key];
    if (o == null) {
      out.add(s);
      continue;
    }
    used.add(s.key);
    out.add(_edited(s, o, today));
  }
  for (final o in byKey.values) {
    if (!o.manual || used.contains(o.key)) continue;
    final s = _manual(o, today);
    if (s == null) continue;
    final found = isTypedBill(s)
        ? typedBillSeries(s, out.where((x) => !x.manual))
        : null;
    if (found == null) {
      out.add(s);
      continue;
    }
    // Found but never sorted: what the user typed says what it is for.
    if (found.categorySlug != s.categorySlug) {
      out[out.indexOf(found)] = _filedAs(found, s.categorySlug);
    }
  }
  return stableSorted(out, (a, b) {
    final c = a.nextExpectedOn.compareTo(b.nextExpectedOn);
    return c != 0 ? c : a.merchant.compareTo(b.merchant);
  });
}

/// Rent, loans and money sent home typed by hand and still running, whether
/// or not Pulse has found the payments for them.
List<Series> typedBillsIn(Iterable<RecOverride> overrides, CalDate today) => [
  for (final o in overrides)
    if (o.manual)
      if (_manual(o, today) case final s?)
        if (isTypedBill(s) && s.status != 'lapsed') s,
];

/// [s] in another category, otherwise as it is.
Series _filedAs(Series s, String? categorySlug) =>
    Series(
        key: s.key,
        merchant: s.merchant,
        cadence: s.cadence,
        intervalDays: s.intervalDays,
        amountKind: s.amountKind,
        typicalAmountMinor: s.typicalAmountMinor,
        lastAmountMinor: s.lastAmountMinor,
        lastChargeOn: s.lastChargeOn,
        nextExpectedOn: s.nextExpectedOn,
        occurrences: s.occurrences,
        firstChargeOn: s.firstChargeOn,
        categorySlug: categorySlug,
        isSubscription: false,
        status: s.status,
        anchorDay: s.anchorDay,
        edited: s.edited,
        stopped: s.stopped,
        pausedUntil: s.pausedUntil,
        accountId: s.accountId,
      )
      ..priceIncrease = s.priceIncrease
      ..flags.addAll(s.flags);

String _status(CalDate next, String cadence, CalDate today) {
  if (next >= today) return 'active';
  final grace = nominalDays(cadence) ~/ 6;
  return today.daysSince(next) <= (grace < 3 ? 3 : grace) ? 'due' : 'lapsed';
}

Series _edited(Series s, RecOverride o, CalDate today) {
  final cadence = o.cadence ?? s.cadence;
  final anchor = o.nextOn?.day ?? s.anchorDay;
  final given = o.nextOn;
  var next = given != null && given > s.lastChargeOn
      ? given
      : (o.cadence == null && given == null
            ? s.nextExpectedOn
            : advance(s.lastChargeOn, cadence, anchor));
  final held = o.stoppedOn != null && s.lastChargeOn <= o.stoppedOn!;
  // A pause that has run its course: running again, next charge on the
  // day it starts again (or the one after, if that day has passed).
  final resumeOn = o.paused ? o.pausedUntil! : null;
  final pausedNow = held && resumeOn != null && today < resumeOn;
  final stopped = held && resumeOn == null;
  final resumed = held && resumeOn != null && !pausedNow;
  if (resumed) next = _rollForward(resumeOn, cadence, today);
  if (pausedNow) next = resumeOn;
  final changedTiming = o.cadence != null || given != null || resumed;
  final status = stopped || pausedNow
      ? 'lapsed'
      : (changedTiming ? _status(next, cadence, today) : s.status);
  final amount = o.amountMinor;
  return Series(
      key: s.key,
      merchant: o.name ?? s.merchant,
      cadence: cadence,
      intervalDays: nominalDays(cadence),
      amountKind: amount != null ? 'fixed' : s.amountKind,
      typicalAmountMinor: amount ?? s.typicalAmountMinor,
      lastAmountMinor: s.lastAmountMinor,
      lastChargeOn: s.lastChargeOn,
      nextExpectedOn: next,
      occurrences: s.occurrences,
      firstChargeOn: s.firstChargeOn,
      categorySlug: o.categoryId ?? s.categorySlug,
      // Added by hand as a subscription: listed with them, whether or not
      // the merchant is a known one. An edited bill stays a bill.
      isSubscription:
          s.isSubscription ||
          (o.manual && !typedBillCategories.contains(o.categoryId)),
      status: status,
      anchorDay: anchor,
      manual: o.manual,
      edited: !o.manual && _changesSomething(o),
      stopped: stopped || pausedNow,
      pausedUntil: pausedNow ? resumeOn : null,
      accountId: o.accountId,
    )
    // A price the user typed is the price: no "went up" hint against it.
    ..priceIncrease = amount != null ? null : s.priceIncrease
    ..flags.addAll(amount != null ? const [] : s.flags);
}

/// True when [o] changes more than "stopped".
bool _changesSomething(RecOverride o) =>
    o.name != null ||
    o.amountMinor != null ||
    o.cadence != null ||
    o.nextOn != null ||
    o.accountId != null ||
    o.categoryId != null;

Series? _manual(RecOverride o, CalDate today) {
  final start = o.nextOn;
  final amount = o.amountMinor;
  final name = o.name;
  if (start == null || amount == null || name == null) return null;
  final cadence = o.cadence ?? 'monthly';
  final anchor = start.day;
  final resumeOn = o.paused ? o.pausedUntil! : null;
  final pausedNow = resumeOn != null && today < resumeOn;
  var next = _rollForward(
    resumeOn != null && resumeOn > start ? resumeOn : start,
    cadence,
    today,
  );
  if (pausedNow) next = resumeOn;
  final stopped = o.stoppedOn != null && resumeOn == null;
  return Series(
    key: o.key,
    merchant: name,
    cadence: cadence,
    intervalDays: nominalDays(cadence),
    amountKind: 'fixed',
    typicalAmountMinor: amount,
    lastAmountMinor: amount,
    lastChargeOn: start,
    nextExpectedOn: next,
    occurrences: 0,
    firstChargeOn: start,
    categorySlug: o.categoryId,
    // Rent, a loan or money sent home is a bill, not a subscription.
    isSubscription: !typedBillCategories.contains(o.categoryId),
    status: stopped || pausedNow ? 'lapsed' : 'active',
    anchorDay: anchor,
    manual: true,
    stopped: stopped || pausedNow,
    pausedUntil: pausedNow ? resumeOn : null,
    accountId: o.accountId,
  );
}

/// The key a subscription added by hand is kept under: the merchant key of
/// its name when free, so its charges and a later detected series join it.
String manualKey(String? merchantKeyOfName, Set<String> taken, String id) {
  final k = merchantKeyOfName;
  if (k != null && k.isNotEmpty && !taken.contains(k)) return k;
  return 'manual:$id';
}

/// [from], moved on by [cadence] until it is today or later.
/// The first charge day on or after [today], counting from [from] on
/// [from]'s own day of the month: after a pause the bill restarts that day.
CalDate _rollForward(CalDate from, String cadence, CalDate today) {
  final anchor = from.day;
  var next = from;
  var guard = 0;
  while (next < today && guard++ < 2000) {
    next = advance(next, cadence, anchor);
  }
  return next;
}
