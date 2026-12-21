/// Recurring payment / subscription detection. Pure and deterministic.
///
/// A series is a merchant with at least [minOccurrences] debits whose gaps fit
/// one cadence (weekly, fortnightly, monthly, quarterly, half-yearly, yearly).
/// A subscription the user adds or edits by hand may also run on a custom
/// cadence, `custom:<days>` (see [customCadence]). Amounts are
/// *fixed* when every charge is within 5% of the median (subscriptions, rent)
/// and *variable* otherwise (utilities, phone bills). Port of
/// `app/services/recurring.py`.
library;

import 'dart:math' as math;

import 'dates.dart';
import 'rewards.dart' show daysInMonth;
import 'types.dart';

const minOccurrences = 3;
const minOccurrencesYearly = 2;
const fixedTolerance = 0.05;
const priceIncreaseMinPct = 3.0;
const priceIncreaseMinMinor = 100;
const forgottenAfterCharges = 4;
const ignoredCategories = {
  'transfer',
  'cc_payment',
  'salary',
  'other_income',
  'fees',
  'savings',
};

const _cadences = <(String, int, int)>[
  ('weekly', 7, 2),
  ('fortnightly', 14, 3),
  ('monthly', 30, 4),
  ('quarterly', 91, 7),
  ('half_yearly', 182, 9),
  ('yearly', 365, 12),
];

/// Every [days] days: a cadence the user picked by hand.
String customCadence(int days) => 'custom:$days';

/// The days of a [customCadence], else null.
int? customEveryDays(String cadence) {
  if (!cadence.startsWith('custom:')) return null;
  final n = int.tryParse(cadence.substring(7));
  return n == null || n < 1 ? null : n;
}

/// Roughly how many days apart charges are at [cadence].
int nominalDays(String cadence) =>
    customEveryDays(cadence) ??
    switch (cadence) {
      'weekly' => 7,
      'fortnightly' => 14,
      'monthly' => 30,
      'quarterly' => 91,
      'half_yearly' => 182,
      _ => 365,
    };

/// How many charges a year [cadence] makes.
double perYear(String cadence) => switch (customEveryDays(cadence)) {
  final n? => 365 / n,
  null => switch (cadence) {
    'weekly' => 52,
    'fortnightly' => 26,
    'monthly' => 12,
    'quarterly' => 4,
    'half_yearly' => 2,
    _ => 1,
  },
};

/// Merchants (lower-case substring of the normalised name) that are
/// subscriptions by nature.
const subscriptionMerchants = [
  'netflix',
  'spotify',
  'anghami',
  'shahid',
  'osn',
  'disney',
  'apple.com/bill',
  'apple music',
  'icloud',
  'google one',
  'google play',
  'youtube',
  'amazon prime',
  'prime video',
  'adobe',
  'microsoft',
  'chatgpt',
  'openai',
  'claude',
  // Bank text "CLAUDE.AI" is shown as "Anthropic" (merchant overlay), so
  // the key no longer holds "claude" (#494).
  'anthropic',
  'notion',
  'perplexity',
  'dropbox',
  'canva',
  'linkedin',
  'gym',
  'fitness',
  'talabat pro',
  'deliveroo plus',
  'noon one',
  'careem plus',
  'starzplay',
  'tod',
  'playstation',
  'xbox',
  'nintendo',
];

class Charge {
  const Charge(
    this.postedOn,
    this.amountMinor,
    this.merchant,
    this.key, [
    this.categorySlug,
  ]);
  final CalDate postedOn;
  final int amountMinor;

  /// Display name.
  final String merchant;

  /// Normalised grouping key.
  final String key;
  final String? categorySlug;
}

class PriceIncrease {
  const PriceIncrease(
    this.fromMinor,
    this.toMinor,
    this.increaseMinor,
    this.pct,
  );
  final int fromMinor, toMinor, increaseMinor;
  final double pct;
}

class Series {
  Series({
    required this.key,
    required this.merchant,
    required this.cadence,
    required this.intervalDays,
    required this.amountKind,
    required this.typicalAmountMinor,
    required this.lastAmountMinor,
    required this.lastChargeOn,
    required this.nextExpectedOn,
    required this.occurrences,
    required this.firstChargeOn,
    required this.categorySlug,
    required this.isSubscription,
    required this.status,
    required this.anchorDay,
    this.manual = false,
    this.edited = false,
    this.stopped = false,
    this.pausedUntil,
    this.accountId,
  });
  final String key, merchant, cadence;
  final int intervalDays;

  /// `fixed` or `variable`.
  String amountKind;
  int typicalAmountMinor;
  final int lastAmountMinor;
  final CalDate lastChargeOn;
  final CalDate nextExpectedOn;
  final int occurrences;
  final CalDate firstChargeOn;
  final String? categorySlug;
  final bool isSubscription;

  /// `active`, `due` or `lapsed`.
  final String status;
  final int anchorDay;
  PriceIncrease? priceIncrease;
  final List<String> flags = [];

  /// Added by hand (not found in the ledger).
  final bool manual;

  /// Found in the ledger, then changed by the user (name, price, cadence,
  /// next date, card or category).
  final bool edited;

  /// The user said they stopped it, and no charge came after. It is kept out
  /// of every total, like a lapsed series ([status] is `lapsed`).
  final bool stopped;

  /// Paused (also [stopped]) until this day, when it starts again.
  final CalDate? pausedUntil;

  /// The card or account the user said it is billed to, else null (then the
  /// last charge says).
  final String? accountId;
}

CalDate addMonths(CalDate d, int months, [int? anchorDay]) {
  final idx = d.year * 12 + d.month - 1 + months;
  final year = idx ~/ 12, month = idx % 12 + 1;
  return CalDate(
    year,
    month,
    math.min(anchorDay ?? d.day, daysInMonth(year, month)),
  );
}

CalDate advance(CalDate d, String cadence, [int? anchorDay]) =>
    switch (customEveryDays(cadence)) {
      final n? => d.addDays(n),
      null => switch (cadence) {
        'weekly' => d.addDays(7),
        'fortnightly' => d.addDays(14),
        'monthly' => addMonths(d, 1, anchorDay),
        'quarterly' => addMonths(d, 3, anchorDay),
        'half_yearly' => addMonths(d, 6, anchorDay),
        _ => addMonths(d, 12, anchorDay),
      },
    };

(String, int)? _classify(List<int> gaps) {
  final med = median(gaps);
  for (final (name, nominal, tol) in _cadences) {
    if ((med - nominal).abs() <= tol) {
      final fit =
          gaps.where((g) => (g - nominal).abs() <= tol * 2).length /
          gaps.length;
      if (fit >= 0.7) return (name, nominal);
    }
  }
  return null;
}

bool isSubscriptionMerchant(String key) =>
    subscriptionMerchants.any(key.contains);

/// All recurring series in [charges] (debits only), next-expected first.
///
/// Charges are grouped by merchant first. A merchant whose charges do not fit
/// one cadence as a whole (two plans billed by the same biller, say) is split
/// into amount tiers and each tier is tried on its own; tier series carry the
/// merchant key plus `#<tier amount in whole units>`.
List<Series> detect(List<Charge> charges, CalDate today) {
  final groups = <String, List<Charge>>{};
  for (final c in charges) {
    if (c.amountMinor > 0 &&
        !ignoredCategories.contains(c.categorySlug) &&
        c.key.isNotEmpty) {
      groups.putIfAbsent(c.key, () => []).add(c);
    }
  }
  final out = <Series>[];
  for (final MapEntry(key: key, value: items) in groups.entries) {
    // Tiers first when the merchant clearly bills several fixed amounts
    // (their gaps would otherwise blur into one false cadence).
    final tiers = items.length >= minOccurrences * 2
        ? _amountTiers(items)
        : const <List<Charge>>[];
    final covered = tiers.fold(0, (a, t) => a + t.length);
    if (tiers.length >= 2 && covered >= items.length * 0.8) {
      final found = <Series>[];
      for (final tier in tiers) {
        final tierKey =
            '$key#${(median(tier.map((c) => c.amountMinor).toList()) / 100).round()}';
        final s = _detectGroup(tierKey, [
          for (final c in tier)
            Charge(
              c.postedOn,
              c.amountMinor,
              c.merchant,
              tierKey,
              c.categorySlug,
            ),
        ], today);
        if (s != null) found.add(s);
      }
      if (found.isNotEmpty) {
        out.addAll(found);
        continue;
      }
    }
    final whole = _detectGroup(key, items, today);
    if (whole != null) out.add(whole);
  }
  return stableSorted(out, (a, b) {
    final c = a.nextExpectedOn.compareTo(b.nextExpectedOn);
    return c != 0 ? c : a.merchant.compareTo(b.merchant);
  });
}

/// Charges of one merchant split into runs of similar amounts (each within
/// [fixedTolerance] of its tier's first member, tiers sorted by amount).
/// Tiers with fewer than [minOccurrences] charges are dropped.
List<List<Charge>> _amountTiers(List<Charge> items) {
  final sorted = stableSorted(
    items,
    (a, b) => a.amountMinor.compareTo(b.amountMinor),
  );
  final tiers = <List<Charge>>[];
  for (final c in sorted) {
    if (tiers.isNotEmpty &&
        (c.amountMinor - tiers.last.first.amountMinor) <=
            tiers.last.first.amountMinor * fixedTolerance) {
      tiers.last.add(c);
    } else {
      tiers.add([c]);
    }
  }
  return [
    for (final t in tiers)
      if (t.length >= minOccurrences) t,
  ];
}

Series? _detectGroup(String key, List<Charge> items0, CalDate today) {
  final items = stableSorted(
    items0,
    (a, b) => a.postedOn.compareTo(b.postedOn),
  );
  // Several charges on one day (split payments) count as one occurrence.
  final days = <Charge>[];
  for (final c in items) {
    if (days.isNotEmpty && days.last.postedOn == c.postedOn) {
      days[days.length - 1] = Charge(
        c.postedOn,
        days.last.amountMinor + c.amountMinor,
        c.merchant,
        key,
        c.categorySlug,
      );
    } else {
      days.add(c);
    }
  }
  if (days.length < minOccurrencesYearly) return null;
  final gaps = [
    for (var i = 1; i < days.length; i++)
      days[i].postedOn.daysSince(days[i - 1].postedOn),
  ];
  final found = _classify(gaps);
  if (found == null) return null;
  final (cadence, nominal) = found;
  if (days.length < minOccurrences && cadence != 'yearly') return null;
  final amounts = [for (final c in days) c.amountMinor];
  final med = median(amounts).truncate();
  final fixed = amounts.every((a) => (a - med).abs() <= med * fixedTolerance);
  final dayCounts = <int, int>{};
  for (final c in days) {
    dayCounts[c.postedOn.day] = (dayCounts[c.postedOn.day] ?? 0) + 1;
  }
  final anchor = dayCounts.keys.reduce((a, b) {
    final ca = dayCounts[a]!, cb = dayCounts[b]!;
    return (cb > ca || (cb == ca && b > a)) ? b : a;
  });
  final last = days.last;
  final nxt = advance(last.postedOn, cadence, anchor);
  final grace = math.max(3, nominal ~/ 6);
  final status = nxt >= today
      ? 'active'
      : (today.daysSince(nxt) <= grace ? 'due' : 'lapsed');
  final recent = amounts.length >= 3
      ? amounts.sublist(amounts.length - 3)
      : amounts;
  final series = Series(
    key: key,
    merchant: last.merchant,
    cadence: cadence,
    intervalDays: nominal,
    amountKind: fixed ? 'fixed' : 'variable',
    typicalAmountMinor: fixed ? med : median(recent).truncate(),
    lastAmountMinor: last.amountMinor,
    lastChargeOn: last.postedOn,
    nextExpectedOn: nxt,
    occurrences: days.length,
    firstChargeOn: days.first.postedOn,
    categorySlug: last.categorySlug,
    isSubscription: isSubscriptionMerchant(key),
    status: status,
    anchorDay: anchor,
  );
  _priceIncrease(series, amounts);
  return series;
}

/// A price step: at least two steady charges, then a trailing run of steady
/// charges at a higher level (one or more). Works right after the first new
/// charge and still after the new price has been charged a few times.
void _priceIncrease(Series s, List<int> amounts) {
  final now = amounts.last;
  var runStart = amounts.length - 1;
  while (runStart > 0 &&
      (amounts[runStart - 1] - now).abs() <= now * fixedTolerance) {
    runStart--;
  }
  final earlier = amounts.sublist(0, runStart);
  if (earlier.length < 2) return;
  final base = median(earlier).truncate();
  if (!earlier.every((a) => (a - base).abs() <= base * fixedTolerance)) return;
  final pct = base != 0 ? (now - base) / base * 100 : 0.0;
  if (now - base >= priceIncreaseMinMinor && pct >= priceIncreaseMinPct) {
    s.priceIncrease = PriceIncrease(base, now, now - base, roundTo(pct, 1));
    s.flags.add('price_increase');
    s.amountKind = 'fixed';
    s.typicalAmountMinor = now;
  }
}

/// A subscription that keeps charging and that the user never told us they
/// want.
bool forgotten(Series s, {required bool reviewed}) =>
    s.isSubscription &&
    !reviewed &&
    s.status != 'lapsed' &&
    s.occurrences >= forgottenAfterCharges &&
    const {'monthly', 'quarterly', 'half_yearly', 'yearly'}.contains(s.cadence);

/// Expected charge dates of an active/due series in [start, end] inclusive.
List<CalDate> occurrencesBetween(Series s, CalDate start, CalDate end) {
  if (s.status == 'lapsed') return const [];
  var d = s.nextExpectedOn;
  final out = <CalDate>[];
  if (d < start) {
    // Due but not yet seen: expected as soon as possible.
    out.add(start);
    d = advance(d, s.cadence, s.anchorDay);
  }
  while (d <= end) {
    if (d >= start) out.add(d);
    d = advance(d, s.cadence, s.anchorDay);
  }
  return out;
}

int monthlyCostMinor(Series s) {
  final factor = switch (s.cadence) {
    'weekly' => 52 / 12,
    'fortnightly' => 26 / 12,
    'monthly' => 1.0,
    'quarterly' => 1 / 3,
    'half_yearly' => 1 / 6,
    _ => perYear(s.cadence) / 12,
  };
  return roundHalfEven(s.typicalAmountMinor * factor);
}
