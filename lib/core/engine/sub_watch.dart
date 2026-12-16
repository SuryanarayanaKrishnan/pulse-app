/// Subscription watch (#285): the same service paid twice, and two services
/// that do the same job, each as one calm card ("You pay for both Spotify
/// and Anghami") with what the pair costs a year. The person decides: a
/// card is dismissed with "Keep both", and nothing is ever cancelled.
///
/// Pure and deterministic, built on the [SubRadar] and the charges with the
/// card each was paid from. No I/O, no network.
library;

import 'dart:math' as math;

import 'dates.dart';
import 'recurring.dart';
import 'subscriptions.dart';
import 'types.dart' show median, stableSorted;

/// Billers that sell many different things under one name (Apple's bill
/// carries iCloud and Apple Music; a games store, many games). Two plans
/// from one of them are not the same service twice.
const umbrellaBillers = [
  'apple.com',
  'google play',
  'microsoft',
  'paypal',
  'playstation',
  'xbox',
  'nintendo',
  'amazon.',
];

bool _umbrella(String key) {
  final k = subMerchantKey(key);
  return umbrellaBillers.any(k.contains);
}

/// How far back the two-cards check looks, and how recent each card's last
/// charge must be for both to still be running.
const watchLookbackDays = 100;
const watchActiveDays = 45;

/// Two charges on two cards at least this far apart are two payments, not
/// one payment that a bank text and an email both reported.
const watchSpacingDays = 5;

/// A charge with the card or account it was paid from.
class CardCharge {
  const CardCharge(
    this.postedOn,
    this.amountMinor,
    this.merchant,
    this.key,
    this.cardId,
  );
  final CalDate postedOn;
  final int amountMinor;
  final String merchant, key, cardId;
}

enum WatchKind {
  /// Two services that do the same job (two music plans).
  overlap,

  /// One service on two plans (monthly and yearly, or two tiers).
  twoPlans,

  /// One service paid from two cards, month after month.
  twoCards,
}

class SubWatch {
  const SubWatch({
    required this.id,
    required this.kind,
    required this.names,
    required this.keys,
    required this.yearlyMinor,
    this.group,
    this.cadences = const [],
    this.amountsMinor = const [],
    this.cardIds = const [],
  });

  /// Stable: "Keep both" stores it.
  final String id;
  final WatchKind kind;

  /// The two display names (the same name twice for one service).
  final List<String> names;

  /// The [SubItem] keys involved, when the list has them.
  final List<String> keys;

  /// What the pair costs a year together.
  final int yearlyMinor;

  /// With [WatchKind.overlap]: the [overlapGroups] name ("music").
  final String? group;

  /// With [WatchKind.twoPlans]: each plan's cadence and amount.
  final List<String> cadences;
  final List<int> amountsMinor;

  /// With [WatchKind.twoCards]: the two cards.
  final List<String> cardIds;

  /// "You pay for both Spotify and Anghami".
  String get title => switch (kind) {
    WatchKind.overlap => 'You pay for both ${names[0]} and ${names[1]}',
    WatchKind.twoPlans => 'You pay for ${names[0]} twice',
    WatchKind.twoCards => 'You pay for ${names[0]} on two cards',
  };
}

int _yearly(SubItem i) => i.monthlyMinor * 12;

/// Every pair worth a calm look, the dearest first. [dismissed] holds the
/// ids the person said "Keep both" to; [ignoredKeys] the merchant keys they
/// hid ("Not a subscription").
List<SubWatch> subWatches({
  required SubRadar radar,
  required List<CardCharge> charges,
  required CalDate today,
  Set<String> dismissed = const {},
  Set<String> ignoredKeys = const {},
}) {
  final out = <SubWatch>[];
  final items = radar.items;
  final twoCardKeys = <String>{};

  // One service paid from two cards.
  final byKey = <String, Map<String, List<CardCharge>>>{};
  final from = today.addDays(-watchLookbackDays);
  for (final c in charges) {
    if (c.amountMinor <= 0 || c.cardId.isEmpty || c.key.isEmpty) continue;
    if (c.postedOn < from || c.postedOn > today) continue;
    if (!isSubscriptionMerchant(c.key) || _umbrella(c.key)) continue;
    if (ignoredKeys.contains(subMerchantKey(c.key))) continue;
    ((byKey[subMerchantKey(c.key)] ??= {})[c.cardId] ??= []).add(c);
  }
  for (final MapEntry(:key, value: cards) in byKey.entries) {
    final ids = cards.keys.toList()..sort();
    for (var i = 0; i < ids.length; i++) {
      for (var j = i + 1; j < ids.length; j++) {
        final a = _sorted(cards[ids[i]]!), b = _sorted(cards[ids[j]]!);
        if (!_running(a, today) || !_running(b, today)) continue;
        if (!_interleaved(a, b)) continue;
        final id = pairId('cards:$key', ids[i], ids[j]);
        // Its price tiers are this same finding: never said twice.
        twoCardKeys.add(key);
        if (dismissed.contains(id)) continue;
        out.add(
          SubWatch(
            id: id,
            kind: WatchKind.twoCards,
            names: [a.last.merchant, b.last.merchant],
            keys: [
              for (final x in items)
                if (subMerchantKey(x.key) == key) x.key,
            ],
            yearlyMinor: _cardYearly(a) + _cardYearly(b),
            cardIds: [ids[i], ids[j]],
          ),
        );
      }
    }
  }

  for (var i = 0; i < items.length; i++) {
    for (var j = i + 1; j < items.length; j++) {
      final a = items[i], b = items[j];
      // Two services that do the same job.
      if (overlapping(a, b)) {
        final id = overlapId(a.key, b.key);
        if (dismissed.contains(id)) continue;
        out.add(
          SubWatch(
            id: id,
            kind: WatchKind.overlap,
            names: [a.merchant, b.merchant],
            keys: [a.key, b.key],
            yearlyMinor: _yearly(a) + _yearly(b),
            group: overlapGroupOf(a.key),
          ),
        );
        continue;
      }
      // One service on two plans.
      final k = subMerchantKey(a.key);
      if (k != subMerchantKey(b.key) || a.key == b.key) continue;
      if (_umbrella(a.key) || twoCardKeys.contains(k)) continue;
      if (a.confirmed && b.confirmed) continue;
      final id = pairId('plans', a.key, b.key);
      if (dismissed.contains(id)) continue;
      out.add(
        SubWatch(
          id: id,
          kind: WatchKind.twoPlans,
          names: [a.merchant, b.merchant],
          keys: [a.key, b.key],
          yearlyMinor: _yearly(a) + _yearly(b),
          cadences: [a.cadence, b.cadence],
          amountsMinor: [a.amountMinor, b.amountMinor],
        ),
      );
    }
  }
  return stableSorted(out, (a, b) {
    final c = b.yearlyMinor.compareTo(a.yearlyMinor);
    return c != 0 ? c : a.id.compareTo(b.id);
  });
}

List<CardCharge> _sorted(List<CardCharge> l) =>
    stableSorted(l, (a, b) => a.postedOn.compareTo(b.postedOn));

bool _running(List<CardCharge> l, CalDate today) =>
    today.daysSince(l.last.postedOn) <= watchActiveDays;

/// True when the two cards take turns: a charge on one, then the other,
/// then the first again, each [watchSpacingDays] or more apart. A switch
/// from an old card to a new one never does. A charge with one on the other
/// card within those days may be one payment reported twice (a bank text
/// and an email), so it never counts.
bool _interleaved(List<CardCharge> a, List<CardCharge> b) {
  bool between(List<CardCharge> x, List<CardCharge> y) {
    for (final m in y) {
      final twin = x.any(
        (c) => c.postedOn.daysSince(m.postedOn).abs() < watchSpacingDays,
      );
      if (twin) continue;
      final before = x.any(
        (c) => m.postedOn.daysSince(c.postedOn) >= watchSpacingDays,
      );
      final after = x.any(
        (c) => c.postedOn.daysSince(m.postedOn) >= watchSpacingDays,
      );
      if (before && after) return true;
    }
    return false;
  }

  return between(a, b) || between(b, a);
}

/// What one card's run costs a year: its latest charge, at the cadence its
/// gaps suggest (monthly when there is one charge).
int _cardYearly(List<CardCharge> l) {
  final gaps = [
    for (var i = 1; i < l.length; i++)
      l[i].postedOn.daysSince(l[i - 1].postedOn),
  ];
  final gap = gaps.isEmpty ? 30 : math.max(1, median(gaps).round());
  final perYear = gap >= 300
      ? 1
      : gap >= 80
      ? 4
      : 12;
  return l.last.amountMinor * perYear;
}
