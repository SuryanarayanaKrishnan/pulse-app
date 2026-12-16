import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/local/database.dart';

import '../drift/generated/schema.dart';
import '../drift/generated/schema_v16.dart' as v16;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;
  setUpAll(() => verifier = SchemaVerifier(GeneratedHelper()));

  test('v16 to v17: the made-up "you and Ali" groups become splits with Ali; '
      'real groups stay groups', () async {
    final schema = await verifier.schemaAt(16);
    final seed = v16.DatabaseAtV16(schema.newConnection());
    for (final sql in [
      // Made for a one-tap split with Ali.
      "INSERT INTO split_groups (id, name, emoji, created_at) "
          "VALUES ('g1', 'Ali', '🙂', 0)",
      "INSERT INTO split_members (group_id, id, name, color_value) "
          "VALUES ('g1', 'me', 'You', 0), ('g1', 'm1', 'Ali', 0)",
      // A real group with the same two people.
      "INSERT INTO split_groups (id, name, emoji, created_at) "
          "VALUES ('g2', 'Flat', '🏠', 0)",
      "INSERT INTO split_members (group_id, id, name, color_value) "
          "VALUES ('g2', 'me', 'You', 0), ('g2', 'm2', 'Ali', 0)",
    ]) {
      await seed.customStatement(sql);
    }
    await seed.close();

    final db = PulseDatabase(schema.newConnection());
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 17);

    final kinds = {
      for (final r
          in await db.customSelect('SELECT id, kind FROM split_groups').get())
        r.read<String>('id'): r.read<String>('kind'),
    };
    expect(kinds, {'g1': 'direct', 'g2': 'group'});
    final people = await db
        .customSelect('SELECT COUNT(*) AS n FROM split_people')
        .getSingle();
    expect(people.read<int>('n'), 0, reason: 'linked when the app opens');
  });
}
