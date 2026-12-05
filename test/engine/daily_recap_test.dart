import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/data/daily_recap.dart';
import 'package:pulse/data/models.dart';

Transaction _tx(
  String id,
  String merchant,
  double amount,
  DateTime at, {
  bool income = false,
  bool refund = false,
  String currency = 'AED',
  String? transfer,
}) => Transaction(
  id: id,
  merchant: merchant,
  amount: amount,
  category: SpendCategory.groceries,
  date: at,
  source: TxSource.sms,
  cardId: 'c1',
  accountLabel: 'Card',
  isIncome: income,
  refund: refund,
  currency: currency,
  transferKind: transfer,
);

void main() {
  // Dubai is UTC+4: 21:30 UTC on 3 Dec is 01:30 on 4 Dec in Dubai.
  const today = CalDate(2026, 12, 4);

  test('adds up yesterday in Dubai time and names the top shop', () {
    final r = dailyRecap([
      _tx('1', 'Carrefour', 120, DateTime.utc(2026, 12, 3, 8)),
      _tx('2', 'Starbucks', 25, DateTime.utc(2026, 12, 3, 12)),
      _tx('3', 'Carrefour', 35, DateTime.utc(2026, 12, 2, 21)), // 3 Dec 01:00
      // 4 Dec in Dubai: today, not yesterday.
      _tx('4', 'Noon', 500, DateTime.utc(2026, 12, 3, 21, 30)),
      // 2 Dec in Dubai.
      _tx('5', 'Lulu', 90, DateTime.utc(2026, 12, 2, 10)),
    ], today: today);
    expect(r.count, 3);
    expect(r.spent, 180);
    expect(r.topMerchant, 'Carrefour');
    expect(
      r.line,
      'Yesterday you spent AED 180 on 3 payments, most at Carrefour.',
    );
  });

  test('salary, card payments and foreign currency do not count', () {
    final r = dailyRecap([
      _tx('1', 'Salary', 20000, DateTime.utc(2026, 12, 3, 8), income: true),
      _tx(
        '2',
        'Mashreq',
        3000,
        DateTime.utc(2026, 12, 3, 9),
        transfer: 'card_bill',
      ),
      _tx('3', 'Amazon US', 50, DateTime.utc(2026, 12, 3, 9), currency: 'USD'),
    ], today: today);
    expect(r.line, 'Nothing spent yesterday.');
  });

  test('a refund comes off and is not a payment', () {
    final r = dailyRecap([
      _tx('1', 'Noon', 200, DateTime.utc(2026, 12, 3, 8)),
      _tx(
        '2',
        'Noon',
        50,
        DateTime.utc(2026, 12, 3, 9),
        income: true,
        refund: true,
      ),
    ], today: today);
    expect(r.count, 1);
    expect(r.spent, 150);
    expect(r.line, 'Yesterday you spent AED 150 at Noon.');
  });

  test('works across a month and year edge', () {
    final r = dailyRecap([
      _tx('1', 'Spinneys', 64, DateTime.utc(2026, 12, 31, 10)),
    ], today: const CalDate(2027, 1, 1));
    expect(r.line, 'Yesterday you spent AED 64 at Spinneys.');
  });
}
