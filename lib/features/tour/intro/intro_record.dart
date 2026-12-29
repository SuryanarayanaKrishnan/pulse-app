/// What happened to one intro so far, kept as JSON under `intro.rec.<id>`.
///
/// A superset of the Home cards' `NudgeRecord` (`nudge.rec.<id>`) with the
/// same field letters, so an old value copies over unchanged and a value
/// written here still reads as a `NudgeRecord`:
///
/// | letter | meaning                                  |
/// |--------|------------------------------------------|
/// | `n`    | times shown (unprompted)                 |
/// | `t`    | tapped (1): never comes back             |
/// | `a`    | last shown (ms since epoch)              |
/// | `d`    | last dismissed (ms)                      |
/// | `s`    | dismissals in a row                      |
/// | `m`    | moment keys already shown (last 12)      |
/// | `u`    | first known used (ms): never comes back  |
/// | `o`    | feature last opened (ms)                 |
library;

import 'dart:convert';

import 'intro.dart';

class IntroRecord {
  const IntroRecord({
    this.shows = 0,
    this.tapped = false,
    this.lastShownMs,
    this.dismissedMs,
    this.dismissStreak = 0,
    this.moments = const {},
    this.usedMs,
    this.openedMs,
  });

  static const empty = IntroRecord();

  /// How many moment keys are kept; enough to never repeat one.
  static const momentsKept = 12;

  final int shows;
  final bool tapped;
  final int? lastShownMs;
  final int? dismissedMs;
  final int dismissStreak;
  final Set<String> moments;
  final int? usedMs;
  final int? openedMs;

  bool get used => usedMs != null;
  bool get seen => shows > 0 || tapped;

  /// Tapped or used: it never comes back.
  bool get finished => tapped || used;

  /// When the last showing or dismissal happened, the start of the wait
  /// before a re-intro. Null when neither is known.
  int? get lastSeenMs {
    final a = lastShownMs, d = dismissedMs;
    if (a == null) return d;
    if (d == null) return a;
    return a > d ? a : d;
  }

  IntroRecord copyWith({
    int? shows,
    bool? tapped,
    int? lastShownMs,
    int? dismissedMs,
    int? dismissStreak,
    Set<String>? moments,
    int? usedMs,
    int? openedMs,
  }) => IntroRecord(
    shows: shows ?? this.shows,
    tapped: tapped ?? this.tapped,
    lastShownMs: lastShownMs ?? this.lastShownMs,
    dismissedMs: dismissedMs ?? this.dismissedMs,
    dismissStreak: dismissStreak ?? this.dismissStreak,
    moments: moments ?? this.moments,
    usedMs: usedMs ?? this.usedMs,
    openedMs: openedMs ?? this.openedMs,
  );

  static Set<String> _keep(Set<String> m) =>
      m.length <= momentsKept ? m : m.skip(m.length - momentsKept).toSet();

  /// One unprompted showing at [now], for [moment] when it is per-moment.
  IntroRecord shown(int now, {String? moment}) => copyWith(
    shows: shows + 1,
    lastShownMs: now,
    moments: moment == null ? null : _keep({...moments, moment}),
  );

  /// The person asked for it: it counts as seen, but not as a re-intro.
  IntroRecord replayed(int now) =>
      copyWith(shows: shows == 0 ? 1 : shows, lastShownMs: now);

  /// Tapped: it never comes back. Ends a run of dismissals.
  IntroRecord tap(int now) => IntroRecord(
    shows: shows,
    tapped: true,
    lastShownMs: lastShownMs,
    dismissedMs: dismissedMs,
    moments: moments,
    usedMs: usedMs,
    openedMs: now,
  );

  IntroRecord dismiss(int now) =>
      copyWith(dismissedMs: now, dismissStreak: dismissStreak + 1);

  /// The feature is in use: it never comes back. Keeps the first time.
  IntroRecord use(int now) => used ? this : copyWith(usedMs: now);

  /// The feature's screen opened: a re-intro waits until it is shown again.
  IntroRecord open(int now) => copyWith(openedMs: now);

  /// Forget showings and dismissals (Settings > Reset), but keep tapped and
  /// used, so features already found stay quiet.
  IntroRecord resetSeen() =>
      IntroRecord(tapped: tapped, usedMs: usedMs, openedMs: openedMs);

  /// Both records combined, keeping the most of each: a value from an old
  /// key and one from `intro.rec` never undo each other.
  IntroRecord merge(IntroRecord? o) {
    if (o == null) return this;
    int? hi(int? x, int? y) => x == null ? y : (y == null || x >= y ? x : y);
    int? lo(int? x, int? y) => x == null ? y : (y == null || x <= y ? x : y);
    return IntroRecord(
      shows: shows >= o.shows ? shows : o.shows,
      tapped: tapped || o.tapped,
      lastShownMs: hi(lastShownMs, o.lastShownMs),
      dismissedMs: hi(dismissedMs, o.dismissedMs),
      dismissStreak: dismissStreak >= o.dismissStreak
          ? dismissStreak
          : o.dismissStreak,
      moments: _keep({...moments, ...o.moments}),
      usedMs: lo(usedMs, o.usedMs),
      openedMs: hi(openedMs, o.openedMs),
    );
  }

  Map<String, Object> _nudgeFields() => {
    'n': shows,
    if (tapped) 't': 1,
    'a': ?lastShownMs,
    'd': ?dismissedMs,
    if (dismissStreak > 0) 's': dismissStreak,
    if (moments.isNotEmpty) 'm': moments.toList(),
  };

  String encode() =>
      jsonEncode({..._nudgeFields(), 'u': ?usedMs, 'o': ?openedMs});

  /// Exactly what `NudgeRecord.encode` writes, for `nudge.rec.<id>`.
  String encodeAsNudge() => jsonEncode(_nudgeFields());

  static IntroRecord? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return null;
      int? i(Object? v) => v is num ? v.toInt() : null;
      return IntroRecord(
        shows: i(m['n']) ?? 0,
        tapped: m['t'] == 1 || m['t'] == true,
        lastShownMs: i(m['a']),
        dismissedMs: i(m['d']),
        dismissStreak: i(m['s']) ?? 0,
        moments: {
          if (m['m'] is List)
            for (final k in m['m'] as List) '$k',
        },
        usedMs: i(m['u']),
        openedMs: i(m['o']),
      );
    } on Object {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is IntroRecord &&
      other.shows == shows &&
      other.tapped == tapped &&
      other.lastShownMs == lastShownMs &&
      other.dismissedMs == dismissedMs &&
      other.dismissStreak == dismissStreak &&
      other.usedMs == usedMs &&
      other.openedMs == openedMs &&
      other.moments.length == moments.length &&
      other.moments.containsAll(moments);

  @override
  int get hashCode => Object.hash(
    shows,
    tapped,
    lastShownMs,
    dismissedMs,
    dismissStreak,
    usedMs,
    openedMs,
    Object.hashAllUnordered(moments),
  );

  @override
  String toString() => 'IntroRecord(${encode()})';
}

/// Whether [rec] may come back now as a re-intro of [intro]: shown before,
/// not finished, fewer than [Intro.maxReintros] returns, fewer than
/// [introStopAfterDismissals] dismissals in a row, [Intro.reintroAfter]
/// since it was last shown or dismissed, and the feature not opened since.
bool introCanReturn(Intro intro, IntroRecord rec, int nowMs) {
  if (rec.finished || rec.shows < 1) return false;
  if (rec.shows - 1 >= intro.maxReintros) return false;
  if (rec.dismissStreak >= introStopAfterDismissals) return false;
  final since = rec.lastSeenMs ?? 0;
  if (nowMs - since < intro.reintroAfter.inMilliseconds) return false;
  final opened = rec.openedMs;
  if (opened != null && opened >= since) return false;
  return true;
}
