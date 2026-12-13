import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/setup_prefill.dart';

/// Synthetic only. The salary setup offers to confirm (#337).
void main() {
  const today = CalDate(2026, 12, 7);

  Transaction credit(
    String id,
    CalDate d,
    double amount, {
    String currency = 'AED',
    SpendCategory category = SpendCategory.salary,
    String merchant = 'Example Co',
  }) => Transaction(
    id: id,
    merchant: merchant,
    amount: amount,
    category: category,
    date: DateTime.utc(d.year, d.month, d.day, 6),
    source: TxSource.sms,
    cardId: 'acct-1',
    accountLabel: 'Test Current',
    isIncome: true,
    currency: currency,
  );

  test('the salary credits in the ledger: amount, usual day, last payday', () {
    final s = detectedSalaryOf([
      credit('s1', const CalDate(2026, 10, 25), 15000),
      credit('s2', const CalDate(2026, 11, 25), 15000),
    ], today)!;
    expect(s.amountMinor, 1500000);
    expect(s.day, 25);
    expect(s.lastPaid, const CalDate(2026, 11, 25));
    expect(s.employer, 'Example Co');
  });

  test('a payday already reached this month is the last payday', () {
    final s = detectedSalaryOf([
      credit('s1', const CalDate(2026, 12, 1), 9000),
    ], today)!;
    expect(s.day, 1);
    expect(s.lastPaid, const CalDate(2026, 12, 1));
  });

  test('never from a planned salary, other income, another currency, '
      'small credits or old history', () {
    expect(
      detectedSalaryOf([
        credit('salary-plan-2026-11', const CalDate(2026, 11, 25), 15000),
        credit(
          'r1',
          const CalDate(2026, 11, 20),
          15000,
          category: SpendCategory.other,
        ),
        credit('u1', const CalDate(2026, 11, 25), 4000, currency: 'USD'),
        credit('f1', const CalDate(2026, 11, 26), 120),
        credit('o1', const CalDate(2026, 7, 25), 15000),
      ], today),
      isNull,
    );
  });
}
