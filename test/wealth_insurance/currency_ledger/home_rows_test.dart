import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/budget_overrun.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/fx_rows.dart';
import 'package:pulse/data/local/home_rows.dart';
import 'package:pulse/data/models.dart';

TxRow _row(String id, String ccy, int minor, {String tags = '[]'}) => TxRow(
  id: id,
  accountId: 'a1',
  amountMinor: minor,
  currency: ccy,
  direction: 'debit',
  postedAt: DateTime.utc(2026, 12, 9, 8),
  source: 'manual',
  sources: '[]',
  tags: tags,
  reviewed: true,
  excludeFromBudget: false,
  statementLocked: false,
  createdAt: DateTime.utc(2026, 12, 9),
  owner: 'me',
  isPrivate: false,
);

Transaction _tx({
  String currency = 'AED',
  double amount = 100,
  String home = 'AED',
  double? homeValue,
  double others = 0,
  bool refund = false,
}) => Transaction(
  id: 't',
  merchant: 'Shop',
  amount: amount,
  category: SpendCategory.groceries,
  date: DateTime.utc(2026, 12, 9),
  source: TxSource.manual,
  cardId: 'a1',
  accountLabel: 'Card',
  currency: currency,
  othersShare: others,
  refund: refund,
  isIncome: refund,
  homeCurrency: home,
  homeValue: homeValue,
);

void main() {
  final book = bundledPriceBook();
  final aedToInr = book.fxTo('AED', 'INR')!;

  group('rows in the home currency', () {
    test('AED home returns the very same rows', () {
      final rows = rowsInAed([
        _row('1', 'AED', 1000),
        _row('2', 'INR', 100000),
      ], book);
      expect(identical(rowsInHome(rows, 'AED', book), rows), isTrue);
    });

    test('a rupee row converted to AED goes back to its exact rupees', () {
      final loaded = rowInAed(_row('2', 'INR', 100000), book);
      expect(loaded.currency, 'AED');
      final home = rowInHome(loaded, 'INR', book);
      expect(home.currency, 'INR');
      expect(home.amountMinor, 100000);
      expect(home.tags, '[]', reason: 'no leftover fx note');
    });

    test('an AED row crosses to rupees once, marked approximate', () {
      final home = rowInHome(_row('1', 'AED', 20000), 'INR', book);
      expect(home.currency, 'INR');
      expect(home.amountMinor, (20000 * aedToInr).round());
      expect(home.tags, contains('fx:AED:20000:approx'));
    });

    test('a USD row with the AED the bank billed uses that AED', () {
      final raw = _row('3', 'USD', 1000, tags: '["aed_billed:3700"]');
      final home = rowInHome(rowInAed(raw, book), 'INR', book);
      expect(home.amountMinor, (3700 * aedToInr).round());
    });

    test('a currency with no rate stays out', () {
      final home = rowInHome(rowInAed(_row('4', 'XYZ', 5), book), 'INR', book);
      expect(home.currency, 'XYZ');
    });

    test('AED fils in rupees', () {
      expect(aedMinorInHome(5000, 'AED', book), 5000);
      expect(aedMinorInHome(5000, 'INR', book), (5000 * aedToInr).round());
    });
  });

  group('spendAmount follows the home currency', () {
    test('AED home: as before (foreign payments add nothing)', () {
      expect(_tx().spendAmount, 100);
      expect(_tx(others: 40).spendAmount, 60);
      expect(_tx(refund: true).spendAmount, -100);
      expect(_tx(currency: 'INR').spendAmount, 0);
    });

    test('INR home: converted figure, split share in proportion', () {
      final t = _tx(home: 'INR', homeValue: 2353, others: 25);
      expect(t.inHome, isTrue);
      expect(t.spendAmount, closeTo(2353 * 0.75, 1e-9));
      expect(_tx(home: 'INR').spendAmount, 0, reason: 'no rate, no figure');
      expect(_tx(currency: 'INR', amount: 1000, home: 'INR').spendAmount, 1000);
    });

    test('a new amount moves the home figure in proportion', () {
      final t = _tx(home: 'INR', homeValue: 2353).copyWith(amount: 50);
      expect(t.homeAmount, closeTo(1176.5, 1e-9));
    });
  });

  test('overrun wording in the home currency; AED unchanged', () {
    expect(homeWhole(123456), aedWhole(123456));
    expect(homeWhole(12345600, 'INR'), '₹1,23,456');
    expect(raiseLabel(120000), 'Raise to AED 1,200');
    expect(raiseLabel(120000, currency: 'INR'), 'Raise to ₹1,200');
  });
}
