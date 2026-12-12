import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/features/home/dashboard/dashboard_tiles.dart'
    show spentTodayLine;

final _now = DateTime.utc(2026, 3, 12, 8);

Future<LocalPulseRepository> _repo() async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final db = PulseDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  final catalog = CatalogService(
    db: db,
    bundled: () async =>
        File('test/fixtures/catalog/cards_small.json').readAsStringSync(),
  );
  await catalog.loadBundled();
  final pipeline = IngestPipeline(db, clock: () => _now);
  addTearDown(pipeline.dispose);
  return LocalPulseRepository(
    db: db,
    catalog: catalog,
    pipeline: pipeline,
    clock: () => _now,
  );
}

BudgetOverview _b(double spent, int n) => BudgetOverview(
  planned: 0,
  spent: spent,
  daysLeft: 10,
  daysInMonth: 30,
  lines: const [],
  trend: const [],
  topMerchants: const [],
  byCard: const {},
  byAccount: const {},
  autoCaptured: 0,
  manual: 0,
  spentToday: spent,
  paymentsToday: n,
);

void main() {
  test('budget overview counts only today\'s spending', () async {
    final repo = await _repo();
    await repo.addManualTransaction(
      merchant: 'Cafe',
      amount: 30,
      category: SpendCategory.dining,
      date: DateTime.utc(2026, 3, 12, 6),
    );
    await repo.addManualTransaction(
      merchant: 'Grocer',
      amount: 50,
      category: SpendCategory.groceries,
      date: DateTime.utc(2026, 3, 12, 7),
    );
    await repo.addManualTransaction(
      merchant: 'Yesterday',
      amount: 200,
      category: SpendCategory.dining,
      date: DateTime.utc(2026, 3, 11, 9),
    );
    final b = await repo.budgetOverview();
    expect(b.spentToday, 80);
    expect(b.paymentsToday, 2);
    expect(b.spent, greaterThanOrEqualTo(280));
  });

  test('nothing spent today shows no line', () async {
    final repo = await _repo();
    final b = await repo.budgetOverview();
    expect(b.spentToday, 0);
    expect(spentTodayLine(b), isNull);
    expect(spentTodayLine(null), isNull);
  });

  test('the line says what today took and that it is already counted', () {
    expect(
      spentTodayLine(_b(80, 3)),
      'Spent today: AED 80 across 3 payments, already taken off.',
    );
    expect(
      spentTodayLine(_b(45, 1)),
      'Spent today: AED 45, already taken off.',
    );
  });
}
