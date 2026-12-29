import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/analytics/gated_analytics.dart';
import 'package:pulse/core/analytics/privacy_controller.dart';
import 'package:pulse/features/tour/intro/intro_legacy.dart';
import 'package:pulse/features/tour/intro/intro_scheduler.dart';
import 'package:pulse/features/tour/intro/intro_signals.dart';
import 'package:pulse/features/tour/nudge_picker.dart';

class _Env implements IntroEnvironment {
  DateTime clock = DateTime(2026, 3, 10, 9);
  @override
  bool demo = false;
  @override
  bool sampleData = false;
  @override
  bool setUp = true;
  @override
  bool introsOff = false;
  @override
  bool walkthroughOpen = false;
  @override
  bool sheetOpen = false;
  @override
  bool keyboardOpen = false;
  void Function(AppLifecycleState)? lifecycle;
  var stopped = false;

  @override
  DateTime now() => clock;

  void advance(Duration d) => clock = clock.add(d);

  @override
  VoidCallback listenLifecycle(void Function(AppLifecycleState) onChange) {
    lifecycle = onChange;
    return () => stopped = true;
  }
}

class _Sink implements Analytics {
  final events = <AnalyticsEvent>[];
  @override
  Future<void> init() async {}
  @override
  void track(AnalyticsEvent e) => events.add(e);
  @override
  void screen(String name) {}
  @override
  void identify(String userId) {}
  @override
  void reset() {}

  List<String> get names => [for (final e in events) e.name];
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

const _cardA = Intro(id: 'card_which_card', surface: IntroSurface.homeCard);
const _cardB = Intro(id: 'card_goals', surface: IntroSurface.homeCard);
const _spot = Intro(
  id: 'card_vault',
  surface: IntroSurface.homeCard,
  spotlight: true,
);
const _walkBudget = Intro(
  id: 'walkthrough_budget',
  surface: IntroSurface.walkthrough,
  screen: '/budget',
  firstVisit: true,
);
const _walkCards = Intro(
  id: 'walkthrough_cards',
  surface: IntroSurface.walkthrough,
  screen: '/cards',
  firstVisit: true,
);
const _tipHome = Intro(
  id: 'tip_home',
  surface: IntroSurface.tip,
  screen: '/home',
  firstVisit: true,
  light: true,
);
const _tour = Intro(id: 'tour', surface: IntroSurface.walkthrough);
const _quick = Intro(
  id: 'quick_button',
  surface: IntroSurface.quickTip,
  light: true,
);
const _wealth = Intro(
  id: 'wealth_kinds',
  surface: IntroSurface.screenCard,
  screen: '/wealth',
  maxReintros: 1,
  reintroAfter: Duration(days: 30),
);

const _all = [
  _cardA,
  _cardB,
  _spot,
  _walkBudget,
  _walkCards,
  _tipHome,
  _tour,
  _quick,
  _wealth,
];

const _home = IntroRequest(screen: '/home', surface: IntroSurface.homeCard);
const _day = Duration(days: 1);

/// Five days before [_Env]'s start.
final _fiveDaysAgo = DateTime(2026, 3, 5, 9).millisecondsSinceEpoch;

class _Harness {
  _Harness({
    KvStore? kv,
    MemoryLegacyPrefs? prefs,
    _Env? env,
    List<Intro> intros = _all,
    this.signals = IntroSignals.none,
    Analytics? analytics,
  }) : kv = kv ?? MemoryKvStore(),
       prefs = prefs ?? MemoryLegacyPrefs(),
       env = env ?? _Env(),
       sink = _Sink() {
    container = ProviderContainer(
      overrides: [
        introEnvironmentProvider.overrideWithValue(this.env),
        introKvProvider.overrideWithValue(this.kv),
        introLegacyPrefsProvider.overrideWithValue(this.prefs),
        introRegistryProvider.overrideWithValue(intros),
        introSignalsProvider.overrideWith((ref) => signals),
        analyticsProvider.overrideWithValue(analytics ?? sink),
      ],
    );
  }

  final KvStore kv;
  final MemoryLegacyPrefs prefs;
  final _Env env;
  final _Sink sink;
  IntroSignals signals;
  late final ProviderContainer container;

  IntroController get c => container.read(introProvider.notifier);
  Map<String, String> get data => (kv as MemoryKvStore).data;

  Future<IntroController> ready() async {
    final ctl = c;
    await ctl.ready;
    await pumpEventQueue();
    return ctl;
  }

  void setSignals(IntroSignals s) {
    signals = s;
    container.invalidate(introSignalsProvider);
  }

  /// A restart on the same storage, [after] later.
  _Harness restart({Duration after = Duration.zero}) {
    container.dispose();
    final e = _Env()..clock = env.clock.add(after);
    return _Harness(kv: kv, prefs: prefs, env: e, signals: signals);
  }

  /// Away from the app for [d], then back.
  void away(Duration d) {
    env.lifecycle!(AppLifecycleState.inactive);
    env.lifecycle!(AppLifecycleState.hidden);
    env.lifecycle!(AppLifecycleState.paused);
    env.advance(d);
    env.lifecycle!(AppLifecycleState.inactive);
    env.lifecycle!(AppLifecycleState.resumed);
  }

  /// Grants, shows and answers one intro for [r].
  IntroPick showOne(IntroRequest r, {bool dismiss = true}) {
    final p = c.requestSlot(r)!;
    c.markShown(p.id);
    if (dismiss) c.markDismissed(p.id);
    return p;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('loading', () {
    test('asks nothing until stored records are read', () async {
      final h = _Harness();
      expect(h.c.decide(_home).outcome, IntroOutcome.loading);
      expect(h.c.isBlockingSlotAvailable(screen: '/budget'), isFalse);
      await h.ready();
      expect(h.c.decide(_home).granted, isTrue);
    });

    test('unreadable storage: quiet, but a replay still opens', () async {
      final h = _Harness(kv: _Throwing());
      final c = await h.ready();
      expect(c.storageFailed, isTrue);
      expect(h.container.read(introProvider).storageFailed, isTrue);
      expect(c.decide(_home).outcome, IntroOutcome.storageFailed);
      expect(
        c.decide(const IntroRequest(screen: '/budget')).outcome,
        IntroOutcome.storageFailed,
      );
      final p = c.requestSlot(const IntroRequest.replay('walkthrough_budget'));
      expect(p?.kind, IntroKind.prompted);
    });

    test('unreadable quick-button pref: quiet too', () async {
      final h = _Harness(prefs: _ThrowingPrefs());
      final c = await h.ready();
      expect(c.decide(_home).outcome, IntroOutcome.storageFailed);
    });

    test('stops following the lifecycle when disposed', () async {
      final h = _Harness();
      await h.ready();
      h.container.dispose();
      expect(h.env.stopped, isTrue);
    });
  });

  group('never', () {
    final cases = <IntroOutcome, void Function(_Env)>{
      IntroOutcome.demo: (e) => e.demo = true,
      IntroOutcome.sampleData: (e) => e.sampleData = true,
      IntroOutcome.notSetUp: (e) => e.setUp = false,
      IntroOutcome.remoteOff: (e) => e.introsOff = true,
      IntroOutcome.walkthroughOpen: (e) => e.walkthroughOpen = true,
      IntroOutcome.sheetOpen: (e) => e.sheetOpen = true,
      IntroOutcome.keyboardOpen: (e) => e.keyboardOpen = true,
    };
    for (final e in cases.entries) {
      test('${e.key.name}: nothing, not even a light tip', () async {
        final h = _Harness();
        final c = await h.ready();
        e.value(h.env);
        expect(c.decide(_home).outcome, e.key);
        expect(c.decide(const IntroRequest(screen: '/home')).outcome, e.key);
        expect(c.isBlockingSlotAvailable(screen: '/budget'), isFalse);
        expect(c.lock.introUp, isFalse);
      });
    }

    test('an important prompt holds every intro until released', () async {
      final h = _Harness();
      final c = await h.ready();
      final hold = c.holdPrompt('locked_statement');
      expect(c.lock.promptHeld, isTrue);
      expect(c.lock.any, isTrue);
      expect(c.decide(_home).outcome, IntroOutcome.promptOpen);
      final second = c.holdPrompt('permission');
      hold.release();
      hold.release();
      expect(c.decide(_home).outcome, IntroOutcome.promptOpen);
      second.release();
      expect(c.lock.promptHeld, isFalse);
      expect(c.decide(_home).granted, isTrue);
      await pumpEventQueue();
      expect(h.container.read(introProvider).lock.holds, 0);
    });

    test('a covered surface asks for nothing', () async {
      final h = _Harness();
      final c = await h.ready();
      expect(
        c
            .decide(
              const IntroRequest(
                screen: '/home',
                surface: IntroSurface.homeCard,
                covered: true,
              ),
            )
            .outcome,
        IntroOutcome.covered,
      );
    });
  });

  group('the slot and the prompt lock', () {
    test('a grant reserves the slot: a second intro waits', () async {
      final h = _Harness();
      final c = await h.ready();
      final p = c.requestSlot(_home)!;
      expect(p.id, 'card_which_card');
      expect(c.lock.introId, 'card_which_card');
      expect(c.lock.shown, isFalse);
      expect(
        c.decide(const IntroRequest(screen: '/budget')).outcome,
        IntroOutcome.introUp,
      );
      expect(c.isBlockingSlotAvailable(screen: '/budget'), isFalse);
    });

    test('promptLock and the state follow, after the build', () async {
      final h = _Harness();
      final c = await h.ready();
      final seen = <IntroLock>[];
      c.promptLock.addListener(() => seen.add(c.promptLock.value));
      final p = c.requestSlot(_walkBudgetRequest)!;
      expect(c.promptLock.value.introUp, isFalse, reason: 'not mid-build');
      await pumpEventQueue();
      expect(c.promptLock.value.walkthroughUp, isTrue);
      expect(h.container.read(introProvider).lock.introId, p.id);
      c.markShown(p.id);
      c.markTapped(p.id);
      await pumpEventQueue();
      expect(c.promptLock.value.any, isFalse);
      expect(seen.last, IntroLock.none);
    });

    test('released before shown: nothing is counted', () async {
      final h = _Harness();
      final c = await h.ready();
      final p = c.requestSlot(_home)!;
      c.release(p.id);
      expect(c.lock.introUp, isFalse);
      expect(c.session.shown, 0);
      expect(c.budget.countOn(h.env.clock), 0);
      expect(c.record(p.id), const IntroRecord());
      expect(h.sink.events, isEmpty);
      expect(c.requestSlot(_home)?.id, p.id, reason: 'still due');
    });

    test('a replay the person asked for takes over from a card', () async {
      final h = _Harness();
      final c = await h.ready();
      final p = c.requestSlot(_home)!;
      c.markShown(p.id);
      final r = c.requestSlot(const IntroRequest.replay('walkthrough_cards'));
      expect(r?.kind, IntroKind.prompted);
      expect(c.lock.introId, 'walkthrough_cards');
    });

    test('but not from an open walkthrough', () async {
      final h = _Harness();
      final c = await h.ready();
      final p = c.requestSlot(_walkBudgetRequest)!;
      c.markShown(p.id);
      expect(
        c.decide(const IntroRequest.replay('walkthrough_cards')).outcome,
        IntroOutcome.introUp,
      );
    });

    test('release of another id does nothing', () async {
      final h = _Harness();
      final c = await h.ready();
      c.requestSlot(_home);
      c.release('card_goals');
      expect(c.lock.introId, 'card_which_card');
    });

    test('a grant not shown in 30 s is given back by itself', () async {
      final h = _Harness();
      final c = await h.ready();
      c.requestSlot(_home);
      h.env.advance(const Duration(seconds: 30));
      expect(c.decide(_walkBudgetRequest).outcome, IntroOutcome.introUp);
      h.env.advance(const Duration(seconds: 1));
      expect(c.requestSlot(_walkBudgetRequest)?.id, 'walkthrough_budget');
    });

    test('a shown intro keeps the slot until answered', () async {
      final h = _Harness();
      final c = await h.ready();
      final p = c.requestSlot(_home)!;
      c.markShown(p.id);
      h.env.advance(const Duration(minutes: 5));
      expect(c.decide(_walkBudgetRequest).outcome, IntroOutcome.introUp);
      c.markDismissed(p.id);
      expect(c.lock.introUp, isFalse);
    });

    test('marking shown twice counts once', () async {
      final h = _Harness();
      final c = await h.ready();
      final p = c.requestSlot(_home)!;
      c.markShown(p.id);
      c.markShown(p.id);
      expect(c.record(p.id).shows, 1);
      expect(c.budget.countOn(h.env.clock), 1);
      expect(h.sink.names, ['intro_shown']);
    });
  });

  group('budgets', () {
    test('one intro per session, then the next session', () async {
      final h = _Harness();
      final c = await h.ready();
      h.showOne(_home);
      expect(c.session.shown, 1);
      expect(c.decide(_home).outcome, IntroOutcome.sessionUsed);
      expect(
        c.decide(_walkBudgetRequest).outcome,
        IntroOutcome.sessionUsed,
        reason: 'never two in one session',
      );
      // Away 29 minutes: the same session.
      h.away(const Duration(minutes: 29));
      expect(c.session.index, 1);
      expect(c.decide(_walkBudgetRequest).outcome, IntroOutcome.sessionUsed);
      // Away 30 minutes: a new session; the first visit may use the second
      // daily slot, a card may not.
      h.away(const Duration(minutes: 30));
      expect(c.session.index, 2);
      expect(c.session.shown, 0);
      expect(c.decide(_home).outcome, IntroOutcome.dayUsed);
      expect(c.requestSlot(_walkBudgetRequest)?.kind, IntroKind.firstVisit);
    });

    test('notification shade or app switcher is not "away"', () async {
      final h = _Harness();
      final c = await h.ready();
      h.showOne(_home);
      h.env.lifecycle!(AppLifecycleState.inactive);
      h.env.advance(const Duration(hours: 2));
      h.env.lifecycle!(AppLifecycleState.resumed);
      expect(c.session.index, 1);
    });

    test('two a day at most, then tomorrow', () async {
      final h = _Harness();
      final c = await h.ready();
      h.showOne(_home);
      h.away(const Duration(hours: 1));
      final w = h.showOne(_walkBudgetRequest);
      expect(w.kind, IntroKind.firstVisit);
      h.away(const Duration(hours: 1));
      expect(c.decide(_walkCardsRequest).outcome, IntroOutcome.dayUsed);
      expect(c.isBlockingSlotAvailable(screen: '/cards'), isFalse);
      h.env.clock = DateTime(2026, 3, 11, 0, 5);
      h.away(const Duration(minutes: 31));
      expect(c.isBlockingSlotAvailable(screen: '/cards'), isTrue);
      expect(c.requestSlot(_home)?.id, 'card_goals');
    });

    test('no Home card on the day a walkthrough ran', () async {
      final h = _Harness();
      final c = await h.ready();
      h.showOne(_walkBudgetRequest, dismiss: false);
      c.markTapped('walkthrough_budget');
      h.away(const Duration(hours: 3));
      expect(c.decide(_home).outcome, IntroOutcome.dayUsed);
    });

    test('a blocking walkthrough is counted as such', () async {
      final h = _Harness();
      final c = await h.ready();
      h.showOne(_walkBudgetRequest);
      expect(c.session.blockingShown, 1);
      expect(c.isBlockingSlotAvailable(screen: '/cards'), isFalse);
    });

    test('light tips and replays use no budget', () async {
      final h = _Harness();
      final c = await h.ready();
      final tip = h.showOne(const IntroRequest(screen: '/home'));
      expect(tip.id, 'tip_home');
      final r = h.showOne(const IntroRequest.replay('walkthrough_cards'));
      expect(r.kind, IntroKind.prompted);
      expect(c.session.shown, 0);
      expect(c.budget.countOn(h.env.clock), 0);
      expect(c.record('walkthrough_cards').shows, 1);
      expect(c.requestSlot(_home)?.id, 'card_which_card');
    });

    test('a light tip shows even after the day\'s intros', () async {
      final h = _Harness();
      final c = await h.ready();
      h.showOne(_home);
      expect(
        c.requestSlot(const IntroRequest(screen: '/home'))?.id,
        'tip_home',
      );
    });

    test('the day and the spotlight survive a restart', () async {
      var h = _Harness();
      var c = await h.ready();
      h.showOne(_home);
      await pumpEventQueue();
      h = h.restart(after: const Duration(hours: 1));
      c = await h.ready();
      expect(c.budget.countOn(h.env.clock), 1);
      expect(c.session.index, 1, reason: 'a cold start is a new session');
      expect(c.decide(_home).outcome, IntroOutcome.dayUsed);
    });

    test('isBlockingSlotAvailable without a screen (no first visit)', () async {
      final h = _Harness();
      final c = await h.ready();
      expect(c.isBlockingSlotAvailable(), isTrue);
      expect(c.isBlockingSlotAvailable(covered: true), isFalse);
      h.showOne(const IntroRequest.replay('walkthrough_cards'));
      expect(c.isBlockingSlotAvailable(), isTrue, reason: 'replays are free');
    });
  });

  group('answers', () {
    test('tapped: never again', () async {
      final h = _Harness();
      final c = await h.ready();
      final p = c.requestSlot(_home)!;
      c.markShown(p.id);
      c.markTapped(p.id);
      expect(c.record(p.id).tapped, isTrue);
      await pumpEventQueue();
      final h2 = h.restart(after: const Duration(days: 90));
      final c2 = await h2.ready();
      expect(c2.record(p.id).tapped, isTrue);
      expect(c2.requestSlot(_home)?.id, 'card_goals');
    });

    test('dismissed: back after 21 days, twice at most', () async {
      final intros = [_cardA];
      final h = _Harness(intros: intros);
      final c = await h.ready();
      h.showOne(_home);
      for (final wait in [20, 1]) {
        h.env.advance(Duration(days: wait));
        h.away(const Duration(hours: 1));
      }
      // 21 days on, but two dismissals in a row would stop it: dismissed
      // once, so it comes back.
      final back = c.requestSlot(_home)!;
      expect(back.kind, IntroKind.reintro);
      c.markShown(back.id);
      c.release(back.id); // ignored this time
      h.env.advance(const Duration(days: 21));
      h.away(const Duration(hours: 1));
      final again = c.requestSlot(_home)!;
      expect(again.kind, IntroKind.reintro);
      c.markShown(again.id);
      c.release(again.id);
      h.env.advance(const Duration(days: 60));
      h.away(const Duration(hours: 1));
      expect(c.decide(_home).outcome, IntroOutcome.nothingDue);
      expect(c.record(back.id).shows, 3);
    });

    test('two dismissals in a row: stops', () async {
      final h = _Harness(intros: [_cardA]);
      final c = await h.ready();
      h.showOne(_home);
      h.env.advance(const Duration(days: 22));
      h.away(const Duration(hours: 1));
      h.showOne(_home);
      expect(c.record('card_which_card').dismissStreak, 2);
      h.env.advance(const Duration(days: 60));
      h.away(const Duration(hours: 1));
      expect(c.decide(_home).outcome, IntroOutcome.nothingDue);
    });

    test('opened by the person since: no re-intro', () async {
      final h = _Harness(intros: [_cardA]);
      final c = await h.ready();
      h.showOne(_home);
      h.env.advance(_day);
      c.markOpened('card_which_card');
      h.env.advance(const Duration(days: 30));
      h.away(const Duration(hours: 1));
      expect(c.decide(_home).outcome, IntroOutcome.nothingDue);
    });

    test('used, as measured from data: stops for good', () async {
      final h = _Harness();
      final c = await h.ready();
      h.setSignals(const IntroSignals(used: {'card_which_card'}));
      expect(c.requestSlot(_home)?.id, 'card_goals');
      expect(c.record('card_which_card').used, isTrue);
      expect(
        h.sink.names,
        isNot(contains('intro_used')),
        reason: 'never shown: not an intro measurement',
      );
    });

    test('used after it was shown: intro_used once', () async {
      final h = _Harness();
      final c = await h.ready();
      final p = h.showOne(_home);
      c.markUsed(p.id);
      c.markUsed(p.id);
      expect(h.sink.names.where((n) => n == 'intro_used'), hasLength(1));
      h.env.advance(const Duration(days: 60));
      h.away(const Duration(hours: 1));
      expect(c.requestSlot(_home)?.id, 'card_goals');
    });

    test('used while on screen frees the slot', () async {
      final h = _Harness();
      final c = await h.ready();
      final p = c.requestSlot(_home)!;
      c.markShown(p.id);
      c.markUsed(p.id);
      expect(c.lock.introUp, isFalse);
    });
  });

  group('analytics (consent respected)', () {
    test('shown, tapped, dismissed and used carry id, kind, surface', () async {
      final h = _Harness();
      final c = await h.ready();
      final p = c.requestSlot(_walkBudgetRequest)!;
      c.markShown(p.id);
      c.markDismissed(p.id);
      h.away(const Duration(hours: 1));
      h.env.advance(const Duration(days: 1));
      h.away(const Duration(hours: 1));
      final q = c.requestSlot(_home)!;
      c.markShown(q.id);
      c.markTapped(q.id);
      c.markUsed('walkthrough_budget');
      expect(h.sink.names, [
        'intro_shown',
        'intro_dismissed',
        'intro_shown',
        'intro_tapped',
        'intro_used',
      ]);
      expect(
        [for (final e in h.sink.events) e.properties],
        [
          {
            'intro': 'walkthrough_budget',
            'kind': 'first_visit',
            'surface': 'walkthrough',
          },
          {
            'intro': 'walkthrough_budget',
            'kind': 'first_visit',
            'surface': 'walkthrough',
          },
          {'intro': 'card_which_card', 'kind': 'queue', 'surface': 'home_card'},
          {'intro': 'card_which_card', 'kind': 'queue', 'surface': 'home_card'},
          {'intro': 'walkthrough_budget', 'surface': 'walkthrough'},
        ],
      );
    });

    test('nothing leaves the phone with sharing off', () async {
      final sink = _Sink();
      final privacy = PrivacyController(MemoryKvStore());
      final gate = GatedAnalytics(sink, privacy);
      final h = _Harness(analytics: gate);
      await h.ready();
      h.showOne(_home);
      expect(sink.events, isEmpty);
      privacy.setSharing(true);
      await pumpEventQueue();
      h.away(const Duration(hours: 1));
      h.showOne(_walkBudgetRequest);
      expect(sink.names, ['intro_shown', 'intro_dismissed']);
      expect(sink.events.first.properties, {
        'intro': 'walkthrough_budget',
        'kind': 'first_visit',
        'surface': 'walkthrough',
      });
    });
  });

  group('upgrade from the tester build', () {
    Future<_Harness> withOldKeys() async {
      final kv = MemoryKvStore();
      kv.data.addAll({
        'tour.seen': '1',
        'tips.seen.home': '1',
        'coach.seen.budget': '1',
        'nudge.rec.which_card': NudgeRecord(
          shows: 2,
          lastShownMs: _fiveDaysAgo,
          dismissedMs: _fiveDaysAgo + 1000,
          dismissStreak: 1,
        ).encode(),
        'nudge.seen.goals': '1',
        'nudge.opened.vault': '3000',
        'intro.wealth_kinds': jsonEncode({'n': 1, 'a': _fiveDaysAgo}),
      });
      final prefs = MemoryLegacyPrefs()..data['quick_button_coach_seen'] = true;
      return _Harness(kv: kv, prefs: prefs);
    }

    test('every old key becomes a record', () async {
      final h = await withOldKeys();
      final c = await h.ready();
      final now = h.env.clock.millisecondsSinceEpoch;
      expect(c.record('tour'), IntroRecord(shows: 1, lastShownMs: now));
      expect(c.record('tip_home'), IntroRecord(shows: 1, lastShownMs: now));
      expect(
        c.record('walkthrough_budget'),
        IntroRecord(shows: 1, lastShownMs: now),
      );
      expect(
        c.record('card_which_card'),
        IntroRecord(
          shows: 2,
          lastShownMs: _fiveDaysAgo,
          dismissedMs: _fiveDaysAgo + 1000,
          dismissStreak: 1,
        ),
      );
      expect(c.record('card_goals'), IntroRecord(shows: 1, lastShownMs: now));
      expect(c.record('card_vault'), const IntroRecord(openedMs: 3000));
      expect(c.record('quick_button'), IntroRecord(shows: 1, lastShownMs: now));
      expect(
        c.record('wealth_kinds'),
        IntroRecord(shows: 1, lastShownMs: _fiveDaysAgo),
      );
      expect(c.record('walkthrough_cards'), const IntroRecord());
    });

    test('nothing already seen is replayed', () async {
      final h = await withOldKeys();
      final c = await h.ready();
      expect(c.decide(_walkBudgetRequest).outcome, IntroOutcome.nothingDue);
      expect(
        c
            .decide(
              const IntroRequest(screen: '/home', surface: IntroSurface.tip),
            )
            .outcome,
        IntroOutcome.nothingDue,
        reason: 'the Home tip was seen',
      );
      expect(
        c.decide(const IntroRequest.forIntro('quick_button')).outcome,
        IntroOutcome.nothingDue,
      );
      expect(
        c
            .decide(
              const IntroRequest(
                screen: '/wealth',
                surface: IntroSurface.screenCard,
              ),
            )
            .outcome,
        IntroOutcome.nothingDue,
        reason: 'the Wealth intro waits its own 30 days',
      );
      // Only what was never shown is due: the Cards walkthrough, and the
      // vault spotlight (its screen was opened, but it was never shown).
      final w = c.requestSlot(_walkCardsRequest)!;
      expect(w.id, 'walkthrough_cards');
      c.release(w.id);
      final p = c.requestSlot(_home)!;
      expect(p.id, 'card_vault');
      expect(p.kind, IntroKind.spotlight);
    });

    test('a re-intro waits its full gap from the upgrade', () async {
      final h = await withOldKeys();
      await h.ready();
      final h2 = h.restart(after: const Duration(days: 20));
      final c2 = await h2.ready();
      expect(c2.decide(_walkBudgetRequest).outcome, IntroOutcome.nothingDue);
      final h3 = h2.restart(after: const Duration(days: 1));
      final c3 = await h3.ready();
      expect(c3.requestSlot(_walkBudgetRequest)?.kind, IntroKind.reintro);
    });

    test('the records are written once; old keys are left alone', () async {
      final h = await withOldKeys();
      final before = Map.of(h.data);
      await h.ready();
      await pumpEventQueue();
      for (final e in before.entries) {
        expect(h.data[e.key], e.value, reason: '${e.key} untouched');
      }
      expect(h.prefs.data, {'quick_button_coach_seen': true});
      final written = {
        for (final k in h.data.keys)
          if (k.startsWith('intro.rec.')) k,
      };
      expect(written, {
        'intro.rec.tour',
        'intro.rec.tip_home',
        'intro.rec.walkthrough_budget',
        'intro.rec.card_which_card',
        'intro.rec.card_goals',
        'intro.rec.card_vault',
        'intro.rec.quick_button',
        'intro.rec.wealth_kinds',
      });
      final stamped = h.data['intro.rec.tour'];
      final h2 = h.restart(after: const Duration(days: 3));
      await h2.ready();
      await pumpEventQueue();
      expect(h2.data['intro.rec.tour'], stamped, reason: 'stamped once');
    });

    test('a fresh install writes nothing at start', () async {
      final h = _Harness();
      await h.ready();
      await pumpEventQueue();
      expect(h.data, isEmpty);
      expect(h.prefs.data, isEmpty);
    });

    test('old keys written after the upgrade still count (merge)', () async {
      final h = _Harness();
      final c = await h.ready();
      h.showOne(_home);
      await pumpEventQueue();
      // The old Home card code still runs this release and shows it again.
      h.data['nudge.rec.which_card'] = const NudgeRecord(
        shows: 2,
        lastShownMs: 999999999999999,
        tapped: true,
      ).encode();
      expect(c.record('card_which_card').tapped, isFalse);
      final h2 = h.restart();
      final c2 = await h2.ready();
      expect(c2.record('card_which_card').shows, 2);
      expect(c2.record('card_which_card').tapped, isTrue);
    });

    test('a Home card shown earlier today uses today\'s slot', () async {
      final kv = MemoryKvStore();
      final env = _Env();
      kv.data['nudge.last'] =
          '${env.clock.subtract(const Duration(hours: 2)).millisecondsSinceEpoch}';
      kv.data['nudge.spotlight'] = '123';
      final h = _Harness(kv: kv, env: env);
      final c = await h.ready();
      expect(c.budget.countOn(env.clock), 1);
      expect(c.budget.spotMs, 123);
      expect(c.decide(_home).outcome, IntroOutcome.dayUsed);
      await pumpEventQueue();
      expect(IntroBudget.decode(kv.data['intro.budget'])!.count, 1);
    });

    test('a newer spotlight from the old cards is kept', () async {
      final kv = MemoryKvStore();
      kv.data['intro.budget'] = const IntroBudget(spotMs: 100).encode();
      kv.data['nudge.spotlight'] = '500';
      final h = _Harness(kv: kv);
      final c = await h.ready();
      expect(c.budget.spotMs, 500);
    });
  });

  group('keeps writing the old keys (one release)', () {
    test('walkthrough, tip and tour flags when shown', () async {
      final h = _Harness();
      final c = await h.ready();
      h.showOne(_walkBudgetRequest);
      h.showOne(const IntroRequest(screen: '/home'));
      h.showOne(const IntroRequest.replay('tour'));
      await pumpEventQueue();
      expect(h.data['coach.seen.budget'], '1');
      expect(h.data['tips.seen.home'], '1');
      expect(h.data['tour.seen'], '1');
      expect(c.record('tour').shows, 1);
    });

    test('Home cards: record, opened, last, spotlight', () async {
      final h = _Harness();
      final c = await h.ready();
      final p = c.requestSlot(_home)!;
      c.markShown(p.id);
      c.markTapped(p.id);
      await pumpEventQueue();
      final n = NudgeRecord.decode(h.data['nudge.rec.which_card'])!;
      expect(n.shows, 1);
      expect(n.tapped, isTrue);
      final now = h.env.clock.millisecondsSinceEpoch;
      expect(h.data['nudge.opened.which_card'], '$now');
      expect(h.data['nudge.last'], '$now');
      expect(h.data.containsKey('nudge.spotlight'), isFalse);
    });

    test('a spotlight writes nudge.spotlight', () async {
      final h = _Harness(intros: [_spot]);
      final c = await h.ready();
      final p = c.requestSlot(_home)!;
      expect(p.kind, IntroKind.spotlight);
      c.markShown(p.id);
      await pumpEventQueue();
      expect(
        h.data['nudge.spotlight'],
        '${h.env.clock.millisecondsSinceEpoch}',
      );
      expect(c.budget.spotMs, h.env.clock.millisecondsSinceEpoch);
    });

    test('a used card reads as tapped in the old build', () async {
      final h = _Harness();
      final c = await h.ready();
      c.markUsed('card_goals');
      await pumpEventQueue();
      expect(NudgeRecord.decode(h.data['nudge.rec.goals'])!.tapped, isTrue);
      expect(h.data['intro.rec.card_goals'], contains('"u"'));
    });

    test('quick button and Wealth intro', () async {
      final h = _Harness();
      final c = await h.ready();
      h.showOne(const IntroRequest.forIntro('quick_button'));
      h.away(const Duration(hours: 1));
      h.showOne(
        const IntroRequest(screen: '/wealth', surface: IntroSurface.screenCard),
      );
      await pumpEventQueue();
      expect(h.prefs.data['quick_button_coach_seen'], isTrue);
      expect(jsonDecode(h.data['intro.wealth_kinds']!), {
        'n': 1,
        'a': h.env.clock.millisecondsSinceEpoch,
      });
      expect(c.record('wealth_kinds').shows, 1);
    });

    test('write failures keep the answer in memory', () async {
      final kv = _FailWrites();
      final h = _Harness(kv: kv);
      final c = await h.ready();
      final p = c.requestSlot(_home)!;
      c.markShown(p.id);
      c.markTapped(p.id);
      await pumpEventQueue();
      expect(c.record(p.id).tapped, isTrue);
      expect(c.requestSlot(_home), isNull, reason: 'session used');
    });
  });

  group('reset (Settings)', () {
    test('forgets showings, keeps tapped and used, clears old keys', () async {
      final kv = MemoryKvStore()
        ..data.addAll({
          'tour.seen': '1',
          'coach.seen.budget': '1',
          'tips.seen.home': '1',
          'nudge.rec.which_card': const NudgeRecord(
            shows: 1,
            tapped: true,
          ).encode(),
          'nudge.seen.goals': '1',
        });
      final h = _Harness(kv: kv);
      final c = await h.ready();
      c.markUsed('walkthrough_cards');
      await c.resetSeen();
      expect(c.record('walkthrough_budget'), const IntroRecord());
      expect(c.record('card_which_card').tapped, isTrue);
      expect(c.record('walkthrough_cards').used, isTrue);
      expect(c.record('tour').shows, 1, reason: 'the opening tour is kept');
      expect(kv.data.containsKey('coach.seen.budget'), isFalse);
      expect(kv.data.containsKey('tips.seen.home'), isFalse);
      expect(kv.data.containsKey('nudge.seen.goals'), isFalse);
      expect(kv.data['tour.seen'], '1');
      // A restart does not bring the old "seen" back.
      final h2 = h.restart();
      final c2 = await h2.ready();
      expect(c2.record('walkthrough_budget').seen, isFalse);
      expect(c2.record('card_which_card').tapped, isTrue);
      expect(c2.requestSlot(_walkBudgetRequest)?.kind, IntroKind.firstVisit);
    });

    test('only the ids given', () async {
      final kv = MemoryKvStore()
        ..data.addAll({'coach.seen.budget': '1', 'coach.seen.cards': '1'});
      final h = _Harness(kv: kv);
      final c = await h.ready();
      await c.resetSeen(ids: ['walkthrough_cards']);
      expect(c.record('walkthrough_cards').seen, isFalse);
      expect(c.record('walkthrough_budget').seen, isTrue);
    });
  });

  group('sessions', () {
    test(
      'a cold start is session 1; each 30-minute absence adds one',
      () async {
        final h = _Harness();
        final c = await h.ready();
        expect(c.session.index, 1);
        h.away(const Duration(minutes: 45));
        h.away(const Duration(minutes: 5));
        h.away(const Duration(hours: 8));
        expect(c.session.index, 3);
        await pumpEventQueue();
        expect(h.container.read(introProvider).session.index, 3);
      },
    );

    test('a card left on screen does not hold the next session', () async {
      final h = _Harness();
      final c = await h.ready();
      final p = c.requestSlot(_home)!;
      c.markShown(p.id);
      h.away(const Duration(hours: 1));
      expect(c.lock.introUp, isFalse);
    });

    test('an open walkthrough still holds it', () async {
      final h = _Harness();
      final c = await h.ready();
      final p = c.requestSlot(_walkBudgetRequest)!;
      c.markShown(p.id);
      h.away(const Duration(hours: 1));
      expect(c.lock.walkthroughUp, isTrue);
    });
  });
}

const _walkBudgetRequest = IntroRequest(
  screen: '/budget',
  surface: IntroSurface.walkthrough,
);
const _walkCardsRequest = IntroRequest(
  screen: '/cards',
  surface: IntroSurface.walkthrough,
);

class _ThrowingPrefs extends MemoryLegacyPrefs {
  @override
  Future<bool?> readBool(String key) => Future.error(StateError('no prefs'));
}

class _FailWrites extends MemoryKvStore {
  @override
  Future<void> write(String key, String value) =>
      Future.error(StateError('disk full'));
}
