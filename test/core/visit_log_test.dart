// When the first session is over (#731).
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/session/visit_log.dart';

void main() {
  late MemoryKvStore kv;
  late DateTime now;
  VisitLog log() => VisitLog(kv, clock: () => now);
  setUp(() {
    kv = MemoryKvStore();
    now = DateTime.utc(2026, 12, 7, 9);
  });

  test('a new install: first session until the app is started again', () async {
    final a = log();
    await a.start(setUp: false);
    expect(a.firstSession, isTrue);
    await a.noteSetUp();
    expect(a.firstSession, isTrue, reason: 'finishing setup does not end it');
    expect(a.laterVisit, isFalse);

    final b = log();
    await b.start(setUp: true);
    expect(b.firstSession, isFalse);
    expect(b.laterVisit, isTrue);
  });

  test('closed before setup was finished: still the first session', () async {
    await log().start(setUp: false);
    final b = log();
    await b.start(setUp: false);
    expect(b.firstSession, isTrue);
    expect(b.laterVisit, isFalse);
  });

  test(
    'coming back after half an hour is a later visit, sooner is not',
    () async {
      final a = log();
      await a.start(setUp: false);
      await a.noteSetUp();
      a.paused();
      now = now.add(const Duration(minutes: 29));
      expect(a.resumed(), isFalse);
      expect(a.firstSession, isTrue);
      a.paused();
      now = now.add(const Duration(minutes: 30));
      expect(a.resumed(), isTrue);
      expect(a.firstSession, isFalse);
      expect(a.laterVisit, isTrue);
    },
  );

  test('away for hours in the middle of setup is not a later visit', () async {
    final a = log();
    await a.start(setUp: false);
    a.paused();
    now = now.add(const Duration(hours: 5));
    expect(a.resumed(), isFalse);
    expect(a.firstSession, isTrue);
  });

  test('set up before this version: past its first session at once', () async {
    final a = log();
    await a.start(setUp: true);
    expect(a.firstSession, isFalse);
    expect(a.laterVisit, isFalse, reason: 'asked from the next start');
    final b = log();
    await b.start(setUp: true);
    expect(b.laterVisit, isTrue);
  });
}
