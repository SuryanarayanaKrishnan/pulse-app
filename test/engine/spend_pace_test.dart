import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/spend_pace.dart';

({DateTime date, double amount}) s(int y, int m, int d, double a) =>
    (date: DateTime(y, m, d), amount: a);

void main() {
  final today = DateTime(2026, 11, 10);

  test('cumulative per day, this month and last month on the same days', () {
    final p = spendPace([
      s(2026, 11, 1, 100),
      s(2026, 11, 1, 50),
      s(2026, 11, 4, 200),
      s(2026, 10, 2, 300),
      s(2026, 10, 9, 100),
      s(2026, 10, 20, 999), // after day 10: not counted
      s(2026, 9, 5, 777), // two months back: ignored
    ], today);
    expect(p.days, 10);
    expect(p.thisMonth.length, 10);
    expect(p.thisMonth[0], 150);
    expect(p.thisMonth[2], 150);
    expect(p.thisMonth[3], 350);
    expect(p.spentSoFar, 350);
    expect(p.lastMonth[0], 0);
    expect(p.lastMonth[1], 300);
    expect(p.lastMonthSameDay, 400);
    expect(p.vsLastMonth, -50);
    expect(p.budget, isEmpty);
    expect(p.vsBudgetPace, isNull);
  });

  test('an even budget pace through the month', () {
    final p = spendPace([s(2026, 11, 3, 600)], today, monthlyBudget: 3000);
    expect(p.budget.length, 10);
    expect(p.budget.last, closeTo(1000, 0.001)); // 3000 * 10 / 30
    expect(p.vsBudgetPace, closeTo(-400, 0.001));
  });

  test('no budget or a zero one means no budget line', () {
    expect(spendPace(const [], today, monthlyBudget: 0).budget, isEmpty);
    expect(spendPace(const [], today, monthlyBudget: null).budget, isEmpty);
  });

  test(
    'a refund takes spend back off, zero is ignored; January looks back to December',
    () {
      final p = spendPace([
        s(2027, 1, 2, 50),
        s(2026, 12, 1, 80),
        s(2026, 12, 2, -20),
        s(2026, 12, 2, 0),
      ], DateTime(2027, 1, 3));
      expect(p.thisMonth, [0, 50, 50]);
      // AED 80, then 20 refunded on the 2nd: the same figure the Budget shows.
      expect(p.lastMonth, [80, 60, 60]);
    },
  );

  test('the first day cannot draw a line', () {
    expect(spendPace(const [], DateTime(2026, 11, 1)).drawable, isFalse);
    expect(spendPace(const [], DateTime(2026, 11, 2)).drawable, isTrue);
  });

  test('daysInMonth handles leap years', () {
    expect(daysInMonth(2028, 2), 29);
    expect(daysInMonth(2027, 2), 28);
    expect(daysInMonth(2026, 12), 31);
  });
}
