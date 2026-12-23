import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/engine/cap_tracker.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/round_ups.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/cap_providers.dart';
import 'package:pulse/data/cap_snapshot.dart';
import 'package:pulse/data/household_service.dart' show JointData;
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/round_ups.dart';
import 'package:pulse/features/tour/nudges.dart';
import 'package:pulse/features/tour/tour_progress.dart';
import 'package:pulse/household/household_providers.dart';

final _t0 = DateTime.utc(2027, 1, 10, 9);
const _day = Duration(days: 1);

class _Round extends RoundUpPrefsController {
  @override
  Future<RoundUpPrefs> build() async => const RoundUpPrefs();
}

CardCapStatus _near() => const CardCapStatus(
  cardId: 'sib',
  title: 'SIB Cashback',
  cycleStart: CalDate(2027, 1, 1),
  cycleEnd: CalDate(2027, 1, 31),
  basis: CycleBasis.calendar,
  spendAed: 2700,
  earnedAed: 270,
  meters: [
    CapMeter(
      id: 'online',
      label: 'Online',
      isTotal: false,
      capAed: 300,
      earnedAed: 270,
      rate: 0.1,
      spentAed: 2700,
      categories: {'shopping'},
      approxSpend: false,
      isCashback: true,
    ),
  ],
);

Future<ProviderContainer> _make(
  MemoryKvStore kv, {
  List<CardCapStatus> caps = const [],
}) async {
  final c = ProviderContainer(
    overrides: [
      tourKvProvider.overrideWithValue(kv),
      manualSalaryProvider.overrideWith((ref) async => null),
      myCardsProvider.overrideWith((ref) async => []),
      statementsProvider.overrideWith((ref) async => []),
      goalsProvider.overrideWith((ref) async => []),
      transactionsProvider.overrideWith((ref) async => []),
      jointDataProvider.overrideWith((ref) async => null as JointData?),
      roundUpPrefsProvider.overrideWith(_Round.new),
      capWatchProvider.overrideWith((ref) async => caps),
      capSnapshotProvider.overrideWith(
        (ref) async =>
            CapSnapshot(today: const CalDate(2027, 1, 10), cards: caps),
      ),
    ],
  );
  addTearDown(c.dispose);
  c.read(nudgeProvider);
  c.read(tourProgressProvider);
  // Keep the inputs alive and loaded, as Home does by watching them.
  c.listen(nudgeSignalsProvider, (_, _) {});
  await Future<void>.delayed(const Duration(milliseconds: 50));
  return c;
}

/// Lets the "shown" stamp (a microtask) land.
Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  var now = _t0;
  setUp(() {
    now = _t0;
    AppClock.source = () => now;
  });
  tearDown(() => AppClock.source = DateTime.now);

  test('nothing is offered until the intro tour has been seen', () async {
    final c = await _make(MemoryKvStore());
    expect(c.read(nudgeProvider.notifier).current(), isNull);
  });

  test('one nudge per open, the same one until the app restarts', () async {
    final kv = MemoryKvStore()..data['tour.seen'] = '1';
    final c = await _make(kv);
    final n = c.read(nudgeProvider.notifier);
    final first = n.current();
    // Salary is a setup step now, so the first nudge is statements.
    expect(first?.id, 'statements');
    expect(n.current()?.id, 'statements');
    await _settle();
    expect(kv.data['nudge.rec.statements'], contains('"n":1'));
    expect(kv.data['nudge.last'], '${_t0.millisecondsSinceEpoch}');
  });

  test('after one is put away the next waits for the gap', () async {
    final kv = MemoryKvStore()..data['tour.seen'] = '1';
    var c = await _make(kv);
    final n = c.read(nudgeProvider.notifier);
    n.current();
    await _settle();
    await n.dismissed('statements');
    // Same open: nothing new is chosen right away.
    expect(n.current(), isNull);
    // A new open soon after: still resting (rate limit).
    now = _t0.add(const Duration(hours: 5));
    c = await _make(kv);
    expect(c.read(nudgeProvider.notifier).current(), isNull);
    // Six hours on: the next one.
    now = _t0.add(const Duration(hours: 6));
    c = await _make(kv);
    expect(c.read(nudgeProvider.notifier).current()?.id, 'review');
  });

  test('a cap nearly used jumps the queue, once per card per cycle', () async {
    final kv = MemoryKvStore()..data['tour.seen'] = '1';
    var c = await _make(kv, caps: [_near()]);
    final n = c.read(nudgeProvider.notifier);
    expect(n.peek()?.contextual, isTrue);
    final p = n.current()!;
    expect(p.id, 'cap_near');
    expect(p.body, contains('SIB Cashback'));
    await _settle();
    await n.tapped('cap_near');
    // Next open, same cycle: the queue again.
    now = _t0.add(_day);
    c = await _make(kv, caps: [_near()]);
    expect(c.read(nudgeProvider.notifier).current()?.id, 'statements');
  });

  test(
    'a tapped card never returns; a dismissed one once, after 21 days',
    () async {
      final kv = MemoryKvStore()..data['tour.seen'] = '1';
      var c = await _make(kv);
      var n = c.read(nudgeProvider.notifier);
      expect(n.current()?.id, 'statements');
      await _settle();
      await n.tapped('statements');
      now = now.add(const Duration(hours: 7));
      c = await _make(kv);
      n = c.read(nudgeProvider.notifier);
      expect(n.current()?.id, 'review');
      await _settle();
      await n.dismissed('review');
      // Through the rest of the queue, then one "Did you know".
      final order = <String>[];
      for (var i = 0; i < 12; i++) {
        now = now.add(const Duration(hours: 7));
        c = await _make(kv);
        n = c.read(nudgeProvider.notifier);
        final p = n.current();
        if (p == null) break;
        order.add(p.id);
        await _settle();
        await n.dismissed(p.id);
      }
      expect(order, isNot(contains('statements')));
      expect(order, isNot(contains('review')));
      expect(order.last, 'vault');
      // Three weeks on, review comes back once; statements (tapped) never.
      now = _t0.add(const Duration(days: 22));
      final back = <String>[];
      for (var i = 0; i < 60; i++) {
        now = now.add(const Duration(hours: 7));
        c = await _make(kv);
        n = c.read(nudgeProvider.notifier);
        final p = n.current();
        if (p == null) continue;
        back.add(p.id);
        await _settle();
        await n.dismissed(p.id);
      }
      expect(back.where((id) => id == 'review').length, 1);
      expect(back, isNot(contains('statements')));
      // Two showings each at most.
      for (final id in back.toSet()) {
        expect(back.where((x) => x == id).length, 1, reason: id);
      }
    },
  );

  test('opening a feature by hand is remembered', () async {
    final kv = MemoryKvStore()..data['tour.seen'] = '1';
    final c = await _make(kv);
    await c.read(nudgeProvider.notifier).noteOpened('/statements');
    expect(kv.data['nudge.opened.statements'], '${_t0.millisecondsSinceEpoch}');
    expect(c.read(nudgeProvider).opened['statements'], isNotNull);
  });

  test('Goals is not finding round-ups; their own view is (#662)', () async {
    final kv = MemoryKvStore()..data['tour.seen'] = '1';
    final c = await _make(kv);
    final n = c.read(nudgeProvider.notifier);
    await n.noteOpened('/goals');
    expect(c.read(nudgeProvider).opened.keys, ['goals']);
    await n.noteOpened('/goals?view=roundups');
    expect(c.read(nudgeProvider).opened.keys, containsAll(['roundups']));
  });

  test('the Combos pane, not Compare cards, is the combos feature', () async {
    final kv = MemoryKvStore()..data['tour.seen'] = '1';
    final c = await _make(kv);
    final n = c.read(nudgeProvider.notifier);
    await n.noteOpened('/cards-ranked');
    await n.noteOpened('/cards');
    expect(c.read(nudgeProvider).opened, isEmpty);
    await n.noteOpened('/cards?pane=combos');
    expect(c.read(nudgeProvider).opened.keys, ['combos']);
  });

  test(
    'an upgrade keeps the old "seen" flags; reset clears everything',
    () async {
      final kv = MemoryKvStore()
        ..data['tour.seen'] = '1'
        ..data['nudge.seen.statements'] = '1'
        ..data['nudge.last'] = '0';
      final c = await _make(kv);
      final n = c.read(nudgeProvider.notifier);
      expect(c.read(nudgeProvider).records['statements']?.shows, 1);
      // Seen before: fresh cards come first.
      expect(n.current()?.id, 'review');
      await _settle();
      await n.resetAll();
      expect(c.read(nudgeProvider).seen, isEmpty);
      expect(kv.data.keys.where((k) => k.startsWith('nudge.')), isEmpty);
    },
  );
}
