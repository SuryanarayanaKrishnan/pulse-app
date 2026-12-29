import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/features/tour/intro/intro.dart';
import 'package:pulse/features/tour/intro/intro_budget.dart';
import 'package:pulse/features/tour/intro/intro_record.dart';
import 'package:pulse/features/tour/nudge_picker.dart';

const _day = 24 * 60 * 60 * 1000;
const _t0 = 1800000000000;

void main() {
  group('IntroRecord', () {
    test('a NudgeRecord value copies over unchanged', () {
      final old = const NudgeRecord(
        shows: 2,
        tapped: true,
        lastShownMs: 11,
        dismissedMs: 7,
        dismissStreak: 1,
        moments: {'c@2026-01', 'c@2026-02'},
      ).encode();
      final r = IntroRecord.decode(old)!;
      expect(r.shows, 2);
      expect(r.tapped, isTrue);
      expect(r.lastShownMs, 11);
      expect(r.dismissedMs, 7);
      expect(r.dismissStreak, 1);
      expect(r.moments, {'c@2026-01', 'c@2026-02'});
      expect(r.encodeAsNudge(), old);
    });

    test('a value written here still reads as a NudgeRecord', () {
      const r = IntroRecord(
        shows: 1,
        lastShownMs: 5,
        dismissedMs: 6,
        dismissStreak: 1,
        moments: {'m'},
        usedMs: 9,
        openedMs: 8,
      );
      final n = NudgeRecord.decode(r.encode())!;
      expect(n.shows, 1);
      expect(n.lastShownMs, 5);
      expect(n.dismissedMs, 6);
      expect(n.dismissStreak, 1);
      expect(n.moments, {'m'});
    });

    test('encode and decode round-trip every field', () {
      const r = IntroRecord(
        shows: 3,
        tapped: true,
        lastShownMs: 1,
        dismissedMs: 2,
        dismissStreak: 2,
        moments: {'a', 'b'},
        usedMs: 4,
        openedMs: 5,
      );
      expect(IntroRecord.decode(r.encode()), r);
      expect(jsonDecode(r.encode()), {
        'n': 3,
        't': 1,
        'a': 1,
        'd': 2,
        's': 2,
        'm': ['a', 'b'],
        'u': 4,
        'o': 5,
      });
    });

    test('garbage reads as nothing', () {
      expect(IntroRecord.decode(null), isNull);
      expect(IntroRecord.decode(''), isNull);
      expect(IntroRecord.decode('not json'), isNull);
      expect(IntroRecord.decode('[1,2]'), isNull);
      expect(IntroRecord.decode('{"n":"x"}'), const IntroRecord());
    });

    test('shown, tap, dismiss, use, open, replayed', () {
      var r = const IntroRecord().shown(10, moment: 'm1');
      expect(r.shows, 1);
      expect(r.lastShownMs, 10);
      expect(r.moments, {'m1'});
      r = r.dismiss(20);
      expect(r.dismissedMs, 20);
      expect(r.dismissStreak, 1);
      r = r.dismiss(30);
      expect(r.dismissStreak, 2);
      r = r.tap(40);
      expect(r.tapped, isTrue);
      expect(r.dismissStreak, 0, reason: 'a tap ends the run');
      expect(r.openedMs, 40);
      expect(r.finished, isTrue);
      r = r.use(50).use(60);
      expect(r.usedMs, 50, reason: 'the first time is kept');
      expect(const IntroRecord().open(7).openedMs, 7);
      expect(const IntroRecord().replayed(9).shows, 1);
      expect(const IntroRecord(shows: 2).replayed(9).shows, 2);
      expect(const IntroRecord(shows: 2).replayed(9).lastShownMs, 9);
    });

    test('only the last 12 moments are kept', () {
      var r = const IntroRecord();
      for (var i = 0; i < 20; i++) {
        r = r.shown(i, moment: 'm$i');
      }
      expect(r.moments.length, IntroRecord.momentsKept);
      expect(r.moments, contains('m19'));
      expect(r.moments, isNot(contains('m0')));
    });

    test('reset forgets showings but keeps tapped and used', () {
      const r = IntroRecord(
        shows: 2,
        tapped: true,
        lastShownMs: 1,
        dismissedMs: 2,
        dismissStreak: 1,
        moments: {'x'},
        usedMs: 3,
        openedMs: 4,
      );
      expect(
        r.resetSeen(),
        const IntroRecord(tapped: true, usedMs: 3, openedMs: 4),
      );
    });

    test('merge keeps the most of each field', () {
      const a = IntroRecord(
        shows: 1,
        lastShownMs: 100,
        dismissedMs: 50,
        dismissStreak: 1,
        moments: {'a'},
        usedMs: 300,
        openedMs: 10,
      );
      const b = IntroRecord(
        shows: 2,
        tapped: true,
        lastShownMs: 90,
        dismissedMs: 60,
        dismissStreak: 0,
        moments: {'b'},
        usedMs: 200,
        openedMs: 20,
      );
      final m = a.merge(b);
      expect(m.shows, 2);
      expect(m.tapped, isTrue);
      expect(m.lastShownMs, 100);
      expect(m.dismissedMs, 60);
      expect(m.dismissStreak, 1);
      expect(m.moments, {'a', 'b'});
      expect(m.usedMs, 200, reason: 'the first time it was used');
      expect(m.openedMs, 20);
      expect(a.merge(null), a);
      expect(b.merge(a), m);
    });
  });

  group('introCanReturn', () {
    const intro = Intro(id: 'x', surface: IntroSurface.homeCard);
    IntroRecord r({int shows = 1, int ago = 30, int streak = 0}) => IntroRecord(
      shows: shows,
      lastShownMs: _t0 - ago * _day,
      dismissStreak: streak,
    );

    test('never shown: not a return', () {
      expect(introCanReturn(intro, const IntroRecord(), _t0), isFalse);
    });
    test('after the gap, under the cap, unused', () {
      expect(introCanReturn(intro, r(), _t0), isTrue);
      expect(introCanReturn(intro, r(ago: 20), _t0), isFalse);
      expect(introCanReturn(intro, r(shows: 3), _t0), isFalse);
      expect(introCanReturn(intro, r(streak: 2), _t0), isFalse);
      expect(introCanReturn(intro, r().use(_t0 - _day), _t0), isFalse);
      expect(introCanReturn(intro, r().tap(_t0 - 40 * _day), _t0), isFalse);
    });
    test('an unknown time counts from 0 (long ago)', () {
      expect(introCanReturn(intro, const IntroRecord(shows: 1), _t0), isTrue);
    });
  });

  group('IntroBudget', () {
    final now = DateTime(2026, 5, 4, 9, 30);

    test('counts per local day', () {
      final b = IntroBudget.empty.spend(now);
      expect(b.day, '2026-05-04');
      expect(b.countOn(now), 1);
      expect(b.spend(now).countOn(now), 2);
      expect(b.countOn(DateTime(2026, 5, 5)), 0);
      expect(b.spend(DateTime(2026, 5, 5, 8)).count, 1);
    });

    test('remembers the last spotlight', () {
      final b = IntroBudget.empty.spend(now, spotlight: true);
      expect(b.spotMs, now.millisecondsSinceEpoch);
      expect(b.spend(now).spotMs, now.millisecondsSinceEpoch);
    });

    test('round-trips and reads garbage as nothing', () {
      final b = IntroBudget.empty.spend(now, spotlight: true).spend(now);
      expect(IntroBudget.decode(b.encode()), b);
      expect(IntroBudget.decode(null), isNull);
      expect(IntroBudget.decode('{'), isNull);
      expect(IntroBudget.decode('"x"'), isNull);
    });

    test('from the Home cards\' nudge.last and nudge.spotlight', () {
      final today = DateTime(2026, 5, 4, 7).millisecondsSinceEpoch;
      final b = IntroBudget.fromNudge(lastMs: today, spotlightMs: 5, now: now);
      expect(b.countOn(now), 1, reason: 'a card shown today used the slot');
      expect(b.spotMs, 5);
      final old = DateTime(2026, 5, 1).millisecondsSinceEpoch;
      expect(IntroBudget.fromNudge(lastMs: old, now: now).countOn(now), 0);
      expect(IntroBudget.fromNudge(now: now), IntroBudget.empty);
    });

    test('days are zero padded', () {
      expect(IntroBudget.dayOf(DateTime(987, 1, 2)), '0987-01-02');
    });
  });

  group('IntroSession', () {
    test('spends and starts afresh', () {
      const s = IntroSession();
      final a = s.spend(blocking: true);
      expect(a.shown, 1);
      expect(a.blockingShown, 1);
      expect(a.spend(blocking: false).blockingShown, 1);
      final n = a.next(99);
      expect(n.index, 2);
      expect(n.shown, 0);
      expect(n.blockingShown, 0);
      expect(n.startedMs, 99);
    });
  });
}
