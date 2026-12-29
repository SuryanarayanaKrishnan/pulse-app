/// Which "worth knowing" card Home may show, as pure Dart so the rules are
/// tested without a widget or storage.
///
/// One card per app open at most, and none within [nudgeGap] of the last one.
/// In this order:
/// 1. a contextual card, when a feature is useful right now (a cashback cap
///    nearly used, split payments with no household, a card shared with a
///    household partner);
/// 2. the next card in the queue that has not been shown; then one that was
///    waved away (or shown and ignored) [nudgeReturnAfter] ago, is still
///    relevant and whose feature was not opened since;
/// 3. a "Did you know" spotlight, at most once every [spotlightEvery].
///
/// A card that was tapped never comes back. A card is shown at most
/// [Nudge.maxShows] times (2 unless it says otherwise). A per-moment card
/// (the cap one) shows once per moment instead, and stops after it was
/// waved away twice in a row.
library;

import 'dart:convert';

import 'package:flutter/widgets.dart' show IconData;

const nudgeGap = Duration(hours: 6);
const nudgeReturnAfter = Duration(days: 21);
const spotlightEvery = Duration(days: 5);

/// What makes a contextual card fire now. [key] names the moment (a card and
/// its cap cycle), so a per-moment card shows once for each.
class NudgeMoment {
  const NudgeMoment(this.key, {this.title, this.body});
  final String key;
  final String? title;
  final String? body;
}

/// The facts the cards are picked from, read from the app's own providers.
/// Null where a fact is not known yet (still loading), so nothing fires on a
/// guess.
class NudgeSignals {
  const NudgeSignals({
    this.hasCards = false,
    this.severalCards = true,
    this.hasStatements = false,
    this.hasGoals = false,
    this.hasSalary = false,
    this.cardPayments30d = 0,
    this.splitPayments60d = 0,
    this.roundUpsOn,
    this.inHousehold,
    this.capNear,
    this.sharedCap,
  });

  final bool hasCards;

  /// Two or more: "which card" is a question, and Home shows its row.
  final bool severalCards;
  final bool hasStatements;
  final bool hasGoals;

  /// A salary was typed in or one landed in the last 45 days.
  final bool hasSalary;

  /// Card payments (AED, spending) in the last 30 days.
  final int cardPayments30d;

  /// Payments in the last 60 days where part was someone else's share.
  final int splitPayments60d;

  final bool? roundUpsOn;
  final bool? inHousehold;

  /// The card closest to a cashback cap, when one is at or past the app's
  /// near-cap threshold.
  final CapNearSignal? capNear;

  /// A card whose cap a household partner's spending counts toward too.
  final SharedCapSignal? sharedCap;
}

class CapNearSignal {
  const CapNearSignal({
    required this.cardId,
    required this.title,
    required this.cycle,
    this.hit = false,
  });
  final String cardId;
  final String title;

  /// The cap cycle's first day (ISO), so the card repeats once per cycle.
  final String cycle;
  final bool hit;
}

class SharedCapSignal {
  const SharedCapSignal({required this.cardId, required this.title});
  final String cardId;
  final String title;
}

enum NudgeKind { queue, contextual, spotlight }

/// One feature worth knowing about, shown on Home as a single quiet card.
class Nudge {
  const Nudge({
    required this.id,
    required this.icon,
    required this.title,
    required this.body,
    required this.route,
    this.relevant,
    this.trigger,
    this.contextOnly = false,
    this.spotlight = false,
    this.perMoment = false,
    this.maxShows = 2,
  });
  final String id;
  final IconData icon;
  final String title;
  final String body;
  final String route;

  /// Null means always relevant.
  final bool Function(NudgeSignals s)? relevant;

  /// When this returns a moment, the card jumps the queue.
  final NudgeMoment? Function(NudgeSignals s)? trigger;

  /// Only shown when [trigger] fires, never from the queue.
  final bool contextOnly;

  /// Only shown as a "Did you know" spotlight.
  final bool spotlight;

  /// Shown once per moment (no lifetime cap); stops after two dismissals in
  /// a row.
  final bool perMoment;

  final int maxShows;

  bool isRelevant(NudgeSignals s) => relevant == null || relevant!(s);
}

/// What happened to one card so far, kept as JSON under `nudge.rec.<id>`.
class NudgeRecord {
  const NudgeRecord({
    this.shows = 0,
    this.tapped = false,
    this.lastShownMs,
    this.dismissedMs,
    this.dismissStreak = 0,
    this.moments = const {},
  });

  /// An older build kept one `nudge.seen.<id>` flag for both "Show me" and
  /// "Got it". It counts as waved away at time 0: it may return once.
  static const fromOldSeen = NudgeRecord(shows: 1, dismissedMs: 0);

  final int shows;
  final bool tapped;
  final int? lastShownMs;
  final int? dismissedMs;
  final int dismissStreak;
  final Set<String> moments;

  NudgeRecord shown(int now, {String? moment}) => NudgeRecord(
    shows: shows + 1,
    tapped: tapped,
    lastShownMs: now,
    dismissedMs: dismissedMs,
    dismissStreak: dismissStreak,
    // The last few moments are enough to never repeat one.
    moments: moment == null
        ? moments
        : {
            ...moments.skip(moments.length > 11 ? moments.length - 11 : 0),
            moment,
          },
  );

  NudgeRecord tap() => NudgeRecord(
    shows: shows,
    tapped: true,
    lastShownMs: lastShownMs,
    dismissedMs: dismissedMs,
    moments: moments,
  );

  NudgeRecord dismiss(int now) => NudgeRecord(
    shows: shows,
    tapped: tapped,
    lastShownMs: lastShownMs,
    dismissedMs: now,
    dismissStreak: dismissStreak + 1,
    moments: moments,
  );

  String encode() => jsonEncode({
    'n': shows,
    if (tapped) 't': 1,
    'a': ?lastShownMs,
    'd': ?dismissedMs,
    if (dismissStreak > 0) 's': dismissStreak,
    if (moments.isNotEmpty) 'm': moments.toList(),
  });

  static NudgeRecord? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return null;
      int? i(Object? v) => v is num ? v.toInt() : null;
      return NudgeRecord(
        shows: i(m['n']) ?? 0,
        tapped: m['t'] == 1,
        lastShownMs: i(m['a']),
        dismissedMs: i(m['d']),
        dismissStreak: i(m['s']) ?? 0,
        moments: {
          if (m['m'] is List)
            for (final k in m['m'] as List) '$k',
        },
      );
    } on Object {
      return null;
    }
  }
}

class NudgePick {
  const NudgePick(this.nudge, this.kind, [this.moment]);
  final Nudge nudge;
  final NudgeKind kind;
  final NudgeMoment? moment;

  String get id => nudge.id;
  String get title => moment?.title ?? nudge.title;
  String get body => moment?.body ?? nudge.body;
  bool get contextual => kind == NudgeKind.contextual;
}

/// Whether [n] may show now, given what happened to it so far.
bool nudgeCanShow(
  Nudge n,
  NudgeRecord? rec, {
  required int now,
  NudgeMoment? moment,
  int? openedMs,
}) {
  final r = rec ?? const NudgeRecord();
  if (n.perMoment) {
    if (moment == null) return false;
    if (r.moments.contains(moment.key)) return false;
    return r.dismissStreak < 2;
  }
  if (r.tapped) return false;
  if (r.shows >= n.maxShows) return false;
  if (r.shows == 0) return true;
  // Once more, a while after it was waved away (or shown and ignored), and
  // only if the person has not found the feature by themselves since.
  final since = r.dismissedMs ?? r.lastShownMs ?? 0;
  if (now - since < nudgeReturnAfter.inMilliseconds) return false;
  if (openedMs != null && openedMs >= since) return false;
  return true;
}

/// The card for this app open, or null. See the library comment for the
/// rules.
NudgePick? pickNudge({
  required List<Nudge> all,
  required NudgeSignals signals,
  required Map<String, NudgeRecord> records,
  Map<String, int> opened = const {},
  int? lastMs,
  int? lastSpotlightMs,
  required int now,
}) {
  if (lastMs != null && now - lastMs < nudgeGap.inMilliseconds) return null;
  bool ok(Nudge n, [NudgeMoment? m]) =>
      n.isRelevant(signals) &&
      nudgeCanShow(
        n,
        records[n.id],
        now: now,
        moment: m,
        openedMs: opened[n.id],
      );

  for (final n in all) {
    final m = n.trigger?.call(signals);
    if (m != null && ok(n, m)) return NudgePick(n, NudgeKind.contextual, m);
  }
  // Cards not shown yet before the ones coming back.
  for (final fresh in [true, false]) {
    for (final n in all) {
      if (n.contextOnly || n.spotlight) continue;
      if (((records[n.id]?.shows ?? 0) == 0) != fresh) continue;
      if (ok(n)) return NudgePick(n, NudgeKind.queue);
    }
  }
  if (lastSpotlightMs == null ||
      now - lastSpotlightMs >= spotlightEvery.inMilliseconds) {
    for (final fresh in [true, false]) {
      for (final n in all) {
        if (!n.spotlight) continue;
        if (((records[n.id]?.shows ?? 0) == 0) != fresh) continue;
        if (ok(n)) return NudgePick(n, NudgeKind.spotlight);
      }
    }
  }
  return null;
}
