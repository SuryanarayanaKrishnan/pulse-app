import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/tabby_schedule_parser.dart';

/// Fixtures keep the structure and wording of real Tabby Payments emails with
/// invented shop, amounts, dates and order numbers.
void main() {
  String fx(String n) => File('test/fixtures/tabby/$n').readAsStringSync();
  final received = DateTime(2026, 10, 5, 12);

  test('reads the whole schedule and which instalment is next', () {
    final s = parseTabbySchedule(
      fx('payment_coming_up.txt'),
      receivedAt: received,
    )!;
    expect(s.merchant, 'Example Shop');
    expect(s.items.map((i) => i.dueOn.toIso()), [
      '2026-08-10',
      '2026-09-10',
      '2026-10-10',
      '2026-11-10',
    ]);
    expect(s.items.map((i) => i.amountMinor), [2500, 2500, 2500, 2501]);
    expect(s.totalMinor, 10001);
    expect(s.nextDueOn, const CalDate(2026, 10, 10));
  });

  test('the order number is never read', () {
    final s = parseTabbySchedule(
      fx('payment_coming_up.txt'),
      receivedAt: received,
    )!;
    expect(s.key, isNot(contains('REDACTED')));
  });

  test('rejects an email whose day count disagrees with the schedule', () {
    expect(
      parseTabbySchedule(
        fx('payment_coming_up.txt'),
        receivedAt: DateTime(2026, 10, 1),
      ),
      isNull,
    );
  });

  test('rejects a schedule that does not add up to the order total', () {
    final bad = fx('payment_coming_up.txt').replaceAll('100.01', '100.00');
    expect(parseTabbySchedule(bad, receivedAt: received), isNull);
  });

  test('works on html with entities and invisible characters', () {
    final html = fx('payment_coming_up.txt')
        .split('\n')
        .map((l) => '<td>${l.replaceAll("'", '&#39;')}​</td>')
        .join();
    expect(parseTabbySchedule(html, receivedAt: received), isNotNull);
  });

  test('other emails are not schedules', () {
    expect(
      parseTabbySchedule(fx('payment_receipt.txt'), receivedAt: received),
      isNull,
    );
    expect(
      parseTabbySchedule(
        'Your Tabby Card payment is due in 9 days. Due on 3 December',
        receivedAt: received,
      ),
      isNull,
    );
  });

  test('reads a payment receipt', () {
    final r = parseTabbyReceipt(fx('payment_receipt.txt'))!;
    expect(r.merchant, 'Example Shop');
    expect(r.paidMinor, 2500);
    expect(r.nextPaymentOn, const CalDate(2026, 11, 10));
  });

  test('the Tabby Card payment receipt is not an instalment receipt', () {
    expect(
      parseTabbyReceipt(
        'Thanks for your payment 24 Oct - 23 Nov Due on 3 December '
        "You've paid the statement amount. Amount paid 100.00",
      ),
      isNull,
    );
  });
}
