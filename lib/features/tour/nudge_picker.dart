/// The Home "worth knowing" cards' types: what a card is, the facts its
/// rules read, and what was picked.
///
/// Which card shows, and when, is the intro scheduler's
/// (`intro/intro_scheduler.dart`, #663): at most one intro a day and one a
/// session, contextual cards first, then the queue, then re-intros of
/// unused features (two, 21 days apart), then a "Did you know" spotlight at
/// most every 5 days. Each card is an intro `card_<id>`
/// (`intro/areas/home.dart`).
///
/// [NudgeRecord] is how older builds kept each card (`nudge.rec.<id>`); the
/// scheduler still reads and writes that shape for one release.
library;

import 'dart:convert';

import 'package:flutter/widgets.dart' show IconData;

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

enum NudgeKind {
  queue,
  contextual,
  spotlight,

  /// "What's new" after an update (#670).
  whatsNew,
}

/// One feature worth knowing about, shown on Home as a single quiet card.
/// How often it may show is its intro's (`intro/areas/home.dart`).
class Nudge {
  const Nudge({
    required this.id,
    required this.icon,
    required this.title,
    required this.body,
    required this.route,
    this.relevant,
    this.trigger,
    this.needsPlus = false,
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

  /// The feature is part of Pulse Plus: the card says so to someone
  /// without it, and opens Pulse Plus for them.
  final bool needsPlus;

  bool isRelevant(NudgeSignals s) => relevant == null || relevant!(s);
}

/// What happened to one card so far, as older builds kept it (JSON under
/// `nudge.rec.<id>`). `IntroRecord` is a superset with the same letters.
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

  /// Takes the place of Home's cap card for this open, as a contextual card
  /// does: useful right now (contextual) or once per update (what's new).
  bool get jumpsQueue =>
      kind == NudgeKind.contextual || kind == NudgeKind.whatsNew;
}
