/// The keys older builds kept for each intro, read so an upgrade replays
/// nothing already seen, and still written for one release so a build
/// that reads only the old keys (and the screens not yet moved onto the
/// scheduler) agree with it.
///
/// | intro id              | old key(s)                                    |
/// |-----------------------|-----------------------------------------------|
/// | `tour`                | `tour.seen` = '1'                             |
/// | `tip_<tab>`           | `tips.seen.<tab>` = '1'                       |
/// | `walkthrough_<scr>`   | `coach.seen.<scr>` = '1'                      |
/// | `card_<nudge>`        | `nudge.rec.<id>` (JSON), `nudge.seen.<id>`,   |
/// |                       | `nudge.opened.<id>` (ms)                      |
/// | `quick_button`        | `quick_button_coach_seen` (raw bool pref)     |
/// | `wealth_kinds`        | `intro.wealth_kinds` (JSON `{n, a}`)          |
///
/// All but `quick_button_coach_seen` live in the app's settings store
/// ([KvStore], prefixed `pulse.`); that one is a bare `shared_preferences`
/// bool, read through [LegacyPrefs].
library;

import 'package:shared_preferences/shared_preferences.dart';

import '../../../capture/kv_store.dart';
import 'intro.dart';
import 'intro_record.dart';

/// Raw `shared_preferences` booleans (no `pulse.` prefix).
abstract class LegacyPrefs {
  Future<bool?> readBool(String key);
  Future<void> writeBool(String key, bool value);
}

class SharedPrefsLegacyPrefs implements LegacyPrefs {
  const SharedPrefsLegacyPrefs();
  @override
  Future<bool?> readBool(String key) async =>
      (await SharedPreferences.getInstance()).getBool(key);
  @override
  Future<void> writeBool(String key, bool value) async {
    await (await SharedPreferences.getInstance()).setBool(key, value);
  }
}

class MemoryLegacyPrefs implements LegacyPrefs {
  final data = <String, bool>{};
  @override
  Future<bool?> readBool(String key) async => data[key];
  @override
  Future<void> writeBool(String key, bool value) async => data[key] = value;
}

/// How one intro was remembered before the scheduler.
sealed class LegacySource {
  const LegacySource(this.surface);

  /// Where the old intro showed, for analytics.
  final IntroSurface surface;
}

/// A `'1'` flag in the settings store.
class LegacyFlag extends LegacySource {
  const LegacyFlag(this.key, super.surface);
  final String key;
}

/// A Home card's `nudge.*` keys.
class LegacyNudge extends LegacySource {
  const LegacyNudge(this.nudgeId) : super(IntroSurface.homeCard);
  final String nudgeId;
  String get recKey => 'nudge.rec.$nudgeId';
  String get seenKey => 'nudge.seen.$nudgeId';
  String get openedKey => 'nudge.opened.$nudgeId';
}

/// A bare `shared_preferences` bool.
class LegacyPrefBool extends LegacySource {
  const LegacyPrefBool(this.key, super.surface);
  final String key;
}

/// A JSON record with `n` (shows) and `a` (last shown, ms).
class LegacyJson extends LegacySource {
  const LegacyJson(this.key, super.surface);
  final String key;
}

abstract final class IntroLegacy {
  static const tabs = ['home', 'budget', 'cards', 'splits', 'wealth'];
  static const screens = [
    'home', 'budget', 'cards', 'splits', 'wealth', 'categories', 'vault',
    'capture', 'plus', //
  ];

  /// Every Home card id in `lib/features/tour/nudges.dart` (a test keeps
  /// this in step).
  static const nudgeIds = [
    'cap_near',
    'shared_cap',
    'which_card',
    'statements',
    'review',
    'roundups',
    'combos',
    'recurring',
    'goals',
    'reports',
    'household',
    'ask_pulse',
    'backup',
    'vault',
    'salary_plan',
    'benefits',
    'automations',
  ];

  static const nudgeLastKey = 'nudge.last';
  static const nudgeSpotlightKey = 'nudge.spotlight';

  static String tipId(String tab) => 'tip_$tab';
  static String walkthroughId(String screen) => 'walkthrough_$screen';
  static String cardId(String nudge) => 'card_$nudge';

  static final Map<String, LegacySource> sources = {
    'tour': const LegacyFlag('tour.seen', IntroSurface.walkthrough),
    for (final t in tabs)
      tipId(t): LegacyFlag('tips.seen.$t', IntroSurface.tip),
    for (final s in screens)
      walkthroughId(s): LegacyFlag('coach.seen.$s', IntroSurface.walkthrough),
    for (final n in nudgeIds) cardId(n): LegacyNudge(n),
    'quick_button': const LegacyPrefBool(
      'quick_button_coach_seen',
      IntroSurface.quickTip,
    ),
    'wealth_kinds': const LegacyJson(
      'intro.wealth_kinds',
      IntroSurface.screenCard,
    ),
  };

  static Iterable<String> get ids => sources.keys;

  /// What the old keys say about [id], or null when they say nothing
  /// (never shown, or no old key for this id). A flag gives "shown once,
  /// time unknown"; the scheduler stamps the time it first read it, so a
  /// re-intro waits its full gap from the upgrade. Throws when storage
  /// cannot be read.
  static Future<IntroRecord?> read(
    String id,
    KvStore kv,
    LegacyPrefs prefs,
  ) async {
    final src = sources[id];
    switch (src) {
      case null:
        return null;
      case LegacyFlag(:final key):
        return await kv.read(key) == '1' ? const IntroRecord(shows: 1) : null;
      case LegacyPrefBool(:final key):
        return await prefs.readBool(key) == true
            ? const IntroRecord(shows: 1)
            : null;
      case LegacyJson(:final key):
        final r = IntroRecord.decode(await kv.read(key));
        return r == null || !r.seen ? null : r;
      case LegacyNudge():
        var r = IntroRecord.decode(await kv.read(src.recKey));
        // An older build kept one `nudge.seen.<id>` flag for both buttons:
        // shown once and waved away, time unknown.
        if (r == null && await kv.read(src.seenKey) == '1') {
          r = const IntroRecord(shows: 1);
        }
        final opened = int.tryParse(await kv.read(src.openedKey) ?? '');
        if (opened != null) r = (r ?? IntroRecord.empty).open(opened);
        return r;
    }
  }

  /// Keeps the old keys in step with [rec] (one release), so a build that
  /// reads only them replays nothing. [budgeted] and [spotlight] describe a
  /// showing just recorded, for the Home cards' `nudge.last` and
  /// `nudge.spotlight`.
  static Future<void> write(
    String id,
    IntroRecord rec,
    KvStore kv,
    LegacyPrefs prefs, {
    int? shownAtMs,
    bool spotlight = false,
  }) async {
    final src = sources[id];
    switch (src) {
      case null:
        return;
      case LegacyFlag(:final key):
        if (rec.seen) await kv.write(key, '1');
      case LegacyPrefBool(:final key):
        if (rec.seen) await prefs.writeBool(key, true);
      case LegacyJson(:final key):
        if (rec.shows > 0) {
          await kv.write(
            key,
            IntroRecord(
              shows: rec.shows,
              lastShownMs: rec.lastShownMs,
            ).encodeAsNudge(),
          );
        }
      case LegacyNudge():
        await kv.write(src.recKey, rec.encodeAsNudge());
        final o = rec.openedMs;
        if (o != null) await kv.write(src.openedKey, '$o');
        if (shownAtMs != null) {
          await kv.write(nudgeLastKey, '$shownAtMs');
          if (spotlight) await kv.write(nudgeSpotlightKey, '$shownAtMs');
        }
    }
  }

  /// Settings > Reset: the old "seen" keys go too, or the next read would
  /// bring them back. Tapped Home cards stay tapped.
  static Future<void> clearSeen(
    String id,
    IntroRecord resetRec,
    KvStore kv,
    LegacyPrefs prefs,
  ) async {
    final src = sources[id];
    switch (src) {
      case null:
        return;
      case LegacyFlag(:final key):
        await kv.remove(key);
      case LegacyPrefBool(:final key):
        await prefs.writeBool(key, false);
      case LegacyJson(:final key):
        await kv.remove(key);
      case LegacyNudge():
        await kv.remove(src.seenKey);
        if (resetRec.tapped) {
          await kv.write(src.recKey, resetRec.encodeAsNudge());
        } else {
          await kv.remove(src.recKey);
        }
    }
  }
}
