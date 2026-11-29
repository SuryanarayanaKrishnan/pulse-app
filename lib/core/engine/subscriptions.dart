/// Subscriptions radar: one flat list of everything that bills you on a
/// schedule, with what deserves a look (price rise, trial that turned paid,
/// forgotten, renewing soon) and the renewal reminders to schedule.
///
/// Pure and deterministic, built on [detect]'s series. No I/O, no network.
library;

import 'dates.dart';
import 'recurring.dart';
import 'recurring_plan.dart' show RecChoice;
import 'types.dart' show stableSorted;
import 'valuation.dart' show reminderTime;

/// A first full charge at or below this share of the next one, or at or below
/// [trialMaxMinor], is a trial price (AED 1 or 3.67 trials, say).
const trialMaxMinor = 500;
const trialShare = 0.1;

/// How far back a new subscription still counts as new.
const newWithinDays = 60;

/// Renews within this many days: "renews soon".
const renewsSoonDays = 7;

enum SubFlag { priceRise, trialEnded, newSub, forgotten, renewsSoon }

/// A subscription merchant with fewer charges than [detect] needs to call it
/// a series: a first charge, or a trial followed by a full price.
class SubCandidate {
  const SubCandidate({
    required this.key,
    required this.merchant,
    required this.lastOn,
    required this.amountMinor,
    required this.nextOn,
    required this.cadence,
    required this.trialEnded,
    this.trialMinor,
  });
  final String key, merchant;
  final CalDate lastOn, nextOn;
  final int amountMinor;

  /// A guess: monthly unless two charges say otherwise.
  final String cadence;
  final bool trialEnded;

  /// What the trial cost, when [trialEnded].
  final int? trialMinor;
}

/// Known subscription merchants that have charged once or twice lately and
/// are not a detected series yet.
List<SubCandidate> detectCandidates(
  List<Charge> charges,
  CalDate today, {
  required Set<String> seriesKeys,
}) {
  final byKey = <String, List<Charge>>{};
  for (final c in charges) {
    if (c.amountMinor > 0 &&
        c.key.isNotEmpty &&
        !ignoredCategories.contains(c.categorySlug) &&
        isSubscriptionMerchant(c.key) &&
        !seriesKeys.contains(c.key)) {
      (byKey[c.key] ??= []).add(c);
    }
  }
  final out = <SubCandidate>[];
  for (final MapEntry(:key, value: items) in byKey.entries) {
    final sorted = stableSorted(
      items,
      (a, b) => a.postedOn.compareTo(b.postedOn),
    );
    // One occurrence per day.
    final days = <Charge>[];
    for (final c in sorted) {
      if (days.isNotEmpty && days.last.postedOn == c.postedOn) {
        final p = days.removeLast();
        days.add(
          Charge(
            c.postedOn,
            p.amountMinor + c.amountMinor,
            c.merchant,
            key,
            c.categorySlug,
          ),
        );
      } else {
        days.add(c);
      }
    }
    if (days.length > 2) continue;
    final last = days.last;
    if (today.daysSince(last.postedOn) > newWithinDays) continue;
    var trial = false;
    int? trialMinor;
    var cadence = 'monthly';
    if (days.length == 2) {
      final first = days.first;
      final gap = last.postedOn.daysSince(first.postedOn);
      final isTrial =
          first.amountMinor <= trialMaxMinor ||
          first.amountMinor <= last.amountMinor * trialShare;
      if (isTrial && first.amountMinor < last.amountMinor && gap <= 45) {
        trial = true;
        trialMinor = first.amountMinor;
      } else if (gap >= 20 && gap <= 40) {
        // Two ordinary monthly charges.
      } else if (gap >= 350 && gap <= 380) {
        cadence = 'yearly';
      } else {
        continue;
      }
    }
    final next = advance(last.postedOn, cadence, last.postedOn.day);
    out.add(
      SubCandidate(
        key: key,
        merchant: last.merchant,
        lastOn: last.postedOn,
        amountMinor: last.amountMinor,
        nextOn: next,
        cadence: cadence,
        trialEnded: trial,
        trialMinor: trialMinor,
      ),
    );
  }
  return stableSorted(out, (a, b) {
    final c = a.nextOn.compareTo(b.nextOn);
    return c != 0 ? c : a.merchant.compareTo(b.merchant);
  });
}

/// One row of the flat list.
class SubItem {
  const SubItem({
    required this.key,
    required this.merchant,
    required this.cadence,
    required this.amountMinor,
    required this.nextOn,
    required this.flags,
    required this.confirmed,
    this.series,
    this.candidate,
  });
  final String key, merchant, cadence;
  final int amountMinor;
  final CalDate nextOn;
  final List<SubFlag> flags;
  final bool confirmed;
  final Series? series;
  final SubCandidate? candidate;

  bool get needsLook => flags.any(
    (f) =>
        f == SubFlag.priceRise ||
        f == SubFlag.trialEnded ||
        f == SubFlag.forgotten,
  );

  int get monthlyMinor => monthlyCostMinor(
    series ??
        Series(
          key: key,
          merchant: merchant,
          cadence: cadence,
          intervalDays: 30,
          amountKind: 'fixed',
          typicalAmountMinor: amountMinor,
          lastAmountMinor: amountMinor,
          lastChargeOn: nextOn,
          nextExpectedOn: nextOn,
          occurrences: 1,
          firstChargeOn: nextOn,
          categorySlug: null,
          isSubscription: true,
          status: 'active',
          anchorDay: nextOn.day,
        ),
  );
}

class SubRadar {
  const SubRadar(this.items);
  final List<SubItem> items;

  /// Rows that deserve a look first.
  List<SubItem> get attention => [
    for (final i in items)
      if (i.needsLook) i,
  ];
  int get monthlyMinor => items.fold(0, (a, i) => a + i.monthlyMinor);
  int get yearlyMinor => monthlyMinor * 12;
}

/// The flat list: detected subscriptions (known merchants, or ones the user
/// confirmed) plus new ones, not hidden, not stopped. Items needing a look
/// come first, then by next renewal.
SubRadar buildRadar({
  required List<Series> series,
  required List<SubCandidate> candidates,
  required CalDate today,
  Map<String, RecChoice> choices = const {},
}) {
  final items = <SubItem>[];
  for (final s in series) {
    final choice = choices[s.key];
    if (choice == RecChoice.ignored || s.status == 'lapsed') continue;
    final confirmed = choice == RecChoice.confirmed;
    if (!s.isSubscription && !confirmed) continue;
    final flags = <SubFlag>[
      if (s.priceIncrease != null) SubFlag.priceRise,
      if (forgotten(s, reviewed: choice != null)) SubFlag.forgotten,
      if (s.nextExpectedOn >= today &&
          s.nextExpectedOn.daysSince(today) <= renewsSoonDays)
        SubFlag.renewsSoon,
    ];
    items.add(
      SubItem(
        key: s.key,
        merchant: s.merchant,
        cadence: s.cadence,
        amountMinor: s.typicalAmountMinor,
        nextOn: s.nextExpectedOn,
        flags: flags,
        confirmed: confirmed,
        series: s,
      ),
    );
  }
  for (final c in candidates) {
    final choice = choices[c.key];
    if (choice == RecChoice.ignored) continue;
    final flags = <SubFlag>[
      if (c.trialEnded) SubFlag.trialEnded else SubFlag.newSub,
      if (c.nextOn >= today && c.nextOn.daysSince(today) <= renewsSoonDays)
        SubFlag.renewsSoon,
    ];
    items.add(
      SubItem(
        key: c.key,
        merchant: c.merchant,
        cadence: c.cadence,
        amountMinor: c.amountMinor,
        nextOn: c.nextOn,
        flags: flags,
        confirmed: choice == RecChoice.confirmed,
        candidate: c,
      ),
    );
  }
  return SubRadar(
    stableSorted(items, (a, b) {
      if (a.needsLook != b.needsLook) return a.needsLook ? -1 : 1;
      final c = a.nextOn.compareTo(b.nextOn);
      return c != 0 ? c : a.merchant.compareTo(b.merchant);
    }),
  );
}

/// A renewal reminder to schedule on the phone.
class RenewalReminder {
  const RenewalReminder(this.key, this.title, this.body, this.at);
  final String key, title, body;
  final DateTime at;
}

int _leadDays(SubItem i) => switch (i.cadence) {
  'weekly' || 'fortnightly' => 0,
  'monthly' => 2,
  'quarterly' => 5,
  _ => 7,
};

String _when(int days) => switch (days) {
  0 => 'today',
  1 => 'tomorrow',
  _ => 'in $days days',
};

/// One reminder per renewal still ahead, at 9:00 a few days before (a week for
/// yearly plans). Weekly and fortnightly plans are not worth a nudge. When
/// the lead time has passed but the renewal has not, the reminder moves to
/// the day itself.
List<RenewalReminder> renewalReminders(
  SubRadar radar, {
  required CalDate today,
  required DateTime now,
  String currency = 'AED',
}) {
  final out = <RenewalReminder>[];
  for (final i in radar.items) {
    if (i.cadence == 'weekly' || i.cadence == 'fortnightly') continue;
    if (i.nextOn < today) continue;
    final lead = i.flags.contains(SubFlag.trialEnded) ? 2 : _leadDays(i);
    var at = reminderTime(i.nextOn, lead, now);
    var days = lead;
    if (at == null) {
      at = reminderTime(i.nextOn, 0, now);
      days = 0;
    }
    if (at == null) continue;
    final amount =
        '$currency ${(i.amountMinor / 100).toStringAsFixed(i.amountMinor % 100 == 0 ? 0 : 2)}';
    final rise = i.flags.contains(SubFlag.priceRise)
        ? ' The price went up.'
        : '';
    out.add(
      RenewalReminder(
        i.key,
        '${i.merchant} renews ${_when(days)}',
        '$amount. Cancel before then if you no longer use it.$rise',
        at,
      ),
    );
  }
  return out;
}
