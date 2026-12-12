// Import preview: every payment in a file gets a mark before anything is
// written (new / already in Pulse / imported before), the person can untick
// or force rows, and foreign amounts keep their currency. Synthetic data only.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/sheet_import.dart';
import 'package:pulse/data/budget_import_service.dart';
import 'package:pulse/data/budget_plan_service.dart';
import 'package:pulse/data/local/budget_plan_store.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/models.dart';

Future<(LocalPulseRepository, BudgetImportService)> _setup() async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final db = PulseDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  final catalog = CatalogService(
    db: db,
    bundled: () async => File('assets/catalog/cards.json').readAsStringSync(),
  );
  await catalog.loadBundled();
  final pipeline = IngestPipeline(db, clock: DateTime.now);
  addTearDown(pipeline.dispose);
  final repo = LocalPulseRepository(
    db: db,
    catalog: catalog,
    pipeline: pipeline,
  );
  final plan = BudgetPlanService(
    store: LocalBudgetPlanStore(db),
    transactions: () => repo.transactions(),
    clock: () => DateTime(2026, 10, 15),
  );
  return (repo, BudgetImportService(repo: repo, plan: plan));
}

// A YNAB-shaped export with an invented shop, one payment Pulse already has
// (typed in on the same day), and one foreign-currency row.
const _csv =
    'Date,Payee,Category,Outflow,Inflow\n'
    '2026-10-02,Sample Grocer,Groceries,120.00,\n'
    '2026-10-03,Sample Cafe,Eating out,45.50,\n'
    '2026-10-04,Sample Online Store,Shopping,\$30.00,\n'
    '2026-10-05,Sample Employer,Salary,,9000.00\n';

void main() {
  test('amount cells and currency columns name their currency', () {
    expect(amountCurrency(r'$12.00'), 'USD');
    expect(amountCurrency('EUR 5'), 'EUR');
    expect(amountCurrency('£3.20'), 'GBP');
    expect(amountCurrency('AED 1,200'), 'AED');
    expect(amountCurrency('Dhs 40'), 'AED');
    expect(amountCurrency('1,200.00'), isNull);
    final a = analyzeCsv(
      'Date,Description,Amount,Currency\n'
      '2026-10-01,Sample Hotel,-410,EUR\n'
      '2026-10-02,Sample Taxi,-35,\n',
    );
    expect(
      a.transactions.firstWhere((t) => t.label == 'Sample Hotel').currency,
      'EUR',
    );
    expect(
      a.transactions.firstWhere((t) => t.label == 'Sample Taxi').currency,
      'AED',
    );
  });

  test('the preview marks what Pulse already has and writes nothing', () async {
    final (repo, svc) = await _setup();
    await repo.addManualTransaction(
      merchant: 'Sample Cafe',
      amount: 45.50,
      category: SpendCategory.defaults.firstWhere((c) => c.id == 'dining'),
      date: DateTime(2026, 10, 3, 12),
    );
    final before = (await repo.transactions()).length;
    final catsBefore = (await repo.categories()).length;
    final a = analyzeCsv(_csv);
    final maps = await svc.proposeMappings(a);
    final rows = await svc.previewHistory(a, maps);

    expect(rows, hasLength(4));
    ImportPreviewRow row(String name) =>
        rows.firstWhere((r) => r.tx.merchant.startsWith(name));
    expect(row('Sample Grocer').check.verdict, ImportVerdict.add);
    final cafe = row('Sample Cafe').check;
    expect(cafe.verdict, ImportVerdict.alreadyInPulse);
    expect(cafe.matchMerchant, 'Sample Cafe');
    expect(row('Sample Online Store').tx.currency, 'USD');
    expect(row('Sample Employer').tx.isIncome, isTrue);
    // Nothing written by the preview: no payments, no categories.
    expect(await repo.transactions(), hasLength(before));
    expect(await repo.categories(), hasLength(catsBefore));
  });

  test(
    'unticked rows stay out; forced duplicates go in; a re-import adds nothing',
    () async {
      final (repo, svc) = await _setup();
      await repo.addManualTransaction(
        merchant: 'Sample Cafe',
        amount: 45.50,
        category: SpendCategory.defaults.firstWhere((c) => c.id == 'dining'),
        date: DateTime(2026, 10, 3, 12),
      );
      final a = analyzeCsv(_csv);
      final maps = await svc.proposeMappings(a);
      final rows = await svc.previewHistory(a, maps);
      final grocer = rows.firstWhere(
        (r) => r.tx.merchant.startsWith('Sample Grocer'),
      );
      final cafe = rows.firstWhere(
        (r) => r.tx.merchant.startsWith('Sample Cafe'),
      );

      final r1 = await svc.apply(
        a,
        maps,
        skip: {grocer.index},
        force: {cafe.index},
      );
      expect(r1.transactionsAdded, 3); // cafe (forced), store, salary
      final txs = await repo.transactions();
      expect(txs.where((t) => t.merchant == 'Sample Grocer'), isEmpty);
      expect(txs.where((t) => t.merchant == 'Sample Cafe'), hasLength(2));

      // The second time, everything left is marked and nothing new is added.
      final again = await svc.previewHistory(a, await svc.proposeMappings(a));
      expect(
        again
            .where((r) => r.check.verdict == ImportVerdict.add)
            .map((r) => r.tx.merchant),
        ['Sample Grocer'],
      );
      final r2 = await svc.apply(
        a,
        await svc.proposeMappings(a),
        skip: {grocer.index},
      );
      expect(r2.transactionsAdded, 0);
    },
  );
}
