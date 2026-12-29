// The Home card controller on the intro scheduler (#663).
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/features/tour/intro/intro_scheduler.dart';
import 'package:pulse/features/tour/intro/intro_signals.dart';
import 'package:pulse/features/tour/nudges.dart';

import 'home_card_harness.dart';

final _t0 = DateTime(2027, 1, 10, 9);
const _day = Duration(days: 1);

/// Seen the opening tour: cards may come.
MemoryKvStore _toured() => MemoryKvStore()..data['tour.seen'] = '1';

void main() {
  var now = _t0;
  setUp(() {
    now = _t0;
    AppClock.source = () => now;
  });
  tearDown(() => AppClock.source = DateTime.now);

  /// Shows the card the controller picks, as Home does, and returns it.
  NudgePick? showNext(NudgeController n) {
    final p = n.current();
    if (p != null) n.shown(p.id);
    return p;
  }

  test('nothing is offered until the intro tour has been seen', () async {
    final c = await openApp(MemoryKvStore());
    expect(c.read(nudgeProvider.notifier).current(), isNull);
    expect(c.read(nudgeProvider.notifier).peek(), isNull);
  });

  test('never on sample data, in the demo or before setup', () async {
    for (final env in [
      CardEnv()..sampleData = true,
      CardEnv()..demo = true,
      CardEnv()..setUp = false,
    ]) {
      final c = await openApp(_toured(), env: env);
      expect(c.read(nudgeProvider.notifier).current(), isNull);
    }
  });

  test('one card a session, the same one until it is answered', () async {
    final kv = _toured();
    final sink = EventSink();
    final c = await openApp(kv, analytics: sink);
    final n = c.read(nudgeProvider.notifier);
    // No cards in this ledger: Which card does not apply, so Statements is
    // first. Salary is a setup step, not a card.
    final first = showNext(n);
    expect(first?.id, 'statements');
    expect(n.current()?.id, 'statements');
    await settle();
    expect(kv.data['intro.rec.card_statements'], contains('"n":1'));
    // Older builds' keys stay in step for one release.
    expect(kv.data['nudge.rec.statements'], contains('"n":1'));
    expect(kv.data['nudge.last'], '${_t0.millisecondsSinceEpoch}');
    expect(sink.names, ['intro_shown']);
    expect(sink.events.single.properties['intro'], 'card_statements');
    expect(sink.events.single.properties['surface'], 'home_card');
    expect(c.read(nudgeProvider).records['statements']?.shows, 1);
  });

  test('after one is put away the next waits for the next day', () async {
    final kv = _toured();
    var c = await openApp(kv);
    var n = c.read(nudgeProvider.notifier);
    showNext(n);
    await settle();
    await n.dismissed('statements');
    await settle();
    // Same session: nothing new.
    expect(n.current(), isNull);
    // A new open later today: today's intro is used.
    now = _t0.add(const Duration(hours: 5));
    c = await openApp(kv);
    expect(c.read(nudgeProvider.notifier).current(), isNull);
    // Tomorrow: the next one.
    now = _t0.add(_day);
    c = await openApp(kv);
    n = c.read(nudgeProvider.notifier);
    expect(n.current()?.id, 'review');
  });

  test('no Home card on the day a walkthrough ran', () async {
    final kv = _toured();
    var c = await openApp(kv);
    final intros = c.read(introProvider.notifier);
    // What the Home walkthrough does once it is on screen.
    expect(intros.isBlockingSlotAvailable(screen: '/home'), isTrue);
    intros.markShown('walkthrough_home', kind: IntroKind.firstVisit);
    intros.markDismissed('walkthrough_home');
    await settle();
    expect(c.read(nudgeProvider.notifier).peek(), isNull);
    expect(c.read(nudgeProvider.notifier).current(), isNull);
    // Later the same day, a new open: still none.
    now = _t0.add(const Duration(hours: 8));
    c = await openApp(kv);
    expect(c.read(nudgeProvider.notifier).current(), isNull);
    // The next day the queue goes on.
    now = _t0.add(_day);
    c = await openApp(kv);
    expect(c.read(nudgeProvider.notifier).current()?.id, 'statements');
  });

  test('nothing while a walkthrough is open', () async {
    final env = CardEnv()..walkthroughOpen = true;
    final c = await openApp(_toured(), env: env);
    expect(c.read(nudgeProvider.notifier).current(), isNull);
    env.walkthroughOpen = false;
    expect(c.read(nudgeProvider.notifier).current()?.id, 'statements');
  });

  test('a cap nearly used jumps the queue, once per card per cycle', () async {
    final kv = _toured();
    var c = await openApp(kv, caps: [nearCap()]);
    final n = c.read(nudgeProvider.notifier);
    expect(n.peek()?.contextual, isTrue);
    final p = showNext(n)!;
    expect(p.id, 'cap_near');
    expect(p.body, contains('SIB Cashback'));
    await settle();
    await n.tapped('cap_near');
    // Next day, same cycle: the queue again.
    now = _t0.add(_day);
    c = await openApp(kv, caps: [nearCap()]);
    expect(c.read(nudgeProvider.notifier).current()?.id, 'statements');
  });

  test('a tapped card never returns; an unused one comes back twice, '
      '21 days apart', () async {
    final kv = _toured();
    var c = await openApp(kv);
    var n = c.read(nudgeProvider.notifier);
    expect(showNext(n)?.id, 'statements');
    await settle();
    await n.tapped('statements');
    await settle();
    final shown = <String>[];
    for (var d = 1; d <= 120; d++) {
      now = _t0.add(_day * d);
      c = await openApp(kv);
      n = c.read(nudgeProvider.notifier);
      final p = showNext(n);
      if (p == null) continue;
      shown.add(p.id);
      await settle();
      await n.dismissed(p.id);
      await settle();
    }
    expect(shown, isNot(contains('statements')));
    // Two dismissals in a row stop a card, so a dismissed card returns
    // once; one that is only ignored returns twice (see nudge_picker_test).
    expect(shown.where((id) => id == 'review').length, 2);
    for (final id in shown.toSet()) {
      expect(
        shown.where((x) => x == id).length,
        lessThanOrEqualTo(3),
        reason: id,
      );
    }
    // The spotlight came once the queue had nothing new.
    expect(shown, contains('vault'));
    expect(shown.indexOf('vault'), greaterThan(shown.indexOf('backup')));
  });

  test('the Ask card stops once Ask is used', () async {
    // Every queue card before Ask is already tapped.
    MemoryKvStore store() {
      final kv = _toured();
      for (final id in [
        'statements',
        'review',
        'recurring',
        'goals',
        'reports',
        'household',
      ]) {
        kv.data['nudge.rec.$id'] = '{"n":1,"t":1,"a":0}';
      }
      return kv;
    }

    var c = await openApp(store());
    expect(c.read(nudgeProvider.notifier).current()?.id, 'ask_pulse');

    final kv = store();
    final sink = EventSink();
    c = await openApp(
      kv,
      facts: LiveFacts({IntroFact.askedPulse}),
      analytics: sink,
    );
    final n = c.read(nudgeProvider.notifier);
    expect(n.current()?.id, 'backup');
    await settle();
    expect(c.read(nudgeProvider).records['ask_pulse']?.used, isTrue);
    expect(
      IntroRecord.decode(kv.data['intro.rec.card_ask_pulse'])?.used,
      isTrue,
    );
    // Never shown, so no intro_used event.
    expect(sink.names, isNot(contains('intro_used')));
  });

  test('the Ask card on screen goes once Ask is used from the sheet', () async {
    final kv = _toured();
    for (final id in [
      'statements',
      'review',
      'recurring',
      'goals',
      'reports',
      'household',
    ]) {
      kv.data['nudge.rec.$id'] = '{"n":1,"t":1,"a":0}';
    }
    final facts = LiveFacts({});
    final c = await openApp(kv, facts: facts);
    final n = c.read(nudgeProvider.notifier);
    expect(showNext(n)?.id, 'ask_pulse');
    // Asked from the + sheet: the marks store tells the signals.
    facts.value = {IntroFact.askedPulse};
    await settle();
    expect(n.current(), isNull);
    expect(n.peek(), isNull);
    await settle();
    expect(c.read(nudgeProvider).records['ask_pulse']?.used, isTrue);
  });

  test('an upgrade from build 4c9b43d replays nothing already seen', () async {
    // What the tester build kept: every card answered or shown in one of
    // the old ways, the last one three days ago.
    final threeDaysAgo = _t0.subtract(_day * 3).millisecondsSinceEpoch;
    final kv = _toured()
      ..data['nudge.last'] = '$threeDaysAgo'
      ..data['nudge.spotlight'] = '$threeDaysAgo';
    var i = 0;
    for (final n in nudges) {
      switch (i++ % 3) {
        case 0:
          kv.data['nudge.rec.${n.id}'] = '{"n":1,"t":1,"a":$threeDaysAgo}';
        case 1:
          kv.data['nudge.rec.${n.id}'] =
              '{"n":1,"a":$threeDaysAgo,"d":$threeDaysAgo,"s":1}';
        case _:
          // Older still: one flag for both buttons, no time.
          kv.data['nudge.seen.${n.id}'] = '1';
      }
    }
    final before = Map.of(kv.data);
    // Re-intros wait 21 days from the last showing: 18 days from now for
    // the cards with a time, 21 for the flags without one.
    for (var d = 0; d < 18; d++) {
      now = _t0.add(_day * d);
      final c = await openApp(kv);
      expect(
        c.read(nudgeProvider.notifier).current(),
        isNull,
        reason: 'day $d after the upgrade',
      );
    }
    // The old keys were read, not rewritten into something else.
    for (final e in before.entries) {
      if (e.key.startsWith('nudge.seen.')) {
        expect(kv.data[e.key], e.value, reason: e.key);
      }
    }
    // Weeks later an unanswered card may come back; a tapped one never.
    final tapped = {
      for (final e in before.entries)
        if (e.value.contains('"t":1')) e.key.substring('nudge.rec.'.length),
    };
    final back = <String>[];
    for (var d = 22; d < 120; d++) {
      now = _t0.add(_day * d);
      final c = await openApp(kv);
      final n = c.read(nudgeProvider.notifier);
      final p = showNext(n);
      if (p == null) continue;
      back.add(p.id);
      await settle();
      await n.dismissed(p.id);
      await settle();
    }
    expect(back, isNotEmpty);
    expect(back.toSet().intersection(tapped), isEmpty);
  });

  test('opening a feature by hand is remembered', () async {
    final kv = _toured();
    final c = await openApp(kv);
    await c.read(nudgeProvider.notifier).noteOpened('/statements');
    await settle();
    expect(kv.data['nudge.opened.statements'], '${_t0.millisecondsSinceEpoch}');
    expect(
      IntroRecord.decode(kv.data['intro.rec.card_statements'])?.openedMs,
      _t0.millisecondsSinceEpoch,
    );
    expect(c.read(nudgeProvider).opened['statements'], isNotNull);
  });

  test('Goals is not finding round-ups; their own view is (#662)', () async {
    final c = await openApp(_toured());
    final n = c.read(nudgeProvider.notifier);
    await n.noteOpened('/goals');
    await settle();
    expect(c.read(nudgeProvider).opened.keys, ['goals']);
    await n.noteOpened('/goals?view=roundups');
    await settle();
    expect(c.read(nudgeProvider).opened.keys, containsAll(['roundups']));
  });

  test('the Combos pane, not Compare cards, is the combos feature', () async {
    final c = await openApp(_toured());
    final n = c.read(nudgeProvider.notifier);
    await n.noteOpened('/cards-ranked');
    await n.noteOpened('/cards');
    await settle();
    expect(c.read(nudgeProvider).opened, isEmpty);
    await n.noteOpened('/cards?pane=combos');
    await settle();
    expect(c.read(nudgeProvider).opened.keys, ['combos']);
  });

  group('on screen', () {
    test('covered: the slot is let go, and taken back in front', () async {
      final c = await openApp(_toured());
      final n = c.read(nudgeProvider.notifier);
      final intros = c.read(introProvider.notifier);
      expect(showNext(n)?.id, 'statements');
      expect(n.holds('statements'), isTrue);
      // Another tab: nobody sees the card; other intros may show there.
      n.letGo('statements');
      expect(intros.lock.introUp, isFalse);
      // Still this session's card, counted once.
      expect(n.current(covered: true)?.id, 'statements');
      expect(n.hold('statements'), isTrue);
      expect(n.holds('statements'), isTrue);
      n.shown('statements');
      await settle();
      expect(c.read(nudgeProvider).records['statements']?.shows, 1);
    });

    test('another intro up: the card waits', () async {
      final c = await openApp(_toured());
      final n = c.read(nudgeProvider.notifier);
      final intros = c.read(introProvider.notifier);
      showNext(n);
      n.letGo('statements');
      // A card on another screen may not take this session's slot.
      final grant = intros.requestSlot(
        const IntroRequest(ids: ['card_review'], screen: '/home'),
      );
      expect(grant, isNull, reason: 'one intro a session');
      // An important prompt holds the screen.
      final hold = intros.holdPrompt('locked statement');
      expect(n.hold('statements'), isFalse);
      hold.release();
      expect(n.hold('statements'), isTrue);
    });

    test('a card reserved but never shown is not kept', () async {
      final c = await openApp(_toured());
      final n = c.read(nudgeProvider.notifier);
      expect(n.current()?.id, 'statements');
      n.letGo('statements');
      expect(n.chosen, isNull);
      expect(c.read(nudgeProvider).records['statements'], isNull);
    });

    test('a new session forgets the card left unanswered', () async {
      final c = await openApp(_toured());
      final n = c.read(nudgeProvider.notifier);
      final intros = c.read(introProvider.notifier);
      expect(showNext(n)?.id, 'statements');
      intros.noteLifecycle(AppLifecycleState.paused);
      now = now.add(const Duration(minutes: 40));
      intros.noteLifecycle(AppLifecycleState.resumed);
      expect(n.chosen, isNull);
      // Today's intro is used: nothing new until tomorrow.
      expect(n.current(), isNull);
    });
  });

  test(
    'Settings > Reset tips: cards show again, tapped ones stay quiet',
    () async {
      final kv = _toured()
        ..data['nudge.seen.statements'] = '1'
        ..data['nudge.rec.review'] = '{"n":1,"t":1}';
      final c = await openApp(kv);
      final n = c.read(nudgeProvider.notifier);
      expect(c.read(nudgeProvider).records['statements']?.shows, 1);
      expect(c.read(nudgeProvider).seen, containsAll(['statements', 'review']));
      // Seen before: fresh cards first.
      expect(n.peek()?.id, 'recurring');
      await n.resetAll();
      await settle();
      expect(c.read(nudgeProvider).seen, {'review'});
      expect(kv.data['nudge.seen.statements'], isNull);
      expect(n.peek()?.id, 'statements');
    },
  );
}
