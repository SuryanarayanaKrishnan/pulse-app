import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/tabby_instalments.dart';

void main() {
  const first = CalDate(2026, 11, 29);

  test('splits into four that add up, extra cents on the first', () {
    final s = splitInstalments(totalMinor: 10001, first: first);
    expect(s.map((i) => i.amountMinor), [2501, 2500, 2500, 2500]);
    expect(s.fold<int>(0, (a, i) => a + i.amountMinor), 10001);
  });

  test('monthly dates clamp to the month end and cross the year', () {
    final s = splitInstalments(
      totalMinor: 40000,
      first: const CalDate(2026, 11, 30),
    );
    expect(s.map((i) => i.dueOn.toIso()), [
      '2026-11-30',
      '2026-12-30',
      '2027-01-30',
      '2027-02-28',
    ]);
  });

  test('every 2 weeks', () {
    final s = splitInstalments(totalMinor: 40000, first: first, everyDays: 14);
    expect(s.map((i) => i.dueOn.toIso()), [
      '2026-11-29',
      '2026-12-13',
      '2026-12-27',
      '2027-01-10',
    ]);
  });

  InstalmentPlan plan() => InstalmentPlan(
    id: 'p',
    merchant: 'Noon',
    items: splitInstalments(totalMinor: 40000, first: first),
  );

  test('a payment settles the instalment with the same amount nearby', () {
    final out = matchInstalmentPayments(
      [plan()],
      const [
        InstalmentPayment(
          txId: 't1',
          amountMinor: 10000,
          on: CalDate(2026, 12, 1),
        ),
      ],
    );
    expect(out.single.items[0].paid, isTrue);
    expect(out.single.items[0].paidTxId, 't1');
    expect(out.single.items[1].paid, isFalse);
  });

  test('one payment settles one instalment, never several', () {
    final out = matchInstalmentPayments(
      [plan()],
      const [
        InstalmentPayment(
          txId: 't1',
          amountMinor: 10000,
          on: CalDate(2026, 11, 29),
        ),
      ],
    );
    expect(out.single.items.where((i) => i.paid).length, 1);
    // Running again does not reuse the same payment for the next one.
    final again = matchInstalmentPayments(out, const [
      InstalmentPayment(
        txId: 't1',
        amountMinor: 10000,
        on: CalDate(2026, 11, 29),
      ),
    ]);
    expect(again.single.items.where((i) => i.paid).length, 1);
  });

  test('wrong amount or too far from the due date does not match', () {
    final out = matchInstalmentPayments(
      [plan()],
      const [
        InstalmentPayment(txId: 'a', amountMinor: 9999, on: first),
        InstalmentPayment(
          txId: 'b',
          amountMinor: 10000,
          on: CalDate(2026, 12, 20),
        ),
      ],
    );
    expect(out.single.items.any((i) => i.paid), isFalse);
  });

  test('reminders: day before and day of, only for unpaid, only ahead', () {
    final p = plan();
    final now = DateTime(2026, 11, 29, 10);
    final r = planInstalmentReminders([p], now);
    // Instalment 1 is due today at 09:00 already passed; its day-before too.
    expect(r.where((x) => x.index == 0), isEmpty);
    final second = r.where((x) => x.index == 1).toList();
    expect(second.map((x) => x.offset), [1, 0]);
    expect(second.first.title, 'Tabby instalment due tomorrow');
    expect(
      second.last.body,
      'AED 100.00 for Noon, payment 2 of 4, due 29 Dec.',
    );
    final paid = p.withItems([
      for (var i = 0; i < 4; i++)
        i == 1 ? p.items[i].copyWith(paidOn: first) : p.items[i],
    ]);
    expect(
      planInstalmentReminders([paid], now).where((x) => x.index == 1),
      isEmpty,
    );
  });

  test('json round trip', () {
    final back = InstalmentPlan.fromJson(plan().toJson())!;
    expect(back.items.length, 4);
    expect(back.totalMinor, 40000);
    expect(back.merchant, 'Noon');
  });
}
