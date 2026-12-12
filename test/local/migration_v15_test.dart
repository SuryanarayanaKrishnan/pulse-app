import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/local/database.dart';

import '../drift/generated/schema.dart';
import '../drift/generated/schema_v14.dart' as v14;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;
  setUpAll(() => verifier = SchemaVerifier(GeneratedHelper()));

  test('v14 to v15 adds recurring overrides and keeps the choices', () async {
    final schema = await verifier.schemaAt(14);
    final seed = v14.DatabaseAtV14(schema.newConnection());
    await seed.customStatement(
      "INSERT INTO recurring_choices (series_key, choice, merchant, decided_at) "
      "VALUES ('example stream', 'confirmed', 'Example Stream', 0)",
    );
    await seed.close();

    final db = PulseDatabase(schema.newConnection());
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 15);

    final c = await db
        .customSelect('SELECT series_key, choice FROM recurring_choices')
        .getSingle();
    expect(c.read<String>('choice'), 'confirmed');
    final n = await db
        .customSelect('SELECT COUNT(*) AS n FROM recurring_overrides')
        .getSingle();
    expect(n.read<int>('n'), 0);
  });
}
