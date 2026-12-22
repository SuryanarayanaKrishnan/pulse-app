import 'package:drift/drift.dart' show driftRuntimeOptions, OrderingTerm;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/local/database.dart';

import '../drift/generated/schema.dart';
import '../drift/generated/schema_v18.dart' as v18;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;
  setUpAll(() => verifier = SchemaVerifier(GeneratedHelper()));

  test('v18 to v19 adds the snapshot currency and keeps every snapshot as AED', () async {
    final schema = await verifier.schemaAt(18);
    final seed = v18.DatabaseAtV18(schema.newConnection());
    await seed.customStatement(
      'INSERT INTO net_worth_snapshots '
      '(id, snapshot_date, assets_minor, liabilities_minor, net_worth_minor, breakdown) '
      "VALUES ('s1', '2026-11-30', 500000, 100000, 400000, '{}'), "
      "('s2', '2026-12-21', 600000, 100000, 500000, '{\"src\":\"backfill\"}')",
    );
    await seed.close();

    final db = PulseDatabase(schema.newConnection());
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 19);

    final rows = await (db.select(
      db.netWorthSnapshots,
    )..orderBy([(s) => OrderingTerm.asc(s.snapshotDate)])).get();
    expect([for (final r in rows) r.id], ['s1', 's2']);
    expect([for (final r in rows) r.currency], ['AED', 'AED']);
    expect(rows.first.netWorthMinor, 400000);
    expect(rows.last.breakdown, contains('backfill'));
  });
}
