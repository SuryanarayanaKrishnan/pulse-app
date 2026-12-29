import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/models.dart';

/// The first open after payday (#723): Home, Budget and Recent all read the
/// ledger at once, and each read may be the one that writes the planned
/// salary.
void main() {
  late DateTime now;
  late PulseDatabase db;
  late LocalPulseRepository repo;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    now = DateTime.utc(2026, 12, 24, 8); // the day before payday, Dubai
    db = PulseDatabase(NativeDatabase.memory());
    final catalog = CatalogService(
      db: db,
      bundled: () async =>
          File('test/fixtures/catalog/cards_small.json').readAsStringSync(),
    );
    await catalog.loadBundled();
    final pipeline = IngestPipeline(db, clock: () => now);
    repo = LocalPulseRepository(
      db: db,
      catalog: catalog,
      pipeline: pipeline,
      clock: () => now,
    );
    addTearDown(() async {
      await pipeline.dispose();
      await db.close();
    });
  });

  Future<List<Object?>> openTheApp() => Future.wait<Object?>([
    repo.safeToSpend(),
    repo.transactionsPage(),
    repo.safeToSpend(),
    repo.healthScore(),
    repo.transactionsPage(),
  ]);

  test('everything that reads at once on payday gets an answer', () async {
    await repo.setManualSalary(
      const ManualSalary(amountMinor: 1400000, day: 25),
    );
    expect(await db.select(db.transactions).get(), isEmpty);

    now = DateTime.utc(2026, 12, 27, 8); // payday has passed
    await openTheApp();

    final rows = await db.select(db.transactions).get();
    expect(rows.map((r) => r.id), ['salary-plan-2026-12']);
    expect(rows.single.amountMinor, 1400000);
  });

  test('the parallel reads make one Cash pot, not several', () async {
    await repo.setManualSalary(
      const ManualSalary(amountMinor: 1400000, day: 25),
    );
    now = DateTime.utc(2026, 12, 27, 8);
    await openTheApp();
    final cash = await (db.select(
      db.accounts,
    )..where((a) => a.type.equals('cash'))).get();
    expect(cash, hasLength(1));
  });

  test('every payday of a year works, and reopening adds nothing', () async {
    await repo.setManualSalary(
      const ManualSalary(amountMinor: 1400000, day: 25),
    );
    for (var m = 1; m <= 12; m++) {
      now = DateTime.utc(2027, m, 26, 8);
      await openTheApp();
      await openTheApp();
    }
    final ids = (await db.select(db.transactions).get()).map((r) => r.id);
    expect(ids, hasLength(12));
    expect(ids.toSet(), hasLength(12));
  });

  test('a planned salary the person deleted stays deleted', () async {
    await repo.setManualSalary(
      const ManualSalary(amountMinor: 1400000, day: 25),
    );
    now = DateTime.utc(2026, 12, 27, 8);
    await openTheApp();
    await repo.deleteTransaction('salary-plan-2026-12');
    await openTheApp();
    final page = await repo.transactionsPage();
    expect(page.items, isEmpty);
  });
}
