// The Home cards' rules, now the intro scheduler's (#663): each card is an
// intro `card_<id>` (intro/areas/home.dart) picked by `pickIntro` with the
// cards' own relevance and moments (`homeCardSignals`). The scheduler's
// rules themselves are tested in test/features/tour/intro/.
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/analytics/event_schema.dart';
import 'package:pulse/features/tour/intro/areas/home.dart';
import 'package:pulse/features/tour/intro/intro.dart';
import 'package:pulse/features/tour/intro/intro_budget.dart';
import 'package:pulse/features/tour/intro/intro_picker.dart';
import 'package:pulse/features/tour/intro/intro_record.dart';
import 'package:pulse/features/tour/nudge_catalog.dart';

const _day = Duration(days: 1);
final _t0 = DateTime(2026, 12, 10, 9);
int _ms(DateTime t) => t.millisecondsSinceEpoch;

/// Every card applies: cards, a salary, no household, round-ups off and
/// enough card payments for them.
const _all = NudgeSignals(
  hasCards: true,
  hasSalary: true,
  cardPayments30d: 10,
  roundUpsOn: false,
  inHousehold: false,
);

const _capSignal = NudgeSignals(
  hasCards: true,
  hasSalary: true,
  cardPayments30d: 10,
  roundUpsOn: false,
  inHousehold: false,
  capNear: CapNearSignal(
    cardId: 'sib',
    title: 'SIB Cashback',
    cycle: '2026-12-01',
  ),
);

const _queue = [
  'card_which_card',
  'card_statements',
  'card_review',
  'card_roundups',
  'card_combos',
  'card_recurring',
  'card_goals',
  'card_reports',
  'card_household',
  'card_ask_pulse',
  'card_backup',
];

const _spotlights = [
  'card_vault',
  'card_salary_plan',
  'card_benefits',
  'card_automations',
];

IntroDecision _pick({
  NudgeSignals signals = _all,
  Map<String, IntroRecord> records = const {},
  IntroBudget budget = IntroBudget.empty,
  IntroSession session = const IntroSession(),
  DateTime? now,
  Set<String> used = const {},
  List<String>? only,
}) {
  final home = homeCardSignals(signals);
  return pickIntro(
    intros: homeIntros,
    request: IntroRequest(
      surface: IntroSurface.homeCard,
      screen: homeCardScreen,
      ids: only,
    ),
    records: records,
    budget: budget,
    session: session,
    now: now ?? _t0,
    signals: IntroSignals(
      used: used,
      relevant: home.relevant,
      moments: home.moments,
    ),
  );
}

/// Shown and put away at [at].
Map<String, IntroRecord> _waved(Iterable<String> ids, DateTime at) => {
  for (final id in ids) id: IntroRecord.empty.shown(_ms(at)).dismiss(_ms(at)),
};

void main() {
  group('the queue', () {
    test('is offered in order', () {
      expect(_pick().pick?.id, 'card_which_card');
      expect(_pick().pick?.kind, IntroKind.queue);
      expect(
        _pick(records: _waved(['card_which_card'], _t0)).pick?.id,
        'card_statements',
      );
    });

    test('one intro a day and one a session, across every kind', () {
      // A walkthrough (or any intro) already counted today.
      final today = IntroBudget.empty.spend(
        _t0.subtract(const Duration(hours: 1)),
      );
      expect(_pick(budget: today).outcome, IntroOutcome.dayUsed);
      expect(
        _pick(session: const IntroSession(shown: 1)).outcome,
        IntroOutcome.sessionUsed,
      );
      // Tomorrow the queue goes on.
      expect(_pick(budget: today, now: _t0.add(_day)).granted, isTrue);
    });

    test('a card whose feature does not apply is skipped', () {
      const noCards = NudgeSignals(
        hasSalary: true,
        cardPayments30d: 10,
        roundUpsOn: false,
        inHousehold: false,
      );
      expect(_pick(signals: noCards).pick?.id, 'card_statements');
      const hasStatements = NudgeSignals(hasCards: true, hasStatements: true);
      expect(
        _pick(
          signals: hasStatements,
          records: _waved(['card_which_card'], _t0),
        ).pick?.id,
        'card_review',
      );
    });

    test('a card whose feature is used never shows', () {
      expect(_pick(used: {'card_which_card'}).pick?.id, 'card_statements');
    });

    test('the household card waits until the household is known', () {
      const loading = NudgeSignals(hasCards: true);
      final before = _waved(_queue.take(8), _t0);
      expect(
        _pick(signals: loading, records: before).pick?.id,
        isNot('card_household'),
      );
    });
  });

  group('contextual cards jump the queue', () {
    test('a cap nearly used comes first, naming the card', () {
      final p = _pick(signals: _capSignal).pick!;
      expect(p.id, 'card_cap_near');
      expect(p.kind, IntroKind.contextual);
      expect(p.moment?.key, 'sib@2026-12-01');
      expect(p.moment?.body, contains('SIB Cashback'));
    });

    test('still one intro a day', () {
      final today = IntroBudget.empty.spend(_t0);
      expect(_pick(signals: _capSignal, budget: today).granted, isFalse);
    });

    test('the cap card shows once per card per cycle', () {
      final rec = IntroRecord.empty.shown(_ms(_t0), moment: 'sib@2026-12-01');
      final recs = {'card_cap_near': rec};
      expect(
        _pick(signals: _capSignal, records: recs).pick?.id,
        'card_which_card',
      );
      const next = NudgeSignals(
        hasCards: true,
        capNear: CapNearSignal(
          cardId: 'sib',
          title: 'SIB Cashback',
          cycle: '2027-01-01',
        ),
      );
      expect(_pick(signals: next, records: recs).pick?.id, 'card_cap_near');
    });

    test('two dismissals in a row turn the cap card off', () {
      final rec = IntroRecord.empty
          .shown(1, moment: 'a')
          .dismiss(2)
          .shown(3, moment: 'b')
          .dismiss(4);
      expect(
        _pick(signals: _capSignal, records: {'card_cap_near': rec}).pick?.id,
        'card_which_card',
      );
    });

    test('split payments with no household bring Household forward', () {
      const s = NudgeSignals(
        hasCards: true,
        inHousehold: false,
        splitPayments60d: 2,
      );
      final p = _pick(signals: s).pick!;
      expect(p.id, 'card_household');
      expect(p.kind, IntroKind.contextual);
    });

    test('a card shared in a household: once, ever', () {
      const s = NudgeSignals(
        hasCards: true,
        inHousehold: true,
        sharedCap: SharedCapSignal(cardId: 'sib', title: 'SIB Cashback'),
      );
      final p = _pick(signals: s).pick!;
      expect(p.id, 'card_shared_cap');
      expect(p.moment?.body, contains('SIB Cashback'));
      final once = {
        'card_shared_cap': IntroRecord.empty.shown(_ms(_t0)).dismiss(_ms(_t0)),
      };
      expect(
        _pick(signals: s, records: once, now: _t0.add(_day * 400)).pick?.id,
        isNot('card_shared_cap'),
      );
    });
  });

  group('coming back', () {
    final everyCard = _waved([..._queue, ..._spotlights], _t0);

    test('a dismissed card returns after 21 days, not before', () {
      expect(
        _pick(records: everyCard, now: _t0.add(_day * 20)).granted,
        isFalse,
      );
      final p = _pick(records: everyCard, now: _t0.add(_day * 21)).pick!;
      expect(p.id, 'card_which_card');
      expect(p.kind, IntroKind.reintro);
    });

    test('not if the feature was opened since', () {
      final recs = {
        ...everyCard,
        'card_which_card': everyCard['card_which_card']!.open(
          _ms(_t0.add(_day)),
        ),
      };
      expect(
        _pick(records: recs, now: _t0.add(_day * 30)).pick?.id,
        'card_statements',
      );
    });

    test('fresh cards come before returning ones', () {
      final recs = Map.of(everyCard)..remove('card_backup');
      expect(
        _pick(records: recs, now: _t0.add(_day * 30)).pick?.id,
        'card_backup',
      );
    });

    test('two re-intros at most: three showings in all', () {
      var r = IntroRecord.empty;
      var t = _t0;
      for (var i = 0; i < 3; i++) {
        final d = _pick(
          records: {'card_review': r},
          now: t,
          only: ['card_review'],
        );
        expect(d.granted, isTrue, reason: 'showing ${i + 1}');
        // Shown and ignored, not put away: two dismissals in a row would
        // stop it sooner.
        r = r.shown(_ms(t));
        t = t.add(_day * 22);
      }
      expect(
        _pick(
          records: {'card_review': r},
          now: t.add(_day * 400),
          only: ['card_review'],
        ).granted,
        isFalse,
      );
    });

    test('a tapped card never returns', () {
      final r = IntroRecord.empty.shown(_ms(_t0)).tap(_ms(_t0));
      expect(
        _pick(
          records: {'card_review': r},
          now: _t0.add(_day * 400),
          only: ['card_review'],
        ).granted,
        isFalse,
      );
    });
  });

  group('Did you know', () {
    final queueSeen = _waved(_queue, _t0);

    test('only when nothing else is due', () {
      expect(_pick().pick?.kind, IntroKind.queue);
      final p = _pick(records: queueSeen, now: _t0.add(_day)).pick!;
      expect(p.id, 'card_vault');
      expect(p.kind, IntroKind.spotlight);
    });

    test('at most once every 5 days, new ones first', () {
      final shown = _t0.add(_day);
      final budget = IntroBudget.empty.spend(shown, spotlight: true);
      final recs = {
        ...queueSeen,
        'card_vault': IntroRecord.empty.shown(_ms(shown)),
      };
      expect(
        _pick(records: recs, budget: budget, now: shown.add(_day * 4)).granted,
        isFalse,
      );
      expect(
        _pick(records: recs, budget: budget, now: shown.add(_day * 5)).pick?.id,
        'card_salary_plan',
      );
    });

    test('the salary plan card waits for a salary', () {
      final recs = {
        ...queueSeen,
        'card_vault': IntroRecord.empty.shown(_ms(_t0)).tap(_ms(_t0)),
      };
      const noSalary = NudgeSignals(hasCards: true, inHousehold: false);
      expect(
        _pick(signals: noSalary, records: recs, now: _t0.add(_day)).pick?.id,
        'card_benefits',
      );
    });
  });

  group('the cards and their intros', () {
    test('every card is an intro card_<id>, in the same order', () {
      expect(
        [for (final i in homeIntros) i.id],
        [for (final n in nudges) nudgeIntroId(n.id)],
      );
      for (final i in homeIntros) {
        expect(i.surface, IntroSurface.homeCard, reason: i.id);
        expect(i.screen, homeCardScreen, reason: i.id);
        expect(i.blocking, isFalse);
        expect(i.label, isNotEmpty, reason: i.id);
        expect(AnalyticsSchema.introIds, contains(i.id));
        expect(nudgeById(nudgeIdOfIntro(i.id)!), isNotNull);
      }
    });

    test('the contextual, per-moment and spotlight cards', () {
      Intro intro(String id) => homeIntros.firstWhere((i) => i.id == id);
      expect(
        {for (final i in homeIntros.where((i) => i.contextOnly)) i.id},
        {'card_cap_near', 'card_shared_cap'},
      );
      expect(
        {for (final i in homeIntros.where((i) => i.perMoment)) i.id},
        {'card_cap_near'},
      );
      expect(
        {for (final i in homeIntros.where((i) => i.spotlight)) i.id},
        {..._spotlights},
      );
      expect(intro('card_shared_cap').maxReintros, 0);
      // Two re-intros, 21 days apart, for the rest.
      expect(intro('card_review').maxReintros, 2);
      expect(intro('card_review').reintroAfter, const Duration(days: 21));
    });

    test('every card has a unique id and a route', () {
      final ids = {for (final n in nudges) n.id};
      expect(ids.length, nudges.length);
      for (final n in nudges) {
        expect(n.route, startsWith('/'));
      }
      final ask = nudgeById('ask_pulse')!;
      // The + menu is gone: Ask Pulse is a row on Home and a choice under
      // the arrow of the button at the bottom.
      expect(ask.body, contains('Ask Pulse on Home'));
      expect(ask.body, isNot(contains('+')));
      expect(ask.needsPlus, isTrue);
      expect(
        [for (final n in nudges.where((n) => n.needsPlus)) n.id],
        ['ask_pulse'],
      );
    });

    test('the real cap card names the card and the next step', () {
      final cap = nudgeById('cap_near')!;
      final m = cap.trigger!(_capSignal)!;
      expect(m.body, contains('SIB Cashback'));
      expect(m.body, contains('Which card should I use?'));
      expect(m.key, 'sib@2026-12-01');
    });

    test('ids to and from intros', () {
      expect(nudgeIntroId('goals'), 'card_goals');
      expect(nudgeIdOfIntro('card_goals'), 'goals');
      expect(nudgeIdOfIntro('tip_home'), isNull);
      expect(nudgeById('nope'), isNull);
    });
  });

  test('old records survive a round trip through storage', () {
    final r = const NudgeRecord().shown(5, moment: 'm1').dismiss(7).tap();
    final back = NudgeRecord.decode(r.encode())!;
    expect(back.shows, 1);
    expect(back.tapped, isTrue);
    expect(back.dismissedMs, 7);
    expect(back.moments, {'m1'});
    expect(NudgeRecord.decode('not json'), isNull);
  });
}
