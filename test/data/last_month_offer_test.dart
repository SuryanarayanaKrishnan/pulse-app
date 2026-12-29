import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/spend_report.dart';
import 'package:pulse/data/last_month_offer.dart';

SpendRow row(CalDate on, int minor, [String cat = 'groceries']) =>
    SpendRow(date: on, amountMinor: minor, categoryId: cat);

void main() {
  const today = CalDate(2026, 12, 12);

  test('last month by category, largest first; this month is not in it', () {
    final v = lastMonthSpendOf([
      row(const CalDate(2026, 11, 1), 1000),
      row(const CalDate(2026, 11, 30), 5000, 'rent'),
      row(const CalDate(2026, 12, 1), 90000),
      row(const CalDate(2026, 10, 31), 90000),
    ], today: today)!;
    expect(v.isLast, isTrue);
    expect(v.month, const CalDate(2026, 11, 1));
    expect(v.slices.map((s) => s.id), ['rent', 'groceries']);
    expect(v.totalMinor, 6000);
    expect(v.count, 2);
  });

  test('months run payday to payday', () {
    // Payday 25: on 12 December the last finished month is 25 Oct to 24 Nov.
    final v = lastMonthSpendOf(
      [
        row(const CalDate(2026, 10, 25), 100),
        row(const CalDate(2026, 11, 24), 200),
        row(const CalDate(2026, 11, 25), 90000),
      ],
      today: today,
      payday: 25,
    )!;
    expect(v.totalMinor, 300);
    expect(v.month, const CalDate(2026, 10, 1));
    expect(v.range.start, const CalDate(2026, 10, 25));
  });

  test('an older statement: that month, and it is not called last month', () {
    final v = lastMonthSpendOf([
      row(const CalDate(2026, 8, 9), 100),
    ], today: today)!;
    expect(v.isLast, isFalse);
    expect(v.month, const CalDate(2026, 8, 1));
  });

  test('nothing finished to show', () {
    expect(lastMonthSpendOf([row(today, 100)], today: today), isNull);
    expect(lastMonthSpendOf([], today: today), isNull);
    expect(
      lastMonthSpendOf([row(const CalDate(2025, 11, 1), 1)], today: today),
      isNull,
    );
  });
}
