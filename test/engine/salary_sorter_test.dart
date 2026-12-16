import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/salary_sorter.dart';

/// Synthetic salary of AED 18,500 on 25 Nov, next payday 25 Dec.
SalaryPlan _fixture() => sortSalary(
  key: '2026-11-01',
  salaryMinor: 1850000,
  salaryOn: const CalDate(2026, 11, 25),
  nextPayday: const CalDate(2026, 12, 25),
  bills: const [
    DueInput('rent', 'Rent', CalDate(2026, 12, 1), 650000),
    DueInput('dewa', 'DEWA', CalDate(2026, 12, 8), 42000),
    DueInput('du', 'du Home', CalDate(2026, 11, 28), 38900),
    DueInput('du', 'du Home', CalDate(2026, 11, 28), 38900), // duplicate
    DueInput(
      'later',
      'Insurance',
      CalDate(2026, 12, 27),
      90000,
    ), // after payday
    DueInput('zero', 'Free trial', CalDate(2026, 12, 2), 0),
  ],
  cardDues: const [
    DueInput('card:fab', 'FAB Cashback ••4421', CalDate(2026, 12, 5), 312050),
  ],
  goals: const [
    GoalInputLine('goal:ef', 'Emergency fund', 150000),
    GoalInputLine('goal:none', 'Someday', 0),
  ],
);

void main() {
  test('a synthetic salary produces the split', () {
    final p = _fixture();
    expect(
      [for (final l in p.inBucket(SortBucket.bills)) l.title],
      ['du Home', 'Rent', 'DEWA'],
    );
    expect(p.bucketMinor(SortBucket.bills), 730900);
    expect(p.bucketMinor(SortBucket.cards), 312050);
    expect(p.bucketMinor(SortBucket.goals), 150000);
    expect(p.allocatedMinor, 1192950);
    expect(p.spendingMinor, 657050);
    // 30 days from salary day to the day before payday.
    expect(p.daysLeft(const CalDate(2026, 11, 25)), 30);
    expect(p.dailyMinor(const CalDate(2026, 11, 25)), 21901);
    expect(p.saved, isFalse);
    expect(p.todo.length, 5);
  });

  test('editing a line reflows the spending money and the daily number', () {
    final p = _fixture().withAmount('card:fab', 100000);
    expect(p.spendingMinor, 869100);
    expect(p.dailyMinor(const CalDate(2026, 11, 25)), 28970);
    final l = p.lines.firstWhere((l) => l.id == 'card:fab');
    expect(l.edited, isTrue);
    expect(l.suggestedMinor, 312050);
    // Putting it back is not an edit.
    final back = p.withAmount('card:fab', 312050);
    expect(back.lines.firstWhere((l) => l.id == 'card:fab').edited, isFalse);
    // Never negative.
    expect(
      p
          .withAmount('dewa', -5)
          .lines
          .firstWhere((l) => l.id == 'dewa')
          .amountMinor,
      0,
    );
  });

  test(
    'more planned than the salary shows a shortfall, not a daily number',
    () {
      final p = _fixture().withAmount('goal:ef', 1000000);
      expect(p.spendingMinor, lessThan(0));
      expect(p.dailyMinor(const CalDate(2026, 11, 25)), 0);
    },
  );

  test('saved plans and ticks survive a round trip', () {
    final p = _fixture()
        .withAmount('dewa', 45000)
        .savedOn(DateTime.utc(2026, 11, 25, 8))
        .withDone('rent', true);
    final back = SalaryPlan.fromJson(p.toJson())!;
    expect(back.saved, isTrue);
    expect(back.key, '2026-11-01');
    expect(back.spendingMinor, p.spendingMinor);
    expect(back.doneCount, 1);
    expect(back.lines.firstWhere((l) => l.id == 'dewa').suggestedMinor, 42000);
    expect(back.nextPayday, const CalDate(2026, 12, 25));
    expect(SalaryPlan.fromJson('junk'), isNull);
    expect(SalaryPlan.fromJson({'key': 1}), isNull);
  });
}
