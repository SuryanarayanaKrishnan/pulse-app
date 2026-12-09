import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/tour/nudges.dart';
import 'package:pulse/features/tour/tour_progress.dart';

Future<ProviderContainer> _make(MemoryKvStore kv) async {
  final c = ProviderContainer(
    overrides: [
      tourKvProvider.overrideWithValue(kv),
      manualSalaryProvider.overrideWith((ref) async => null),
      myCardsProvider.overrideWith((ref) async => []),
      statementsProvider.overrideWith((ref) async => []),
      goalsProvider.overrideWith((ref) async => []),
    ],
  );
  addTearDown(c.dispose);
  c.read(nudgeProvider);
  c.read(tourProgressProvider);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  return c;
}

void main() {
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
  });

  test('after one is seen the next waits for the gap', () async {
    final kv = MemoryKvStore()..data['tour.seen'] = '1';
    var c = await _make(kv);
    final n = c.read(nudgeProvider.notifier);
    n.current();
    await n.markSeen('statements');
    // Same open: nothing new is chosen right away.
    expect(n.current(), isNull);
    // A new open soon after: still resting (rate limit).
    c = await _make(kv);
    expect(c.read(nudgeProvider.notifier).current(), isNull);
  });

  test(
    'a later open offers the next unseen one; reset brings all back',
    () async {
      final kv = MemoryKvStore()
        ..data['tour.seen'] = '1'
        ..data['nudge.seen.statements'] = '1'
        ..data['nudge.last'] = '0';
      final c = await _make(kv);
      final n = c.read(nudgeProvider.notifier);
      expect(n.current()?.id, 'review');
      await n.resetAll();
      expect(c.read(nudgeProvider).seen, isEmpty);
    },
  );
}
