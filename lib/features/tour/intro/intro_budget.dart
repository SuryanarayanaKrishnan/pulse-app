/// How many intros were shown today and this session.
///
/// The day's count is kept as JSON under `intro.budget`; the session's is
/// kept in memory (a session is a cold start, or coming back after
/// [introSessionGap] away).
///
/// | letter | meaning                                         |
/// |--------|-------------------------------------------------|
/// | `d`    | the local day counted (`yyyy-mm-dd`)            |
/// | `n`    | budgeted, unprompted intros shown that day      |
/// | `a`    | last budgeted intro shown (ms since epoch)      |
/// | `p`    | last spotlight shown (ms)                       |
library;

import 'dart:convert';

class IntroBudget {
  const IntroBudget({this.day, this.count = 0, this.lastShownMs, this.spotMs});

  static const empty = IntroBudget();

  /// The local day [count] is for, as `yyyy-mm-dd`.
  final String? day;
  final int count;
  final int? lastShownMs;
  final int? spotMs;

  /// `yyyy-mm-dd` for [t] in its own (local) time zone.
  static String dayOf(DateTime t) =>
      '${t.year.toString().padLeft(4, '0')}-'
      '${t.month.toString().padLeft(2, '0')}-'
      '${t.day.toString().padLeft(2, '0')}';

  /// Intros already shown on [now]'s day.
  int countOn(DateTime now) => day == dayOf(now) ? count : 0;

  /// One more budgeted intro shown at [now].
  IntroBudget spend(DateTime now, {bool spotlight = false}) {
    final ms = now.millisecondsSinceEpoch;
    return IntroBudget(
      day: dayOf(now),
      count: countOn(now) + 1,
      lastShownMs: ms,
      spotMs: spotlight ? ms : spotMs,
    );
  }

  String encode() =>
      jsonEncode({'d': ?day, 'n': count, 'a': ?lastShownMs, 'p': ?spotMs});

  static IntroBudget? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return null;
      int? i(Object? v) => v is num ? v.toInt() : null;
      return IntroBudget(
        day: m['d'] is String ? m['d'] as String : null,
        count: i(m['n']) ?? 0,
        lastShownMs: i(m['a']),
        spotMs: i(m['p']),
      );
    } on Object {
      return null;
    }
  }

  /// From the Home cards' old keys: `nudge.last` (last card, ms) and
  /// `nudge.spotlight` (last spotlight, ms). A card shown earlier today
  /// uses today's slot, so an upgrade does not add a second one.
  static IntroBudget fromNudge({
    int? lastMs,
    int? spotlightMs,
    required DateTime now,
  }) {
    final today =
        lastMs != null &&
        dayOf(DateTime.fromMillisecondsSinceEpoch(lastMs)) == dayOf(now);
    return IntroBudget(
      day: today ? dayOf(now) : null,
      count: today ? 1 : 0,
      lastShownMs: lastMs,
      spotMs: spotlightMs,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is IntroBudget && other.encode() == encode();

  @override
  int get hashCode => encode().hashCode;

  @override
  String toString() => 'IntroBudget(${encode()})';
}

/// This app session's intros, in memory only.
class IntroSession {
  const IntroSession({
    this.index = 1,
    this.shown = 0,
    this.blockingShown = 0,
    this.startedMs,
  });

  /// 1 for the cold start, then one more for each return after
  /// [introSessionGap] away.
  final int index;

  /// Budgeted, unprompted intros shown this session.
  final int shown;

  /// Blocking walkthroughs shown this session (unprompted).
  final int blockingShown;
  final int? startedMs;

  IntroSession spend({required bool blocking}) => IntroSession(
    index: index,
    shown: shown + 1,
    blockingShown: blockingShown + (blocking ? 1 : 0),
    startedMs: startedMs,
  );

  IntroSession next(int nowMs) =>
      IntroSession(index: index + 1, startedMs: nowMs);
}
