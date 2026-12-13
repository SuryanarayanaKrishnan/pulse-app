import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/local/database.dart';

import '../drift/generated/schema.dart';
import '../drift/generated/schema_v15.dart' as v15;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;
  setUpAll(() => verifier = SchemaVerifier(GeneratedHelper()));

  test('v15 to v16 adds paused_until and keeps every override', () async {
    final schema = await verifier.schemaAt(15);
    final seed = v15.DatabaseAtV15(schema.newConnection());
    await seed.customStatement(
      "INSERT INTO recurring_overrides (series_key, manual, name, stopped_on, "
      "updated_at) VALUES ('example stream', 0, 'Example Stream', "
      "'2026-11-01', 0)",
    );
    await seed.close();

    final db = PulseDatabase(schema.newConnection());
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 16);

    final r = await db
        .customSelect(
          'SELECT name, stopped_on, paused_until FROM recurring_overrides',
        )
        .getSingle();
    expect(r.read<String>('name'), 'Example Stream');
    // Stopped before the update: still stopped, not paused.
    expect(r.read<String>('stopped_on'), '2026-11-01');
    expect(r.read<String?>('paused_until'), isNull);
  });
}
