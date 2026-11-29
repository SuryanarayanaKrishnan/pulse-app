import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/pay_cycle.dart';

void main() {
  group('payCycleOn', () {
    test('before payday the cycle opened last month', () {
      final c = payCycleOn(const CalDate(2026, 12, 10), 25);
      expect(c.start, const CalDate(2026, 11, 25));
      expect(c.end, const CalDate(2026, 12, 24));
      expect(c.key, '2026-11-01');
      expect(c.daysLeft(const CalDate(2026, 12, 10)), 15);
    });

    test('on and after payday a new cycle has begun', () {
      final c = payCycleOn(const CalDate(2026, 11, 25), 25);
      expect(c.start, const CalDate(2026, 11, 25));
      expect(c.nextStart, const CalDate(2026, 12, 25));
      expect(c.daysLeft(const CalDate(2026, 11, 25)), 30);
      expect(c.daysLeft(const CalDate(2026, 12, 24)), 1);
    });

    test('crosses the year', () {
      final c = payCycleOn(const CalDate(2027, 1, 3), 25);
      expect(c.start, const CalDate(2026, 12, 25));
      expect(c.nextStart, const CalDate(2027, 1, 25));
      expect(c.key, '2026-12-01');
    });

    test('payday 1 is the calendar month', () {
      final c = payCycleOn(const CalDate(2026, 2, 14), 1);
      expect(c.start, const CalDate(2026, 2, 1));
      expect(c.end, const CalDate(2026, 2, 28));
      expect(c.lengthDays, 28);
      expect(c.key, '2026-02-01');
    });

    test('payday 31 shortens to the last day of short months', () {
      final c = payCycleOn(const CalDate(2026, 2, 28), 31);
      expect(c.start, const CalDate(2026, 2, 28));
      expect(c.nextStart, const CalDate(2026, 3, 31));
      final apr = payCycleOn(const CalDate(2026, 4, 30), 31);
      expect(apr.start, const CalDate(2026, 4, 30));
      expect(apr.nextStart, const CalDate(2026, 5, 31));
    });

    test('every day belongs to exactly one cycle', () {
      var d = const CalDate(2026, 1, 1);
      for (var i = 0; i < 400; i++) {
        final c = payCycleOn(d, 28);
        expect(c.contains(d), isTrue, reason: '$d');
        expect(payCycleOn(c.nextStart, 28).start, c.nextStart);
        expect(payCycleOn(c.end, 28).start, c.start);
        d = d.addDays(1);
      }
    });
  });

  test('payCycleStartingIn names a cycle by the month it starts in', () {
    final c = payCycleStartingIn(2026, 11, 25);
    expect(c.start, const CalDate(2026, 11, 25));
    expect(c.end, const CalDate(2026, 12, 24));
    expect(payCycleStartingIn(2026, 2, 31).start, const CalDate(2026, 2, 28));
  });

  test('cycleKeyFor files a day under the month its cycle started in', () {
    expect(cycleKeyFor(const CalDate(2026, 11, 24), 25), '2026-10-01');
    expect(cycleKeyFor(const CalDate(2026, 11, 25), 25), '2026-11-01');
    expect(cycleKeyFor(const CalDate(2026, 11, 24), 1), '2026-11-01');
  });

  group('detectPayday', () {
    const today = CalDate(2026, 11, 29);
    test('needs two months of credits', () {
      expect(detectPayday([const CalDate(2026, 11, 25)], today), isNull);
      expect(detectPayday(const [], today), isNull);
    });
    test('takes the middle first-credit day', () {
      expect(
        detectPayday(const [
          CalDate(2026, 9, 25),
          CalDate(2026, 10, 27),
          CalDate(2026, 11, 25),
        ], today),
        25,
      );
    });
    test('uses the first credit of each month, ignoring later top-ups', () {
      expect(
        detectPayday(const [
          CalDate(2026, 10, 25),
          CalDate(2026, 10, 30),
          CalDate(2026, 11, 25),
          CalDate(2026, 11, 28),
        ], today),
        25,
      );
    });
    test('ignores credits older than the window', () {
      expect(
        detectPayday(const [CalDate(2025, 1, 5), CalDate(2025, 2, 5)], today),
        isNull,
      );
    });
  });

  group('resolvePayCycle', () {
    test('chosen beats detected beats the typed salary day', () {
      expect(
        resolvePayCycle(chosen: 1, detected: 25, salaryDay: 20).source,
        PayCycleSource.chosen,
      );
      final d = resolvePayCycle(detected: 25, salaryDay: 20);
      expect((d.payday, d.source), (25, PayCycleSource.detected));
      final s = resolvePayCycle(salaryDay: 20);
      expect((s.payday, s.source), (20, PayCycleSource.salary));
    });
    test('falls back to the calendar month', () {
      final c = resolvePayCycle();
      expect(c.isCalendar, isTrue);
      expect(c.source, PayCycleSource.calendar);
    });
    test('a chosen 1 means calendar on purpose', () {
      final c = resolvePayCycle(chosen: 1, detected: 25);
      expect(c.isCalendar, isTrue);
      expect(c.source, PayCycleSource.chosen);
    });
  });
}
