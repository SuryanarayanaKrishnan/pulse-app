import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/local/database.dart';

import '../drift/generated/schema.dart';
import '../drift/generated/schema_v19.dart' as v19;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;
  setUpAll(() => verifier = SchemaVerifier(GeneratedHelper()));

  test('v19 to v20 gives every split group AED and keeps every split row '
      'as it was', () async {
    final schema = await verifier.schemaAt(19);
    final seed = v19.DatabaseAtV19(schema.newConnection());
    await seed.customStatement(
      'INSERT INTO split_groups (id, name, emoji, kind, created_at) VALUES '
      "('g1', 'Flat', '🏠', 'group', 0), ('g2', 'Ali', '🙂', 'direct', 1)",
    );
    await seed.customStatement(
      'INSERT INTO split_members (group_id, id, name, color_value, created_at) '
      "VALUES ('g1', 'me', 'You', 1, 0), ('g1', 'm1', 'Sara', 2, 0), "
      "('g2', 'me', 'You', 1, 0), ('g2', 'm2', 'Ali', 3, 0)",
    );
    await seed.customStatement(
      'INSERT INTO split_expenses '
      '(id, group_id, title, paid_by, amount_minor, participants, shares, '
      'date, transaction_id) VALUES '
      "('e1', 'g1', 'Rent', 'me', 600000, '[\"me\",\"m1\"]', NULL, 10, 't1'), "
      "('e2', 'g2', 'Lunch', 'm2', 9000, '[\"me\",\"m2\"]', "
      "'{\"me\":3000,\"m2\":6000}', 20, NULL)",
    );
    await seed.customStatement(
      'INSERT INTO split_settlements '
      '(id, group_id, from_member, to_member, amount_minor, date, status, method) '
      "VALUES ('s1', 'g1', 'm1', 'me', 100000, 30, 'confirmed', 'aani')",
    );
    await seed.close();

    final db = PulseDatabase(schema.newConnection());
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 20);

    final groups = await db
        .customSelect(
          'SELECT id, name, kind, currency FROM split_groups ORDER BY id',
        )
        .get();
    expect(
      [for (final g in groups) g.data],
      [
        {'id': 'g1', 'name': 'Flat', 'kind': 'group', 'currency': 'AED'},
        {'id': 'g2', 'name': 'Ali', 'kind': 'direct', 'currency': 'AED'},
      ],
    );
    final expenses = await db
        .customSelect(
          'SELECT id, amount_minor, shares, transaction_id, '
          'original_amount_minor, original_currency FROM split_expenses '
          'ORDER BY id',
        )
        .get();
    expect(
      [for (final e in expenses) e.data],
      [
        {
          'id': 'e1',
          'amount_minor': 600000,
          'shares': null,
          'transaction_id': 't1',
          'original_amount_minor': null,
          'original_currency': null,
        },
        {
          'id': 'e2',
          'amount_minor': 9000,
          'shares': '{"me":3000,"m2":6000}',
          'transaction_id': null,
          'original_amount_minor': null,
          'original_currency': null,
        },
      ],
    );
    final members = await db
        .customSelect('SELECT COUNT(*) AS n FROM split_members')
        .getSingle();
    expect(members.read<int>('n'), 4);
    final settled = await db
        .customSelect('SELECT amount_minor, status FROM split_settlements')
        .getSingle();
    expect(settled.data, {'amount_minor': 100000, 'status': 'confirmed'});
  });

  test(
    'a fresh install at v20 makes new groups AED unless told otherwise',
    () async {
      final schema = await verifier.schemaAt(20);
      final db = PulseDatabase(schema.newConnection());
      addTearDown(db.close);
      await db.customStatement(
        "INSERT INTO split_groups (id, name) VALUES ('g', 'Trip')",
      );
      final row = await db
          .customSelect("SELECT currency FROM split_groups WHERE id = 'g'")
          .getSingle();
      expect(row.read<String>('currency'), 'AED');
    },
  );
}
