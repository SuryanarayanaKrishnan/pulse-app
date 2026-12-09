import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/pay_cycle.dart';
import 'package:pulse/core/engine/rewards.dart';

/// Every day from 2026 to 2029 against every payday / statement day: the
/// cycle always contains the day, cycles tile the calendar with no gap or
/// overlap, and are never longer than a month. These are the date rules the
/// budget, caps, due dates and reminders all stand on.
void main() {
  final days = <CalDate>[];
  for (
    var d = const CalDate(2026, 1, 1);
    d < const CalDate(2029, 3, 1);
    d = d.addDays(1)
  ) {
    days.add(d);
  }

  test('pay cycles: contain the day, tile the calendar, 28 to 31 days', () {
    for (var payday = 1; payday <= 31; payday++) {
      PayCycle? prev;
      for (final d in days) {
        final c = payCycleOn(d, payday);
        expect(c.contains(d), isTrue, reason: '$d payday $payday');
        expect(
          c.lengthDays,
          inInclusiveRange(28, 31),
          reason: '$d payday $payday',
        );
        expect(c.key, matches(RegExp(r'^\d{4}-\d{2}-01$')));
        if (prev != null && c.start != prev.start) {
          expect(
            c.start,
            prev.nextStart,
            reason: 'cycles are back to back at $d payday $payday',
          );
        }
        // Naming: the cycle belongs to the month it starts in.
        expect(
          c.key,
          '${c.start.year.toString().padLeft(4, '0')}-${c.start.month.toString().padLeft(2, '0')}-01',
        );
        expect(cycleKeyFor(d, payday), c.key);
        prev = c;
      }
    }
  });

  test('payday 1 is the calendar month', () {
    for (final d in days) {
      final c = payCycleOn(d, 1);
      expect(c.start, CalDate(d.year, d.month, 1));
      expect(c.end.month, d.month);
    }
  });

  test('payCycleStartingIn names the cycle by its starting month', () {
    for (var payday = 1; payday <= 31; payday++) {
      for (var y = 2026; y <= 2028; y++) {
        for (var m = 1; m <= 12; m++) {
          final c = payCycleStartingIn(y, m, payday);
          expect(
            (c.start.year, c.start.month),
            (y, m),
            reason: '$y-$m payday $payday',
          );
        }
      }
    }
  });

  test('card statement cycles: contain the day, tile, 28 to 31 days', () {
    for (var sd = 1; sd <= 31; sd++) {
      (CalDate, CalDate)? prev;
      for (final d in days) {
        final (a, b) = cycleBounds(d, sd);
        expect(
          a <= d && d <= b,
          isTrue,
          reason: '$d statement day $sd -> $a..$b',
        );
        expect(
          b.daysSince(a) + 1,
          inInclusiveRange(28, 31),
          reason: '$d statement day $sd -> $a..$b',
        );
        if (prev != null && a != prev.$1) {
          expect(a, prev.$2.addDays(1), reason: 'back to back at $d sd $sd');
        }
        prev = (a, b);
      }
    }
  });
}
