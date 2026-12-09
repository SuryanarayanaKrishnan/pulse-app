import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/budget_file.dart';
import 'package:pulse/core/engine/sheet_import.dart';
import 'package:pulse/data/providers.dart';

import 'flow_harness.dart';

/// Journey: someone imports the budget they keep in Google Sheets (downloaded
/// as .xlsx, the same bytes the link fetch gets) and the Budget tab shows the
/// sheet's limits and its spending, month for month. The fixture is synthetic
/// but shaped like a real export (tool/make_google_sheet_fixture.py).
Future<SheetAnalysis> _sheet() async => analyzeSheets(
  readBudgetFile(
    File('test/fixtures/sheets/google_export.xlsx').readAsBytesSync(),
    'sheet.xlsx',
  ),
);

Future<void> _import(Flow f) async {
  final svc = f.c.read(budgetImportServiceProvider);
  final a = await _sheet();
  await svc.apply(a, await svc.proposeMappings(a));
  f.refresh();
}

void main() {
  for (final payday in [1, 25]) {
    test('payday $payday: the Budget tab holds the sheet\'s limits', () async {
      final f = await Flow.open(now: DateTime(2026, 12, 8, 10), payday: payday);
      await _import(f);
      final tab = await f.c.read(budgetPlanProvider.future);
      // Rent 3000 + Phone 120 + Groceries 800 + Parking 50 + Eating out 400
      // + Vitamins 60: the sheet's monthly budget, nothing doubled by its
      // GROUP TOTAL rows and nothing from the Investments tab.
      expect(tab.plannedMinor, 443000);
      expect(tab.row('rent')!.plannedMinor, 300000);
      expect(tab.row('groceries')!.plannedMinor, 80000);
    });
  }

  test('August spending matches the sheet\'s TOTAL SPENT, and a second import changes nothing', () async {
    final f = await Flow.open(now: DateTime(2026, 12, 8, 10), payday: 1);
    await _import(f);
    final plan = f.c.read(budgetPlanServiceProvider);
    // 3000 + 100 + 250.50 + 4 + 4 + 120 + 60 (Vitamins, kept on the Budget tab).
    expect((await plan.view(DateTime(2026, 8))).spentMinor, 353850);
    expect((await plan.view(DateTime(2026, 9))).spentMinor, 344500);
    final before = await f.snapshot();
    await _import(f);
    expect(await f.snapshot(), equals(before));
  });
}
