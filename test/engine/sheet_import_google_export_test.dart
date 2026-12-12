import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/budget_file.dart';
import 'package:pulse/core/engine/sheet_import.dart';

/// A synthetic workbook shaped like a real Google Sheets ".xlsx" download of
/// a personal budget (tool/make_google_sheet_fixture.py). The CSV fixtures
/// spell months as text; a real export holds the month headers as dates, so
/// the Budget tab was never read and no limits were set.
SheetAnalysis _read() => analyzeSheets(
  readBudgetFile(
    File('test/fixtures/sheets/google_export.xlsx').readAsBytesSync(),
    'sheet.xlsx',
  ),
);

void main() {
  final a = _read();
  SheetLabel l(String name) =>
      a.labels.values.firstWhere((x) => x.label.toLowerCase() == name);

  test('the Budget tab is read even though its month headers are dates', () {
    expect(a.kinds, contains(SheetKind.monthlyGrid));
    expect(a.sheetsRead, containsAll(['Ledger', 'Budget']));
    expect(l('rent').budget['2026-12-01'], 300000);
    expect(l('rent').budget.length, 12);
    // A limit that changes mid-year keeps both amounts.
    expect(l('phone bill').budget['2026-06-01'], 10000);
    expect(l('phone bill').budget['2026-07-01'], 12000);
    expect(l('rent').group, 'FIXED');
    expect(l('parking').group, 'FLEXIBLE');
  });

  test('group totals and summary rows are not budget lines', () {
    final names = a.labels.values.map((x) => x.label.toLowerCase()).toSet();
    expect(names, isNot(contains('group total')));
    expect(names, isNot(contains('total spent')));
    expect(names, isNot(contains('saved')));
  });

  test(
    'splits are kept aside; adjustments and investments left out, and say so',
    () {
      // Splits are preserved as who-owes-whom, never counted as spending
      // again (#340); the other tabs are left out and named.
      expect(a.splits, isNotEmpty);
      expect(a.sheetsRead, isNot(contains('Adjust')));
      expect(a.sheetsRead, isNot(contains('Investments')));
      expect(a.warnings.join('\n'), contains('"Splits" tab'));
      expect(a.warnings.join('\n'), contains('"Investments" tab'));
      // The Adjust tab's 999 must not replace the Groceries budget.
      expect(l('groceries').budget['2026-10-01'], 80000);
      final names = a.labels.values.map((x) => x.label.toLowerCase()).toSet();
      expect(names, isNot(contains('index fund')));
      expect(names, isNot(contains('dinner, alex owes me')));
    },
  );

  test('ledger payments are the history; two same-day parkings are two', () {
    final parking = a.transactions.where((t) => t.label == 'Parking');
    expect(parking.length, 2);
    // The row split down to 0 is not a payment.
    expect(a.transactions.where((t) => t.label == 'Eating out').length, 2);
    // Groceries are in the ledger, so its grid Actual is not added again.
    expect(l('groceries').actual, isEmpty);
  });

  test('an item only kept on the Budget tab keeps its Actual months', () {
    expect(l('vitamins').txCount, 0);
    expect(l('vitamins').actual['2026-08-01'], 6000);
    expect(l('vitamins').actual['2026-09-01'], 6000);
  });

  test('a year cell exported as a number (2026.0) sets the year', () {
    final g = analyzeSheets({
      'Budget': [
        ['BUDGET', '2025.0'],
        ['Item', 'Jan', 'Feb', 'Mar'],
        ['Rent', '100', '100', '100'],
      ],
    }, year: 2030);
    expect(g.labels.values.single.budget.keys, contains('2025-01-01'));
  });

  test('date headers that run across a new year keep each month\'s year', () {
    // Dec 2025, Jan 2026, Feb 2026 as Excel serials.
    final g = analyzeSheets({
      'Budget': [
        ['Item', '46000', '46023', '46054'],
        ['Rent', '100', '200', '300'],
      ],
    });
    final b = g.labels.values.single.budget;
    expect(b['2025-12-01'], 10000);
    expect(b['2026-01-01'], 20000);
    expect(b['2026-02-01'], 30000);
  });

  test('a lone name-and-amount list still works when it is the whole file', () {
    final f = analyzeSheets({
      'Sheet1': [
        ['Category', 'Monthly budget'],
        ['Rent', '2000'],
        ['Groceries', '600'],
      ],
    });
    expect(f.kinds, {SheetKind.flatList});
    expect(f.labels.length, 2);
  });

  test('a ledger of shop names never adds the grid\'s Actual on top', () {
    final g = analyzeSheets({
      'Ledger': [
        ['Date', 'Item', 'Amount'],
        ['2026-08-03', 'Lulu', '200'],
        ['2026-08-09', 'Carrefour', '150'],
      ],
      'Budget': [
        ['Item', 'Type', 'Jan', 'Feb', 'Aug'],
        ['Groceries', 'Budget', '600', '600', '600'],
        ['', 'Actual', '0', '0', '350'],
      ],
    });
    final groceries = g.labels.values.firstWhere((x) => x.label == 'Groceries');
    expect(groceries.actual, isEmpty);
    expect(g.transactions, hasLength(2));
  });
}
