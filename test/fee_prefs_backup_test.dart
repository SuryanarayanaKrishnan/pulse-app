import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/backup/db_snapshot.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/data/fee_providers.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/providers.dart';

void main() {
  setUp(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  ProviderContainer open(PulseDatabase db, KvStore kv) => ProviderContainer(
    overrides: [
      databaseHolderProvider.overrideWith(() => DatabaseHolder(db)),
      kvStoreProvider.overrideWithValue(kv),
    ],
  );

  test(
    'fee dates are stored in the database and travel with a backup',
    () async {
      final db = PulseDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final c = open(db, MemoryKvStore());
      addTearDown(c.dispose);
      await c.read(feePrefsProvider.future);
      await c
          .read(feePrefsProvider.notifier)
          .setFeeDate('acct-1', const CalDate(2026, 12, 20));
      expect(await db.setting(feePrefsKey), contains('2026-12-20'));

      // Back up, then restore into a fresh database on "a new phone".
      final dumps = await dumpTables(db);
      final fresh = PulseDatabase(NativeDatabase.memory());
      addTearDown(fresh.close);
      await importTables(fresh, dumps);
      final c2 = open(fresh, MemoryKvStore());
      addTearDown(c2.dispose);
      final s = await c2.read(feePrefsProvider.future);
      expect(s.feeDates['acct-1'], const CalDate(2026, 12, 20));
    },
  );

  test('dates from the old preferences store are carried over once', () async {
    final db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final kv = MemoryKvStore()
      ..data[feePrefsKey] = '{"dates":{"a":"2027-01-05"},"sent":["k"]}';
    final c = open(db, kv);
    addTearDown(c.dispose);
    final s = await c.read(feePrefsProvider.future);
    expect(s.feeDates['a'], const CalDate(2027, 1, 5));
    expect(s.sent, {'k'});
    expect(await db.setting(feePrefsKey), contains('2027-01-05'));
  });

  test('restoring a different database swaps the dates', () async {
    final a = PulseDatabase(NativeDatabase.memory());
    final b = PulseDatabase(NativeDatabase.memory());
    addTearDown(a.close);
    addTearDown(b.close);
    await b.putSetting(feePrefsKey, '{"dates":{"x":"2026-09-01"},"sent":[]}');
    final c = open(a, MemoryKvStore());
    addTearDown(c.dispose);
    expect((await c.read(feePrefsProvider.future)).feeDates, isEmpty);
    c.read(databaseHolderProvider.notifier).replace(b);
    final s = await c.read(feePrefsProvider.future);
    expect(s.feeDates['x'], const CalDate(2026, 9, 1));
  });
}
