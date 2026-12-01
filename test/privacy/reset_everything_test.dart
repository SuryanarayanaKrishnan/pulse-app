import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/privacy/reset_everything.dart';
import 'package:pulse/data/local/database.dart';

void main() {
  test(
    'wipeLedger removes every row, including settings and accounts',
    () async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final db = PulseDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db
          .into(db.appSettings)
          .insert(AppSettingsCompanion.insert(key: 'name', value: 'Sam'));
      expect(await db.select(db.appSettings).get(), isNotEmpty);

      await wipeLedger(db);

      expect(await db.select(db.categories).get(), isEmpty);
      expect(await db.select(db.appSettings).get(), isEmpty);
      expect(await db.select(db.transactions).get(), isEmpty);
      expect(await db.select(db.accounts).get(), isEmpty);
      // Foreign keys are back on afterwards.
      final fk = await db.customSelect('PRAGMA foreign_keys').getSingle();
      expect(fk.data.values.first, 1);
    },
  );

  test('the database passphrase and backup key are never deleted', () {
    expect(keepSecureKey('pulse.db.key.v1'), isTrue);
    expect(keepSecureKey('pulse.db.key.v1.prev'), isTrue);
    expect(keepSecureKey('pulse.backup.datakey.v1'), isTrue);
    expect(keepSecureKey('pulse.household.key.v1'), isFalse);
    expect(keepSecureKey('pulse.statement_pw.v1.hsbc'), isFalse);
  });
}
