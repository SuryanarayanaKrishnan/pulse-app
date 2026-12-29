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
import '../utils/money.dart';

/// A first full charge at or below this share of the next one, or at or below
/// [trialMaxMinor], is a trial price (AED 1 or 3.67 trials, say).
const trialMaxMinor = 500;
const trialShare = 0.1;

/// How far back a new subscription still counts as new.
const newWithinDays = 60;

/// Renews within this many days: "renews soon".
const renewsSoonDays = 7;

enum SubFlag {
  priceRise,
  trialEnded,
  newSub,
  forgotten,
  renewsSoon,

  /// Another subscription does the same job ([overlapGroups]).
  overlap,

  /// The next renewal will charge a different amount from the last one
  /// (a renewal email says so, or the last two charges differ).
  priceChange,
}

/// A renewal amount this far from the last one (and at least
/// [priceChangeMinMinor]) is a price change, not a currency wobble.
const priceChangeMinPct = 3.0;
const priceChangeMinMinor = 100;

/// True when [now] differs from [was] enough to tell the person.
bool priceChanged(int was, int now) {
  if (was <= 0 || now <= 0) return false;
  final d = (now - was).abs();
  return d >= priceChangeMinMinor && d / was * 100 >= priceChangeMinPct;
}

/// Services that do the same job: most people keep one of each. Each
/// service is a list of names it bills under (ChatGPT also bills as
/// OpenAI), matched against merchant keys like [subscriptionMerchants].
/// Video is left out on purpose: two or three streaming services is a
/// common, happy choice.
const overlapGroups = <String, List<List<String>>>{
  'music': [
    ['spotify'],
    ['anghami'],
    ['apple music'],
    ['youtube music'],
    ['deezer'],
  ],
  'cloud storage': [
    ['icloud'],
    ['google one'],
    ['dropbox'],
    ['onedrive'],
  ],
  'food delivery': [
    ['talabat pro'],
    ['deliveroo plus'],
    ['careem plus'],
    ['noon one'],
  ],
  'AI chat': [
    ['chatgpt', 'openai'],
    ['claude', 'anthropic'],
    ['perplexity'],
    ['copilot pro'],
  ],
};

/// The [overlapGroups] (group, service) [seriesKey] belongs to, or null.
/// The service is its first billing name.
(String, String)? overlapServiceOf(String seriesKey) {
  final k = subMerchantKey(seriesKey);
  for (final MapEntry(:key, :value) in overlapGroups.entries) {
    for (final names in value) {
      if (names.any(k.contains)) return (key, names.first);
    }
  }
  return null;
}

/// The [overlapGroups] name for [seriesKey], or null.
String? overlapGroupOf(String seriesKey) => overlapServiceOf(seriesKey)?.$1;

/// A stable id for a pair the watch flagged ("Keep both" remembers it):
/// [kind] and the two names, sorted.
String pairId(String kind, String a, String b) {
  final ks = [a, b]..sort();
  return '$kind:${ks.join('|')}';
}

/// The id of an overlap between two services ([overlapGroups]), by merchant
/// so it outlives a series key that gains a price tier.
String overlapId(String keyA, String keyB) =>
    pairId('overlap', subMerchantKey(keyA), subMerchantKey(keyB));

/// The merchant part of a series key (`netflix#55` is `netflix`).
String subMerchantKey(String seriesKey) => seriesKey.split('#').first;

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
    this.previousMinor,
  });
  final String key, merchant;
  final CalDate lastOn, nextOn;
  final int amountMinor;

  /// A guess: monthly unless two charges say otherwise.
  final String cadence;
  final bool trialEnded;

  /// What the trial cost, when [trialEnded].
  final int? trialMinor;

  /// The charge before the last one, when the two differ
  /// ([priceChanged]) and it was not a trial.
  final int? previousMinor;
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
    int? trialMinor, previousMinor;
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
      if (!trial && priceChanged(first.amountMinor, last.amountMinor)) {
        previousMinor = first.amountMinor;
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
        previousMinor: previousMinor,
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
    this.overlapWith,
    this.priceWasMinor,
  });
  final String key, merchant, cadence;
  final int amountMinor;
  final CalDate nextOn;
  final List<SubFlag> flags;
  final bool confirmed;
  final Series? series;
  final SubCandidate? candidate;

  /// With [SubFlag.overlap]: the other one ("Spotify").
  final String? overlapWith;

  /// With [SubFlag.priceChange]: what it charged last time ([amountMinor]
  /// is what the next renewal charges).
  final int? priceWasMinor;

  bool get needsLook => flags.any(
    (f) =>
        f == SubFlag.priceRise ||
        f == SubFlag.trialEnded ||
        f == SubFlag.forgotten ||
        f == SubFlag.overlap ||
        f == SubFlag.priceChange,
  );

  /// A copy with some fields changed.
  SubItem copyWith({
    int? amountMinor,
    CalDate? nextOn,
    List<SubFlag>? flags,
    String? overlapWith,
    int? priceWasMinor,
  }) => SubItem(
    key: key,
    merchant: merchant,
    cadence: cadence,
    amountMinor: amountMinor ?? this.amountMinor,
    nextOn: nextOn ?? this.nextOn,
    flags: flags ?? this.flags,
    confirmed: confirmed,
    series: series,
    candidate: candidate,
    overlapWith: overlapWith ?? this.overlapWith,
    priceWasMinor: priceWasMinor ?? this.priceWasMinor,
  );

  SubItem _withOverlap(String other) =>
      copyWith(flags: [...flags, SubFlag.overlap], overlapWith: other);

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
  Set<String> dismissed = const {},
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
      if (c.previousMinor != null) SubFlag.priceChange,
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
        priceWasMinor: c.previousMinor,
      ),
    );
  }
  return SubRadar(
    stableSorted(_overlaps(items, dismissed), (a, b) {
      if (a.needsLook != b.needsLook) return a.needsLook ? -1 : 1;
      final c = a.nextOn.compareTo(b.nextOn);
      return c != 0 ? c : a.merchant.compareTo(b.merchant);
    }),
  );
}

/// True when [a] and [b] are two different services that do the same job
/// ([overlapGroups]) and the person has not confirmed both.
bool overlapping(SubItem a, SubItem b) {
  if (a.confirmed && b.confirmed) return false;
  final sa = overlapServiceOf(a.key), sb = overlapServiceOf(b.key);
  return sa != null && sb != null && sa.$1 == sb.$1 && sa.$2 != sb.$2;
}

/// [items] with [SubFlag.overlap] on each one that another service in the
/// same [overlapGroups] group does the job of (Spotify and Anghami). A pair
/// the user confirmed both of ("Yes, this is recurring"), or said "Keep
/// both" to ([dismissed] holds its [overlapId]), is their answer, and is
/// left alone.
List<SubItem> _overlaps(List<SubItem> items, Set<String> dismissed) {
  final other = <int, String>{};
  for (var i = 0; i < items.length; i++) {
    for (var j = i + 1; j < items.length; j++) {
      final a = items[i], b = items[j];
      if (!overlapping(a, b)) continue;
      if (dismissed.contains(overlapId(a.key, b.key))) continue;
      other.putIfAbsent(i, () => b.merchant);
      other.putIfAbsent(j, () => a.merchant);
    }
  }
  return [
    for (var i = 0; i < items.length; i++)
      if (other[i] case final o?) items[i]._withOverlap(o) else items[i],
  ];
}

/// A renewal reminder to schedule on the phone.
class RenewalReminder {
  const RenewalReminder(this.key, this.title, this.body, this.at);
  final String key, title, body;
  final DateTime at;
}

/// How many days before a renewal the heads-up comes: three by default, a
/// week for plans billed twice a year or less often. Weekly and fortnightly
/// plans get none (null): a nudge every week is noise.
int? headsUpDays(String cadence) {
  final every = customEveryDays(cadence);
  if (every != null) return every < 28 ? null : (every >= 180 ? 7 : 3);
  return switch (cadence) {
    'weekly' || 'fortnightly' => null,
    'monthly' || 'quarterly' => 3,
    _ => 7,
  };
}

String _when(int days) => switch (days) {
  0 => 'today',
  1 => 'tomorrow',
  _ => 'in $days days',
};

/// "AED 22", "AED 22.50"; rupees read the way the app shows them,
/// "₹649", "₹1,299" (#583).
String _aed(int minor, String currency) => currency.toUpperCase() == 'INR'
    ? Money.fmt(minor / 100, currency, decimals: minor % 100 != 0)
    : '$currency ${(minor / 100).toStringAsFixed(minor % 100 == 0 ? 0 : 2)}';

/// One reminder per renewal still ahead, at 9:00 [headsUpDays] before.
/// When the lead time has passed but the renewal has not, the reminder moves
/// to the day itself. The body says what it costs and, when [cardOf] knows
/// it, the card it will hit ("AED 22 on FAB Cashback ••4421").
List<RenewalReminder> renewalReminders(
  SubRadar radar, {
  required CalDate today,
  required DateTime now,
  String currency = 'AED',
  String? Function(SubItem item)? cardOf,
}) {
  final out = <RenewalReminder>[];
  for (final i in radar.items) {
    final lead = headsUpDays(i.cadence);
    if (lead == null) continue;
    if (i.nextOn < today) continue;
    var at = reminderTime(i.nextOn, lead, now);
    var days = lead;
    if (at == null) {
      at = reminderTime(i.nextOn, 0, now);
      days = 0;
    }
    if (at == null) continue;
    final card = cardOf?.call(i);
    final cost = i.amountMinor > 0 ? _aed(i.amountMinor, currency) : null;
    final charge = switch ((cost, card)) {
      (final c?, final k?) => '$c on $k.',
      (final c?, null) => '$c.',
      (null, final k?) => 'On $k.',
      (null, null) => '',
    };
    final was = i.priceWasMinor;
    final change = i.flags.contains(SubFlag.priceChange) && was != null
        ? ' Last time it was ${_aed(was, currency)}.'
        : i.flags.contains(SubFlag.priceRise)
        ? ' The price went up.'
        : '';
    out.add(
      RenewalReminder(
        i.key,
        '${i.merchant} renews ${_when(days)}',
        '$charge$change Cancel before then if you no longer use it.'.trim(),
        at,
      ),
    );
  }
  return out;
}

/// The subscriptions renewing from [today] to [withinDays] ahead, soonest
/// first: the "Upcoming renewals" section. Weekly and fortnightly plans are
/// left out, like their reminders.
List<SubItem> upcomingRenewals(
  SubRadar radar, {
  required CalDate today,
  int withinDays = 14,
}) => stableSorted(
  [
    for (final i in radar.items)
      if (headsUpDays(i.cadence) != null &&
          i.nextOn >= today &&
          i.nextOn.daysSince(today) <= withinDays)
        i,
  ],
  (a, b) {
    final c = a.nextOn.compareTo(b.nextOn);
    return c != 0 ? c : a.merchant.compareTo(b.merchant);
  },
);
