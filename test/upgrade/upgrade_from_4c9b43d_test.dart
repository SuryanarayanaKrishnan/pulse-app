// A tester on build 4c9b43d (schema v17) installs this build. The
// database in test/fixtures/upgrade/ was written by 4c9b43d's own code (see
// seed_4c9b43d.dart.txt there): cards, accounts, payments in four
// currencies, a refund, a card bill, splits with a settlement, budgets, a
// custom category, goals, jewellery, documents, a fund with a SIP, manual
// assets and loans, a household, preferences and vault entries. All data is
// synthetic. Next to it is what every main screen showed on 4c9b43d.
//
// This opens a copy of that file with the new code, exactly as the app does
// (encrypted, real migration), and proves nothing is lost or changed.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/household/household_keys.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/db_key.dart';
import 'package:pulse/data/local/open_native.dart';
import 'package:pulse/data/local/reminders.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/household/household_providers.dart';

import 'upgrade_snapshot.dart';

class _Reminders implements Reminders {
  final scheduled = <int, String>{};
  @override
  Future<void> init() async {}
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<bool?> allowed() async => true;
  @override
  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime at,
  }) async => scheduled[id] = '$title|$body|${at.toUtc().toIso8601String()}';
  @override
  Future<void> cancel(int id) async => scheduled.remove(id);
}

/// The fixture's database key (synthetic, written by the seed).
const fixtureDbKey =
    '0f1e2d3c4b5a69788796a5b4c3d2e1f00f1e2d3c4b5a69788796a5b4c3d2e1f0';

const _fixtures = 'test/fixtures/upgrade';

/// The moment the fixture was written (Dubai 20 Dec 2026, 12:00); the new
/// build is opened at the same moment so "this month" is the same month.
final _seededAt = DateTime.utc(2026, 12, 20, 8);

Object? _json(String name) => jsonDecode(
  File('$_fixtures/$name').readAsStringSync()
  // The cash pot reads "Cash" now, not "Cash On hand" (#734).
  .replaceAll('|Cash|On hand|cash|', '|Cash||cash|'),
);

Object? _enc(Object? v) => v is Uint8List ? {'blob': base64Encode(v)} : v;

/// Through JSON and back, so numbers compare the way the fixture stored them.
Object? _plain(Object? v) => jsonDecode(jsonEncode(v, toEncodable: _enc));

/// One phone after the update: the migrated file, its preferences and the
/// real provider graph.
class _Phone {
  _Phone(this.db, this.c, this.kv, this.reminders);
  final PulseDatabase db;
  final ProviderContainer c;
  final MemoryKvStore kv;
  final _Reminders reminders;

  void refresh() {
    for (final ProviderOrFamily p in [
      repositoryProvider,
      transactionsProvider,
      myCardsProvider,
      bankAccountsProvider,
      assetsProvider,
      netWorthProvider,
      budgetPlanProvider,
      currentFlexPlanProvider,
      budgetProvider,
      safeToSpendProvider,
      cashflowProvider,
      jewelleryProvider,
      fundsProvider,
      upcomingProvider,
      priceBookProvider,
    ]) {
      c.invalidate(p);
    }
  }
}

/// Copies the fixture into a fresh "app support" folder, as the update
/// leaves it, and opens it the way the app does.
Future<(PulseDatabase, Directory)> _openCopy() async {
  final dir = await Directory.systemTemp.createTemp('pulse_upgrade');
  addTearDown(() => dir.delete(recursive: true));
  File('$_fixtures/pulse.db').copySync('${dir.path}/pulse.db');
  final db = await openEncryptedDatabase(
    keys: MemoryKeyStore(fixtureDbKey),
    directory: dir,
    background: false,
  );
  addTearDown(db.close);
  return (db, dir);
}

Future<_Phone> _boot(PulseDatabase db) async {
  // App start: the bundled catalog is loaded on every open.
  await CatalogService(
    db: db,
    bundled: () async => File('assets/catalog/cards.json').readAsStringSync(),
  ).loadBundled();
  final kv = MemoryKvStore()
    ..data.addAll((_json('kv.json')! as Map).cast<String, String>());
  final reminders = _Reminders();
  final c = ProviderContainer(
    overrides: [
      databaseHolderProvider.overrideWith(() => DatabaseHolder(db)),
      analyticsProvider.overrideWithValue(NoopAnalytics()),
      kvStoreProvider.overrideWithValue(kv),
      remindersProvider.overrideWithValue(reminders),
      householdKeyStoreProvider.overrideWithValue(MemoryHouseholdKeyStore()),
    ],
  );
  addTearDown(c.dispose);
  await Future<void>.delayed(Duration.zero);
  return _Phone(db, c, kv, reminders);
}

Future<List<Map<String, Object?>>> _tableInfo(
  PulseDatabase db,
  String t,
) async {
  final rows = await db.customSelect('PRAGMA table_info("$t")').get();
  return [
    for (final r in rows)
      {
        'name': r.data['name'],
        'type': r.data['type'],
        'notnull': r.data['notnull'],
        'dflt': r.data['dflt_value'],
        'pk': r.data['pk'],
      },
  ];
}

Future<Set<String>> _objects(PulseDatabase db, String type) async => {
  for (final r
      in await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = '$type' "
            "AND name NOT LIKE 'sqlite_%'",
          )
          .get())
    r.read<String>('name'),
};

/// Columns added since v17, with what an old row must read as: splits from
/// before the rupee ones (#632) are dirhams.
const _newColumns = <String, Map<String, Object?>>{
  'split_groups': {'currency': 'AED'},
  'split_expenses': {'original_amount_minor': null, 'original_currency': null},
  'net_worth_snapshots': {'currency': 'AED'},
};

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late DateTime Function() prevClock;

  setUp(() {
    prevClock = AppClock.source;
    AppClock.source = () => _seededAt;
  });
  tearDown(() => AppClock.source = prevClock);

  test('the fixture really is a 4c9b43d (v17) database', () {
    final meta = _json('meta.json')! as Map;
    expect(meta['schema_version'], 17);
    expect(meta['built_from'], '4c9b43d');
    final head = File('$_fixtures/pulse.db').openSync().readSync(16);
    expect(
      ascii.decode(head, allowInvalid: true),
      isNot(startsWith('SQLite format 3')),
      reason: 'the fixture is encrypted, like a real phone',
    );
  });

  test('every row of every v17 table is kept, column for column', () async {
    final (db, _) = await _openCopy();
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.data['user_version'], PulseDatabase.currentSchemaVersion);

    final before = (_json('raw_tables.json')! as Map).cast<String, Object?>();
    final after = _plain(await rawTables(db))! as Map<String, Object?>;

    for (final t in before.keys) {
      expect(after.containsKey(t), isTrue, reason: 'table $t still exists');
      final old = (before[t]! as List).cast<Map<String, Object?>>();
      final now = (after[t]! as List).cast<Map<String, Object?>>();
      expect(now.length, old.length, reason: '$t keeps every row');
      for (var i = 0; i < old.length; i++) {
        final cols = old[i].keys.toSet();
        final fresh = now[i].keys.toSet().difference(cols);
        expect(
          fresh,
          _newColumns[t]?.keys.toSet() ?? isEmpty,
          reason: 'the only new columns on $t',
        );
        for (final c in fresh) {
          expect(now[i][c], _newColumns[t]![c], reason: '$t.$c on an old row');
        }
        expect(
          {for (final k in cols) k: now[i][k]},
          old[i],
          reason: '$t row $i unchanged',
        );
      }
    }
    // Tables added since v17, if any, start empty.
    final added = after.keys.toSet().difference(before.keys.toSet());
    for (final t in added) {
      expect(after[t], isEmpty, reason: 'new table $t starts empty');
    }
  });

  test('the migrated schema is the same as a fresh install', () async {
    final (migrated, _) = await _openCopy();
    final fresh = PulseDatabase(NativeDatabase.memory());
    addTearDown(fresh.close);
    await fresh.customSelect('SELECT 1').get();
    final tables = await _objects(fresh, 'table');
    expect(await _objects(migrated, 'table'), tables);
    expect(
      await _objects(migrated, 'index'),
      await _objects(fresh, 'index'),
      reason: 'same indexes',
    );
    for (final t in tables) {
      expect(
        await _tableInfo(migrated, t),
        await _tableInfo(fresh, t),
        reason: 'columns of $t match a fresh install',
      );
    }
    final fk = await migrated.customSelect('PRAGMA foreign_key_check').get();
    expect(fk, isEmpty, reason: 'no broken references after the migration');
    final ok = await migrated
        .customSelect('PRAGMA integrity_check')
        .getSingle();
    expect(ok.data.values.first, 'ok');
  });

  test('every main screen reads the same as on 4c9b43d', () async {
    final (db, _) = await _openCopy();
    final p = await _boot(db);
    final want = _json('snapshot.json')! as Map<String, Object?>;
    final got = _plain(await upgradeSnapshot(p.c))! as Map<String, Object?>;
    expect(got.keys.toSet(), want.keys.toSet());
    for (final k in want.keys) {
      expect(got[k], want[k], reason: '"$k" reads the same after the update');
    }
  });

  test('reminders on first start after the update match 4c9b43d', () async {
    final (db, _) = await _openCopy();
    final p = await _boot(db);
    // What the app does on open (WealthService reminders).
    await p.c.read(wealthServiceProvider).rescheduleReminders();
    final before = (_json('reminders.json')! as Map).cast<String, String>();
    expect(
      {for (final e in p.reminders.scheduled.entries) '${e.key}': e.value},
      before,
      reason: 'the same reminders, same ids, nothing new and nothing lost',
    );
  });
}
