import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/features/coach/coach_progress.dart';
import 'package:pulse/features/tour/intro/intro.dart';
import 'package:pulse/features/tour/intro/intro_legacy.dart';
import 'package:pulse/features/tour/intro/intro_record.dart';
import 'package:pulse/features/tour/nudge_picker.dart';
import 'package:pulse/features/tour/nudges.dart' show nudges, NudgeController;
import 'package:pulse/features/tour/tour_progress.dart';

void main() {
  late MemoryKvStore kv;
  late MemoryLegacyPrefs prefs;
  setUp(() {
    kv = MemoryKvStore();
    prefs = MemoryLegacyPrefs();
  });

  Future<IntroRecord?> read(String id) => IntroLegacy.read(id, kv, prefs);

  group('the table follows the old code', () {
    test('every Home card has a card_ id', () {
      expect(IntroLegacy.nudgeIds, [for (final n in nudges) n.id]);
    });

    test('every tab tip and walkthrough screen has an id', () {
      expect(IntroLegacy.tabs, [for (final t in TipTab.values) t.key]);
      expect(IntroLegacy.screens, [for (final s in CoachScreen.values) s.key]);
    });

    test('the keys are the ones the old controllers write', () {
      expect(
        (IntroLegacy.sources['tour']! as LegacyFlag).key,
        TourProgressController.tourKey,
      );
      // What build 4c9b43d wrote for each tab tip and walkthrough (the
      // controllers that wrote them are retired, #664).
      for (final t in TipTab.values) {
        expect(
          (IntroLegacy.sources[t.introId]! as LegacyFlag).key,
          'tips.seen.${t.key}',
        );
      }
      for (final s in CoachScreen.values) {
        expect(
          (IntroLegacy.sources[s.introId]! as LegacyFlag).key,
          'coach.seen.${s.key}',
        );
      }
      for (final n in nudges) {
        final src = IntroLegacy.sources['card_${n.id}']! as LegacyNudge;
        expect(src.recKey, '${NudgeController.recPrefix}${n.id}');
        expect(src.seenKey, '${NudgeController.seenPrefix}${n.id}');
        expect(src.openedKey, '${NudgeController.openedPrefix}${n.id}');
      }
      expect(IntroLegacy.nudgeLastKey, NudgeController.lastKey);
      expect(IntroLegacy.nudgeSpotlightKey, NudgeController.spotlightKey);
      expect(
        (IntroLegacy.sources['quick_button']! as LegacyPrefBool).key,
        'quick_button_coach_seen',
      );
      expect(
        (IntroLegacy.sources['wealth_kinds']! as LegacyJson).key,
        'intro.wealth_kinds',
      );
    });

    test('each source names the surface the old intro used', () {
      expect(IntroLegacy.sources['tour']!.surface, IntroSurface.walkthrough);
      expect(IntroLegacy.sources['tip_home']!.surface, IntroSurface.tip);
      expect(
        IntroLegacy.sources['walkthrough_plus']!.surface,
        IntroSurface.walkthrough,
      );
      expect(IntroLegacy.sources['card_vault']!.surface, IntroSurface.homeCard);
      expect(
        IntroLegacy.sources['quick_button']!.surface,
        IntroSurface.quickTip,
      );
      expect(
        IntroLegacy.sources['wealth_kinds']!.surface,
        IntroSurface.screenCard,
      );
    });
  });

  group('read', () {
    test('tour.seen', () async {
      expect(await read('tour'), isNull);
      await kv.write('tour.seen', '1');
      expect(await read('tour'), const IntroRecord(shows: 1));
    });

    test('tips.seen.<tab>, for every tab', () async {
      for (final t in IntroLegacy.tabs) {
        expect(await read('tip_$t'), isNull);
        await kv.write('tips.seen.$t', '1');
        expect(await read('tip_$t'), const IntroRecord(shows: 1));
      }
    });

    test('coach.seen.<screen>, for every screen', () async {
      for (final s in IntroLegacy.screens) {
        expect(await read('walkthrough_$s'), isNull);
        await kv.write('coach.seen.$s', '1');
        expect(await read('walkthrough_$s'), const IntroRecord(shows: 1));
      }
    });

    test('a flag that is not "1" is not seen', () async {
      await kv.write('coach.seen.home', '0');
      expect(await read('walkthrough_home'), isNull);
    });

    test('nudge.rec.<id> copies unchanged, for every card', () async {
      for (final n in IntroLegacy.nudgeIds) {
        final old = const NudgeRecord(
          shows: 2,
          lastShownMs: 100,
          dismissedMs: 90,
          dismissStreak: 1,
          moments: {'a@b'},
        );
        await kv.write('nudge.rec.$n', old.encode());
        final r = (await read('card_$n'))!;
        expect(r.encodeAsNudge(), old.encode(), reason: n);
      }
    });

    test('a tapped card stays tapped', () async {
      await kv.write(
        'nudge.rec.combos',
        const NudgeRecord(shows: 1, tapped: true).encode(),
      );
      expect((await read('card_combos'))!.tapped, isTrue);
    });

    test('nudge.seen.<id> (older builds): shown once', () async {
      await kv.write('nudge.seen.review', '1');
      expect(await read('card_review'), const IntroRecord(shows: 1));
    });

    test('nudge.rec wins over nudge.seen', () async {
      await kv.write('nudge.seen.review', '1');
      await kv.write(
        'nudge.rec.review',
        const NudgeRecord(shows: 2, lastShownMs: 5).encode(),
      );
      expect((await read('card_review'))!.shows, 2);
    });

    test('nudge.opened.<id>: when the feature was last opened', () async {
      await kv.write('nudge.opened.goals', '777');
      expect(await read('card_goals'), const IntroRecord(openedMs: 777));
      await kv.write('nudge.rec.goals', const NudgeRecord(shows: 1).encode());
      expect(
        await read('card_goals'),
        const IntroRecord(shows: 1, openedMs: 777),
      );
    });

    test('quick_button_coach_seen (raw bool pref)', () async {
      expect(await read('quick_button'), isNull);
      prefs.data['quick_button_coach_seen'] = false;
      expect(await read('quick_button'), isNull);
      prefs.data['quick_button_coach_seen'] = true;
      expect(await read('quick_button'), const IntroRecord(shows: 1));
    });

    test('intro.wealth_kinds keeps its show count and time', () async {
      await kv.write('intro.wealth_kinds', jsonEncode({'n': 1, 'a': 4242}));
      expect(
        await read('wealth_kinds'),
        const IntroRecord(shows: 1, lastShownMs: 4242),
      );
      await kv.write('intro.wealth_kinds', jsonEncode({'n': 0}));
      expect(await read('wealth_kinds'), isNull);
    });

    test('an id with no old key says nothing', () async {
      expect(await read('whats_new'), isNull);
    });

    test('unreadable storage throws (so the scheduler stays quiet)', () {
      expect(IntroLegacy.read('tour', _Throwing(), prefs), throwsA(anything));
    });
  });

  group('write (one more release)', () {
    test('flags when seen, never when not', () async {
      await IntroLegacy.write('tour', const IntroRecord(), kv, prefs);
      expect(kv.data, isEmpty);
      await IntroLegacy.write('tour', const IntroRecord(shows: 1), kv, prefs);
      await IntroLegacy.write(
        'tip_cards',
        const IntroRecord(shows: 1),
        kv,
        prefs,
      );
      await IntroLegacy.write(
        'walkthrough_vault',
        const IntroRecord(tapped: true),
        kv,
        prefs,
      );
      expect(kv.data, {
        'tour.seen': '1',
        'tips.seen.cards': '1',
        'coach.seen.vault': '1',
      });
    });

    test('the quick-button pref', () async {
      await IntroLegacy.write(
        'quick_button',
        const IntroRecord(shows: 1),
        kv,
        prefs,
      );
      expect(prefs.data, {'quick_button_coach_seen': true});
    });

    test('the Wealth intro\'s own record', () async {
      await IntroLegacy.write(
        'wealth_kinds',
        const IntroRecord(shows: 2, lastShownMs: 9, dismissedMs: 3),
        kv,
        prefs,
      );
      expect(jsonDecode(kv.data['intro.wealth_kinds']!), {'n': 2, 'a': 9});
    });

    test('a Home card: record, opened, last and spotlight', () async {
      const r = IntroRecord(
        shows: 1,
        lastShownMs: 50,
        openedMs: 60,
        usedMs: 70,
      );
      await IntroLegacy.write(
        'card_vault',
        r,
        kv,
        prefs,
        shownAtMs: 50,
        spotlight: true,
      );
      expect(
        NudgeRecord.decode(kv.data['nudge.rec.vault'])!.encode(),
        const NudgeRecord(shows: 1, lastShownMs: 50).encode(),
      );
      expect(kv.data['nudge.rec.vault'], isNot(contains('"u"')));
      expect(kv.data['nudge.opened.vault'], '60');
      expect(kv.data['nudge.last'], '50');
      expect(kv.data['nudge.spotlight'], '50');
    });

    test('a card answered (not shown) leaves nudge.last alone', () async {
      await IntroLegacy.write(
        'card_goals',
        const IntroRecord(shows: 1, dismissedMs: 5, dismissStreak: 1),
        kv,
        prefs,
      );
      expect(kv.data.containsKey('nudge.last'), isFalse);
      expect(NudgeRecord.decode(kv.data['nudge.rec.goals'])!.dismissStreak, 1);
    });

    test('an id with no old key writes nothing', () async {
      await IntroLegacy.write(
        'whats_new',
        const IntroRecord(shows: 1),
        kv,
        prefs,
      );
      expect(kv.data, isEmpty);
      expect(prefs.data, isEmpty);
    });
  });

  group('clearSeen (Settings > Reset)', () {
    test('removes the seen flags, keeps a tapped card tapped', () async {
      kv.data.addAll({
        'tips.seen.home': '1',
        'coach.seen.home': '1',
        'intro.wealth_kinds': '{"n":1}',
        'nudge.seen.review': '1',
        'nudge.rec.review': '{"n":1}',
        'nudge.rec.combos': '{"n":1,"t":1}',
      });
      prefs.data['quick_button_coach_seen'] = true;
      for (final id in [
        'tip_home',
        'walkthrough_home',
        'wealth_kinds',
        'card_review',
        'quick_button',
      ]) {
        await IntroLegacy.clearSeen(id, const IntroRecord(), kv, prefs);
      }
      await IntroLegacy.clearSeen(
        'card_combos',
        const IntroRecord(tapped: true),
        kv,
        prefs,
      );
      expect(kv.data, {'nudge.rec.combos': '{"n":0,"t":1}'});
      expect(prefs.data['quick_button_coach_seen'], isFalse);
    });
  });
}

class _Throwing implements KvStore {
  @override
  Future<String?> read(String key) => Future.error(StateError('no storage'));
  @override
  Future<void> write(String key, String value) =>
      Future.error(StateError('no storage'));
  @override
  Future<void> remove(String key) => Future.error(StateError('no storage'));
}
