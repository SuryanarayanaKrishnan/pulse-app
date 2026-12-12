import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/recurring.dart' show customCadence;
import 'package:pulse/core/engine/recurring_overrides.dart';
import 'package:pulse/core/sync/sync_scope.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/recurring_service.dart';

final _now = DateTime.utc(2026, 3, 12, 8); // 12 March, Dubai

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  const gym = RecOverride(
    key: 'example gym',
    manual: true,
    name: 'Example Gym',
    amountMinor: 25000,
    cadence: 'monthly',
    nextOn: CalDate(2026, 3, 20),
    accountId: 'card-1',
    categoryId: 'health',
  );

  for (final (name, make) in [
    ('on the phone', () {
      final db = PulseDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      return DriftRecurringStore(db) as RecurringStore;
    }),
    ('in memory (demo)', () => MemoryRecurringStore() as RecurringStore),
  ]) {
    group('RecurringStore overrides $name', () {
      test('save, read back, replace and delete', () async {
        final store = make();
        expect(await store.overrides(), isEmpty);
        await store.saveOverride(gym);
        var back = (await store.overrides()).single;
        expect(back.key, 'example gym');
        expect(back.manual, isTrue);
        expect(back.name, 'Example Gym');
        expect(back.amountMinor, 25000);
        expect(back.cadence, 'monthly');
        expect(back.nextOn, const CalDate(2026, 3, 20));
        expect(back.accountId, 'card-1');
        expect(back.categoryId, 'health');
        expect(back.stoppedOn, isNull);

        await store.saveOverride(
          gym.copyWith(
            cadence: customCadence(45),
            stoppedOn: const CalDate(2026, 3, 1),
          ),
        );
        back = (await store.overrides()).single;
        expect(back.cadence, 'custom:45');
        expect(back.stoppedOn, const CalDate(2026, 3, 1));

        await store.deleteOverride('example gym');
        expect(await store.overrides(), isEmpty);
      });
    });
  }

  test('edits of a detected series keep only what changed', () async {
    final db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final store = DriftRecurringStore(db);
    await store.saveOverride(
      const RecOverride(key: 'example stream', amountMinor: 4900),
    );
    final back = (await store.overrides()).single;
    expect(back.manual, isFalse);
    expect(back.amountMinor, 4900);
    expect(back.name, isNull);
    expect(back.cadence, isNull);
    expect(back.nextOn, isNull);
  });

  test('overrides sync to your other devices like the choices', () {
    expect(syncedTables, contains('recurring_overrides'));
    expect(syncedTables, contains('recurring_choices'));
  });

  test('a hand-added subscription counts in the bills Safe to spend '
      'keeps back', () async {
    final db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalog = CatalogService(
      db: db,
      bundled: () async =>
          File('test/fixtures/catalog/cards_small.json').readAsStringSync(),
    );
    await catalog.loadBundled();
    final pipeline = IngestPipeline(db, clock: () => _now);
    addTearDown(pipeline.dispose);
    final repo = LocalPulseRepository(
      db: db,
      catalog: catalog,
      pipeline: pipeline,
      clock: () => _now,
    );
    final before = (await repo.safeToSpend()).bills;
    await DriftRecurringStore(db).saveOverride(gym);
    final withGym = (await repo.safeToSpend()).bills;
    expect(withGym - before, 250);
    // Stopped: no longer kept back.
    await DriftRecurringStore(
      db,
    ).saveOverride(gym.copyWith(stoppedOn: const CalDate(2026, 3, 12)));
    expect((await repo.safeToSpend()).bills, before);
  });
}
