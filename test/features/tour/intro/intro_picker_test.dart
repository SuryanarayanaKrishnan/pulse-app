import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/features/tour/intro/intro.dart';
import 'package:pulse/features/tour/intro/intro_budget.dart';
import 'package:pulse/features/tour/intro/intro_picker.dart';
import 'package:pulse/features/tour/intro/intro_record.dart';

/// A fixed local "now" for these tests.
final _now = DateTime(2026, 3, 10, 10);
final _ms = _now.millisecondsSinceEpoch;
const _dayMs = 24 * 60 * 60 * 1000;

Intro _card(String id, {bool spotlight = false, bool contextOnly = false}) =>
    Intro(
      id: id,
      surface: IntroSurface.homeCard,
      spotlight: spotlight,
      contextOnly: contextOnly,
    );

const _walk = Intro(
  id: 'walk_budget',
  surface: IntroSurface.walkthrough,
  screen: '/budget',
  firstVisit: true,
);
const _walkCards = Intro(
  id: 'walk_cards',
  surface: IntroSurface.walkthrough,
  screen: '/cards',
  firstVisit: true,
);
const _tip = Intro(
  id: 'tip_budget',
  surface: IntroSurface.tip,
  screen: '/budget',
  firstVisit: true,
  light: true,
);
const _cap = Intro(
  id: 'cap',
  surface: IntroSurface.homeCard,
  contextOnly: true,
  perMoment: true,
);
const _news = Intro(
  id: 'news',
  surface: IntroSurface.homeCard,
  whatsNew: true,
  perMoment: true,
);

IntroDecision _pick(
  List<Intro> intros, {
  IntroRequest request = const IntroRequest(screen: '/home'),
  Map<String, IntroRecord> records = const {},
  IntroBudget budget = IntroBudget.empty,
  IntroSession session = const IntroSession(),
  DateTime? now,
  IntroBlockers blockers = IntroBlockers.none,
  IntroSignals signals = IntroSignals.none,
}) => pickIntro(
  intros: intros,
  request: request,
  records: records,
  budget: budget,
  session: session,
  now: now ?? _now,
  blockers: blockers,
  signals: signals,
);

IntroRecord _shownAgo(int days, {int shows = 1}) =>
    IntroRecord(shows: shows, lastShownMs: _ms - days * _dayMs);

void main() {
  group('never', () {
    final cases = <IntroOutcome, IntroBlockers>{
      IntroOutcome.storageFailed: const IntroBlockers(storageFailed: true),
      IntroOutcome.remoteOff: const IntroBlockers(introsOff: true),
      IntroOutcome.demo: const IntroBlockers(demo: true),
      IntroOutcome.sampleData: const IntroBlockers(sampleData: true),
      IntroOutcome.notSetUp: const IntroBlockers(notSetUp: true),
      IntroOutcome.introUp: const IntroBlockers(introUp: true),
      IntroOutcome.walkthroughOpen: const IntroBlockers(walkthroughOpen: true),
      IntroOutcome.sheetOpen: const IntroBlockers(sheetOpen: true),
      IntroOutcome.keyboardOpen: const IntroBlockers(keyboardOpen: true),
      IntroOutcome.promptOpen: const IntroBlockers(promptOpen: true),
    };
    for (final e in cases.entries) {
      test('${e.key.name}: nothing, not even a contextual or light intro', () {
        final d = _pick(
          [_cap, _card('a'), _tip],
          request: const IntroRequest(screen: '/budget'),
          blockers: e.value,
          signals: const IntroSignals(moments: {'cap': IntroMoment('c1')}),
        );
        expect(d.granted, isFalse);
        expect(d.outcome, e.key);
      });
    }

    test('covered: the asking surface is not in front', () {
      final d = _pick([
        _card('a'),
      ], request: const IntroRequest(screen: '/home', covered: true));
      expect(d.outcome, IntroOutcome.covered);
    });

    test('storage failure is reported before anything else', () {
      final d = _pick(
        [_card('a')],
        blockers: const IntroBlockers(
          storageFailed: true,
          demo: true,
          introsOff: true,
        ),
      );
      expect(d.outcome, IntroOutcome.storageFailed);
    });

    test('remote off comes before the demo', () {
      final d = _pick([
        _card('a'),
      ], blockers: const IntroBlockers(introsOff: true, demo: true));
      expect(d.outcome, IntroOutcome.remoteOff);
    });
  });

  group('prompted (the person asked)', () {
    test('skips every never-rule but another intro being up', () {
      final d = _pick(
        [_walk],
        request: const IntroRequest.replay('walk_budget'),
        blockers: const IntroBlockers(
          storageFailed: true,
          demo: true,
          introsOff: true,
          notSetUp: true,
          sheetOpen: true,
        ),
      );
      expect(d.pick?.id, 'walk_budget');
      expect(d.pick?.kind, IntroKind.prompted);
    });

    test('waits while another intro holds the slot', () {
      final d = _pick(
        [_walk],
        request: const IntroRequest.replay('walk_budget'),
        blockers: const IntroBlockers(introUp: true),
      );
      expect(d.outcome, IntroOutcome.introUp);
    });

    test('skips budgets and records: tapped, used, session and day full', () {
      final d = _pick(
        [_walk],
        request: const IntroRequest.replay('walk_budget'),
        records: {
          'walk_budget': const IntroRecord(shows: 3, tapped: true, usedMs: 1),
        },
        budget: IntroBudget(day: IntroBudget.dayOf(_now), count: 2),
        session: const IntroSession(shown: 1, blockingShown: 1),
        signals: const IntroSignals(used: {'walk_budget'}),
      );
      expect(d.pick?.id, 'walk_budget');
    });

    test('an unknown id: nothing due', () {
      final d = _pick([_walk], request: const IntroRequest.replay('nope'));
      expect(d.outcome, IntroOutcome.nothingDue);
    });
  });

  group('session budget', () {
    test('one intro per session', () {
      final d = _pick([_card('a')], session: const IntroSession(shown: 1));
      expect(d.outcome, IntroOutcome.sessionUsed);
    });

    test('even a contextual or a first-visit intro waits for the next', () {
      expect(
        _pick(
          [_cap],
          session: const IntroSession(shown: 1),
          signals: const IntroSignals(moments: {'cap': IntroMoment('c1')}),
        ).outcome,
        IntroOutcome.sessionUsed,
      );
      expect(
        _pick(
          [_walk],
          request: const IntroRequest(screen: '/budget'),
          session: const IntroSession(shown: 1),
        ).outcome,
        IntroOutcome.sessionUsed,
      );
    });

    test('one blocking walkthrough per session', () {
      // Only reachable with the session rule relaxed, but held on its own.
      const s = IntroSession(shown: 0, blockingShown: 1);
      expect(
        _pick(
          [_walk],
          request: const IntroRequest(screen: '/budget'),
          session: s,
        ).outcome,
        IntroOutcome.blockingUsed,
      );
      expect(_pick([_card('a')], session: s).pick?.id, 'a');
    });

    test('light intros (tab tips) skip the session and day budget', () {
      final d = _pick(
        [_walk, _tip],
        request: const IntroRequest(screen: '/budget'),
        session: const IntroSession(shown: 1, blockingShown: 1),
        budget: IntroBudget(day: IntroBudget.dayOf(_now), count: 2),
      );
      expect(d.pick?.id, 'tip_budget');
      expect(d.pick?.kind, IntroKind.firstVisit);
    });

    test('five tabs on day one: one walkthrough, the rest light tips', () {
      final intros = [
        for (final t in ['home', 'budget', 'cards', 'splits', 'wealth']) ...[
          Intro(
            id: 'walk_$t',
            surface: IntroSurface.walkthrough,
            screen: '/$t',
            firstVisit: true,
          ),
          Intro(
            id: 'tip_$t',
            surface: IntroSurface.tip,
            screen: '/$t',
            firstVisit: true,
            light: true,
          ),
        ],
      ];
      var session = const IntroSession();
      var budget = IntroBudget.empty;
      final shown = <String>[];
      final recs = <String, IntroRecord>{};
      for (final t in ['home', 'budget', 'cards', 'splits', 'wealth']) {
        final walk = _pick(
          intros,
          request: IntroRequest(
            screen: '/$t',
            surface: IntroSurface.walkthrough,
          ),
          records: recs,
          budget: budget,
          session: session,
        ).pick;
        if (walk != null) {
          shown.add(walk.id);
          recs[walk.id] = const IntroRecord().shown(_ms);
          session = session.spend(blocking: true);
          budget = budget.spend(_now);
          // The walkthrough covers its tab's tip.
          recs['tip_$t'] = const IntroRecord().shown(_ms);
          continue;
        }
        final tip = _pick(
          intros,
          request: IntroRequest(screen: '/$t', surface: IntroSurface.tip),
          records: recs,
          budget: budget,
          session: session,
        ).pick!;
        shown.add(tip.id);
        recs[tip.id] = const IntroRecord().shown(_ms);
      }
      expect(shown, [
        'walk_home',
        'tip_budget',
        'tip_cards',
        'tip_splits',
        'tip_wealth',
      ]);
    });
  });

  group('day budget', () {
    final usedOnce = IntroBudget(day: IntroBudget.dayOf(_now), count: 1);
    final usedTwice = IntroBudget(day: IntroBudget.dayOf(_now), count: 2);

    test('one unprompted intro per day', () {
      expect(
        _pick([_card('a')], budget: usedOnce).outcome,
        IntroOutcome.dayUsed,
      );
    });

    test('the first-visit intro for the screen in front takes a 2nd slot', () {
      final d = _pick(
        [_walk],
        request: const IntroRequest(screen: '/budget'),
        budget: usedOnce,
      );
      expect(d.pick?.id, 'walk_budget');
      expect(d.pick?.kind, IntroKind.firstVisit);
    });

    test('but never two in one session', () {
      final d = _pick(
        [_walk],
        request: const IntroRequest(screen: '/budget'),
        budget: usedOnce,
        session: const IntroSession(shown: 1),
      );
      expect(d.outcome, IntroOutcome.sessionUsed);
    });

    test('and never a third that day', () {
      final d = _pick(
        [_walk],
        request: const IntroRequest(screen: '/budget'),
        budget: usedTwice,
      );
      expect(d.outcome, IntroOutcome.dayUsed);
    });

    test('a contextual card cannot use the first-visit slot', () {
      final d = _pick(
        [_cap],
        budget: usedOnce,
        signals: const IntroSignals(moments: {'cap': IntroMoment('c1')}),
      );
      expect(d.outcome, IntroOutcome.dayUsed);
    });

    test('yesterday\'s count does not carry over', () {
      final y = IntroBudget(
        day: IntroBudget.dayOf(_now.subtract(const Duration(days: 1))),
        count: 2,
      );
      expect(_pick([_card('a')], budget: y).pick?.id, 'a');
    });

    test('a new day starts at local midnight', () {
      final late = DateTime(2026, 3, 10, 23, 59);
      final b = IntroBudget.empty.spend(late);
      expect(
        _pick([_card('a')], budget: b, now: late).outcome,
        IntroOutcome.dayUsed,
      );
      expect(
        _pick(
          [_card('a')],
          budget: b,
          now: DateTime(2026, 3, 11, 0, 0),
        ).pick?.id,
        'a',
      );
    });

    test('a held-back intro reports the first budget rule, not nothing', () {
      final d = _pick([
        _card('a'),
        _card('b'),
      ], session: const IntroSession(shown: 1));
      expect(d.outcome, IntroOutcome.sessionUsed);
      expect(_pick(const []).outcome, IntroOutcome.nothingDue);
    });
  });

  group('priority', () {
    const ctx = Intro(id: 'ctx', surface: IntroSurface.homeCard);
    final queue = _card('queue');
    final back = _card('back');
    final spot = _card('spot', spotlight: true);
    const first = Intro(
      id: 'first',
      surface: IntroSurface.homeCard,
      screen: '/home',
      firstVisit: true,
    );
    final all = [spot, back, queue, _news, first, ctx];
    final records = {'back': _shownAgo(30)};
    const signals = IntroSignals(
      moments: {'ctx': IntroMoment('now'), 'news': IntroMoment('build_2')},
    );

    List<String> order() {
      final left = [...all];
      final got = <String>[];
      while (true) {
        final p = _pick(left, records: records, signals: signals).pick;
        if (p == null) break;
        got.add('${p.id}:${p.kind.key}');
        left.removeWhere((i) => i.id == p.id);
      }
      return got;
    }

    test(
      'contextual, first visit, what\'s new, queue, re-intro, spotlight',
      () {
        expect(order(), [
          'ctx:contextual',
          'first:first_visit',
          'news:whats_new',
          'queue:queue',
          'back:reintro',
          'spot:spotlight',
        ]);
      },
    );

    test('within a kind, registry order wins', () {
      final d = _pick([_card('x'), _card('y')]);
      expect(d.pick?.id, 'x');
      final e = _pick([_card('y'), _card('x')]);
      expect(e.pick?.id, 'y');
    });

    test('a contextual moment carries its words', () {
      final d = _pick(
        [_cap],
        signals: const IntroSignals(
          moments: {'cap': IntroMoment('c1', title: 'T', body: 'B')},
        ),
      );
      expect(d.pick?.kind, IntroKind.contextual);
      expect(d.pick?.moment?.title, 'T');
      expect(d.pick?.moment?.body, 'B');
    });

    test('a contextual intro already shown waits for its re-intro gap', () {
      final d = _pick(
        [ctx],
        records: {'ctx': _shownAgo(3)},
        signals: const IntroSignals(moments: {'ctx': IntroMoment('now')}),
      );
      expect(d.outcome, IntroOutcome.nothingDue);
      final e = _pick(
        [ctx],
        records: {'ctx': _shownAgo(21)},
        signals: const IntroSignals(moments: {'ctx': IntroMoment('now')}),
      );
      expect(e.pick?.kind, IntroKind.contextual);
    });
  });

  group('first visit', () {
    test('only on its own screen', () {
      expect(
        _pick([_walk], request: const IntroRequest(screen: '/home')).outcome,
        IntroOutcome.nothingDue,
      );
      expect(
        _pick([
          _walk,
          _walkCards,
        ], request: const IntroRequest(screen: '/cards')).pick?.id,
        'walk_cards',
      );
    });

    test('only once: after that it can only come back as a re-intro', () {
      final d = _pick(
        [_walk],
        request: const IntroRequest(screen: '/budget'),
        records: {'walk_budget': _shownAgo(1)},
      );
      expect(d.outcome, IntroOutcome.nothingDue);
      final e = _pick(
        [_walk],
        request: const IntroRequest(screen: '/budget'),
        records: {'walk_budget': _shownAgo(22)},
      );
      expect(e.pick?.kind, IntroKind.reintro);
    });

    test('never picked from the queue', () {
      const loose = Intro(
        id: 'loose',
        surface: IntroSurface.homeCard,
        screen: '/home',
        firstVisit: true,
      );
      final d = _pick(
        [loose],
        request: const IntroRequest(screen: '/home'),
        records: const {},
      );
      expect(d.pick?.kind, IntroKind.firstVisit);
    });
  });

  group('what\'s new', () {
    test('once per moment (an app build)', () {
      const sig = IntroSignals(moments: {'news': IntroMoment('b2')});
      expect(_pick([_news], signals: sig).pick?.kind, IntroKind.whatsNew);
      expect(
        _pick(
          [_news],
          signals: sig,
          records: {
            'news': const IntroRecord(shows: 1, moments: {'b2'}),
          },
        ).outcome,
        IntroOutcome.nothingDue,
      );
      expect(
        _pick(
          [_news],
          signals: const IntroSignals(moments: {'news': IntroMoment('b3')}),
          records: {
            'news': const IntroRecord(shows: 1, moments: {'b2'}),
          },
        ).pick?.moment?.key,
        'b3',
      );
    });

    test('nothing without a moment (a fresh install)', () {
      expect(_pick([_news]).outcome, IntroOutcome.nothingDue);
    });

    test('a plain what\'s new intro shows once', () {
      const plain = Intro(
        id: 'plain_news',
        surface: IntroSurface.homeCard,
        whatsNew: true,
      );
      expect(_pick([plain]).pick?.kind, IntroKind.whatsNew);
      expect(
        _pick([plain], records: {'plain_news': _shownAgo(40)}).outcome,
        IntroOutcome.nothingDue,
      );
    });

    test('outranks the queue but not a contextual card', () {
      final d = _pick(
        [_card('q'), _news, _cap],
        signals: const IntroSignals(
          moments: {'news': IntroMoment('b2'), 'cap': IntroMoment('c1')},
        ),
      );
      expect(d.pick?.id, 'cap');
      final e = _pick([
        _card('q'),
        _news,
      ], signals: const IntroSignals(moments: {'news': IntroMoment('b2')}));
      expect(e.pick?.id, 'news');
    });
  });

  group('re-intro', () {
    final a = _card('a');

    test('not before 21 days since it was last shown', () {
      expect(
        _pick([a], records: {'a': _shownAgo(20)}).outcome,
        IntroOutcome.nothingDue,
      );
      final d = _pick([a], records: {'a': _shownAgo(21)});
      expect(d.pick?.kind, IntroKind.reintro);
    });

    test('the gap counts from the later of shown and dismissed', () {
      final r = IntroRecord(
        shows: 1,
        lastShownMs: _ms - 30 * _dayMs,
        dismissedMs: _ms - 10 * _dayMs,
        dismissStreak: 1,
      );
      expect(_pick([a], records: {'a': r}).outcome, IntroOutcome.nothingDue);
    });

    test('its own gap when it sets one', () {
      const b = Intro(
        id: 'b',
        surface: IntroSurface.screenCard,
        reintroAfter: Duration(days: 30),
        maxReintros: 1,
      );
      expect(
        _pick([b], records: {'b': _shownAgo(29)}).outcome,
        IntroOutcome.nothingDue,
      );
      expect(_pick([b], records: {'b': _shownAgo(30)}).pick?.id, 'b');
      expect(
        _pick([b], records: {'b': _shownAgo(60, shows: 2)}).outcome,
        IntroOutcome.nothingDue,
      );
    });

    test('at most two re-intros', () {
      expect(_pick([a], records: {'a': _shownAgo(30, shows: 2)}).pick?.id, 'a');
      expect(
        _pick([a], records: {'a': _shownAgo(30, shows: 3)}).outcome,
        IntroOutcome.nothingDue,
      );
    });

    test('none when it allows none', () {
      const once = Intro(
        id: 'once',
        surface: IntroSurface.homeCard,
        maxReintros: 0,
      );
      expect(
        _pick([once], records: {'once': _shownAgo(90)}).outcome,
        IntroOutcome.nothingDue,
      );
    });

    test('stops after two dismissals in a row', () {
      IntroRecord r(int streak) => IntroRecord(
        shows: 2,
        lastShownMs: _ms - 40 * _dayMs,
        dismissedMs: _ms - 40 * _dayMs,
        dismissStreak: streak,
      );
      expect(_pick([a], records: {'a': r(1)}).pick?.id, 'a');
      expect(_pick([a], records: {'a': r(2)}).outcome, IntroOutcome.nothingDue);
    });

    test('only while unused: used in the record or by the data', () {
      expect(
        _pick(
          [a],
          records: {
            'a': IntroRecord(
              shows: 1,
              lastShownMs: _ms - 30 * _dayMs,
              usedMs: _ms - 5 * _dayMs,
            ),
          },
        ).outcome,
        IntroOutcome.nothingDue,
      );
      expect(
        _pick(
          [a],
          records: {'a': _shownAgo(30)},
          signals: const IntroSignals(used: {'a'}),
        ).outcome,
        IntroOutcome.nothingDue,
      );
    });

    test('not when the feature was opened since it was shown', () {
      final shown = _ms - 30 * _dayMs;
      expect(
        _pick(
          [a],
          records: {
            'a': IntroRecord(
              shows: 1,
              lastShownMs: shown,
              openedMs: shown + _dayMs,
            ),
          },
        ).outcome,
        IntroOutcome.nothingDue,
      );
      expect(
        _pick(
          [a],
          records: {
            'a': IntroRecord(
              shows: 1,
              lastShownMs: shown,
              openedMs: shown - _dayMs,
            ),
          },
        ).pick?.id,
        'a',
      );
    });

    test('not when no longer relevant', () {
      expect(
        _pick(
          [a],
          records: {'a': _shownAgo(30)},
          signals: const IntroSignals(relevant: {'a': false}),
        ).outcome,
        IntroOutcome.nothingDue,
      );
    });

    test('new intros in the queue go before ones coming back', () {
      final d = _pick([a, _card('b')], records: {'a': _shownAgo(30)});
      expect(d.pick?.id, 'b');
      expect(d.pick?.kind, IntroKind.queue);
    });
  });

  group('stop rules', () {
    test('tapped: never again, from any kind', () {
      const ctx = Intro(id: 'ctx', surface: IntroSurface.homeCard);
      final r = {'ctx': IntroRecord(shows: 1, tapped: true, lastShownMs: 0)};
      expect(
        _pick(
          [ctx],
          records: r,
          signals: const IntroSignals(moments: {'ctx': IntroMoment('m')}),
        ).outcome,
        IntroOutcome.nothingDue,
      );
      expect(_pick([ctx], records: r).outcome, IntroOutcome.nothingDue);
    });

    test('used: never again, even before it was ever shown', () {
      expect(
        _pick([_card('a')], signals: const IntroSignals(used: {'a'})).outcome,
        IntroOutcome.nothingDue,
      );
      expect(
        _pick(
          [_walk],
          request: const IntroRequest(screen: '/budget'),
          records: {'walk_budget': const IntroRecord(usedMs: 1)},
        ).outcome,
        IntroOutcome.nothingDue,
      );
    });

    test('not relevant: skipped, the next one shows', () {
      final d = _pick([
        _card('a'),
        _card('b'),
      ], signals: const IntroSignals(relevant: {'a': false, 'b': true}));
      expect(d.pick?.id, 'b');
    });
  });

  group('per moment (the cap card)', () {
    const sig = IntroSignals(moments: {'cap': IntroMoment('card1@2026-03')});

    test('once per moment', () {
      expect(_pick([_cap], signals: sig).pick?.kind, IntroKind.contextual);
      final seen = {
        'cap': const IntroRecord(shows: 1, moments: {'card1@2026-03'}),
      };
      expect(
        _pick([_cap], signals: sig, records: seen).outcome,
        IntroOutcome.nothingDue,
      );
      expect(
        _pick(
          [_cap],
          records: seen,
          signals: const IntroSignals(
            moments: {'cap': IntroMoment('card1@2026-04')},
          ),
        ).pick?.id,
        'cap',
      );
    });

    test('a tap in one moment does not silence the next', () {
      final r = {
        'cap': const IntroRecord(shows: 1, tapped: true, moments: {'old'}),
      };
      expect(_pick([_cap], signals: sig, records: r).pick?.id, 'cap');
    });

    test('stops after two dismissals in a row', () {
      final r = {
        'cap': const IntroRecord(shows: 2, dismissStreak: 2, moments: {'a'}),
      };
      expect(
        _pick([_cap], signals: sig, records: r).outcome,
        IntroOutcome.nothingDue,
      );
    });

    test('never from the queue or as a re-intro without a moment', () {
      expect(_pick([_cap]).outcome, IntroOutcome.nothingDue);
      expect(
        _pick([_cap], records: {'cap': _shownAgo(60)}).outcome,
        IntroOutcome.nothingDue,
      );
    });

    test('used: stops even with a new moment', () {
      expect(
        _pick(
          [_cap],
          signals: sig,
          records: {'cap': const IntroRecord(usedMs: 1)},
        ).outcome,
        IntroOutcome.nothingDue,
      );
    });
  });

  group('context only and spotlight', () {
    test('a context-only intro never shows from the queue', () {
      expect(
        _pick([_card('c', contextOnly: true)]).outcome,
        IntroOutcome.nothingDue,
      );
      expect(
        _pick(
          [_card('c', contextOnly: true)],
          signals: const IntroSignals(moments: {'c': IntroMoment('m')}),
        ).pick?.kind,
        IntroKind.contextual,
      );
    });

    test('spotlights never show from the queue or as a re-intro', () {
      final s = _card('s', spotlight: true);
      final d = _pick([s, _card('q')]);
      expect(d.pick?.id, 'q');
    });

    test('a spotlight at most every 5 days', () {
      final s = _card('s', spotlight: true);
      final b = IntroBudget(spotMs: _ms - 4 * _dayMs);
      expect(_pick([s], budget: b).outcome, IntroOutcome.nothingDue);
      final c = IntroBudget(spotMs: _ms - 5 * _dayMs);
      expect(_pick([s], budget: c).pick?.kind, IntroKind.spotlight);
    });

    test('new spotlights before ones coming back', () {
      final a = _card('sa', spotlight: true);
      final b = _card('sb', spotlight: true);
      final d = _pick([a, b], records: {'sa': _shownAgo(30)});
      expect(d.pick?.id, 'sb');
      final e = _pick(
        [a, b],
        records: {'sa': _shownAgo(30), 'sb': _shownAgo(2)},
      );
      expect(e.pick?.id, 'sa');
    });
  });

  group('candidates', () {
    test('a surface filter keeps other surfaces out', () {
      final d = _pick(
        [_card('a'), _walk],
        request: const IntroRequest(
          screen: '/budget',
          surface: IntroSurface.walkthrough,
        ),
      );
      expect(d.pick?.id, 'walk_budget');
      final e = _pick(
        [_walk],
        request: const IntroRequest(
          screen: '/budget',
          surface: IntroSurface.homeCard,
        ),
      );
      expect(e.outcome, IntroOutcome.nothingDue);
    });

    test('a screen-bound intro is no candidate elsewhere', () {
      const onWealth = Intro(
        id: 'w',
        surface: IntroSurface.screenCard,
        screen: '/wealth',
      );
      expect(_pick([onWealth]).outcome, IntroOutcome.nothingDue);
      expect(
        _pick([
          onWealth,
        ], request: const IntroRequest(screen: '/wealth')).pick?.id,
        'w',
      );
    });

    test('forIntro asks about one intro only', () {
      final d = _pick([
        _card('a'),
        _card('b'),
      ], request: const IntroRequest.forIntro('b', screen: '/home'));
      expect(d.pick?.id, 'b');
    });

    test('ids keep the order given', () {
      final list = introCandidates([
        _card('a'),
        _card('b'),
        _card('c'),
      ], const IntroRequest(ids: ['c', 'a', 'missing']));
      expect(list.map((i) => i.id), ['c', 'a']);
    });
  });
}
