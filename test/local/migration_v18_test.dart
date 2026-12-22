import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/local/database.dart';

import '../drift/generated/schema.dart';
import '../drift/generated/schema_v17.dart' as v17;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;
  setUpAll(() => verifier = SchemaVerifier(GeneratedHelper()));

  test('v17 to v18 adds insurance tables and keeps every asset', () async {
    final schema = await verifier.schemaAt(17);
    final seed = v17.DatabaseAtV17(schema.newConnection());
    await seed.customStatement(
      "INSERT INTO assets (id, kind, name, currency, manual_value_minor, meta, created_at) "
      "VALUES ('a1', 'vehicle', 'Car', 'AED', 9000000, '{}', 0), "
      "('a2', 'fd', 'Deposit', 'INR', 50000000, '{}', 0)",
    );
    await seed.close();

    final db = PulseDatabase(schema.newConnection());
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 18);

    final assets = await db
        .customSelect('SELECT id, currency FROM assets ORDER BY id')
        .get();
    expect([for (final r in assets) r.read<String>('id')], ['a1', 'a2']);
    expect(assets.last.read<String>('currency'), 'INR');
    final policies = await db
        .customSelect('SELECT COUNT(*) AS n FROM insurance_policies')
        .getSingle();
    expect(policies.read<int>('n'), 0);
  });
}
