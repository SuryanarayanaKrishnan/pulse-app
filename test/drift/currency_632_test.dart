// #632 (schema v20): a currency per split group, and the original amount of
// an expense paid in another currency. Two checks beside the migration test
// (test/local/migration_v20_test.dart):
//
// * the tester's own build (4c9b43d, v17) upgraded in one go: the encrypted
//   fixture in test/fixtures/upgrade/ opened with the new code keeps every
//   group in AED, every expense with no original, every account in AED, and
//   takes a rupee group and a rupee account straight after;
// * an encrypted backup carries the new fields and restores them exactly.
//
// All data is synthetic.
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/backup/backup_crypto.dart';
import 'package:pulse/backup/backup_engine.dart';
import 'package:pulse/backup/backup_provider.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/db_key.dart';
import 'package:pulse/data/local/open_native.dart';
import 'package:pulse/data/local/splits_store.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/splits_util.dart';

/// The upgrade fixture's database key (synthetic, written by its seed).
const _fixtureDbKey =
    '0f1e2d3c4b5a69788796a5b4c3d2e1f00f1e2d3c4b5a69788796a5b4c3d2e1f0';

Future<PulseDatabase> _openFixtureCopy() async {
  final dir = await Directory.systemTemp.createTemp('pulse_v17_632');
  addTearDown(() => dir.delete(recursive: true));
  File('test/fixtures/upgrade/pulse.db').copySync('${dir.path}/pulse.db');
  final db = await openEncryptedDatabase(
    keys: MemoryKeyStore(_fixtureDbKey),
    directory: dir,
    background: false,
  );
  addTearDown(db.close);
  return db;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('the v17 tester build upgrades to v20: its groups and accounts are '
      'AED, its expenses have no original, balances read as before', () async {
    final db = await _openFixtureCopy();
    final v = await db.customSelect('PRAGMA user_version').getSingle();
    expect(v.data['user_version'], PulseDatabase.currentSchemaVersion);
    expect(PulseDatabase.currentSchemaVersion, 20);

    final store = LocalSplitsStore(db);
    final groups = await store.groups();
    expect(groups, isNotEmpty, reason: 'the fixture has a split group');
    for (final g in groups) {
      expect(g.currency, 'AED', reason: '${g.name} stays in dirhams');
      for (final e in g.expenses) {
        expect(e.converted, isFalse);
        expect(e.originalAmount, isNull);
      }
    }
    // The same balances the v17 build stored: amounts untouched.
    final raw = await db
        .customSelect('SELECT id, amount_minor FROM split_expenses ORDER BY id')
        .get();
    final byId = {
      for (final g in groups)
        for (final e in g.expenses) e.id: (e.amount * 100).round(),
    };
    for (final r in raw) {
      expect(byId[r.read<String>('id')], r.read<int>('amount_minor'));
    }
    final accounts = await db.select(db.accounts).get();
    expect(accounts, isNotEmpty);
    expect({for (final a in accounts) a.currency}, {'AED'});

    // Straight after the update: a rupee group with a converted expense.
    final goa = await store.createGroup(
      name: 'Goa trip',
      currency: 'INR',
      members: const [NewGroupMember(name: 'Asha')],
    );
    await store.addExpense(
      goa.id,
      inGroupCurrency(
        SplitExpense(
          id: 'e-goa',
          title: 'Ferry',
          paidBy: 'me',
          amount: 40,
          participants: ['me', goa.members.last.id],
          date: DateTime.utc(2026, 12, 20, 8),
        ),
        from: 'AED',
        to: 'INR',
        rate: 23.5,
      ),
    );
    final back = (await store.groups()).firstWhere((g) => g.id == goa.id);
    expect(back.currency, 'INR');
    expect(back.expenses.single.amount, 940);
    expect(back.expenses.single.originalAmount, 40);
    expect(back.expenses.single.originalCurrency, 'AED');
    // The old groups did not move.
    for (final g in (await store.groups()).where((g) => g.id != goa.id)) {
      expect(g.currency, 'AED');
    }
  });

  test('an encrypted backup carries each group\'s and account\'s currency '
      'and every original amount, and restores them exactly', () async {
    final db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            id: 'acc-inr',
            type: 'bank',
            name: 'Savings',
            institution: const Value('Example Bank India'),
            currency: const Value('INR'),
            balanceAnchorMinor: const Value(10000000),
          ),
        );
    final store = LocalSplitsStore(db);
    final g = await store.createGroup(
      name: 'Goa trip',
      currency: 'INR',
      members: const [NewGroupMember(name: 'Asha')],
    );
    await store.addExpense(
      g.id,
      inGroupCurrency(
        SplitExpense(
          id: 'e1',
          title: 'Ferry',
          paidBy: 'me',
          amount: 40,
          participants: ['me', g.members.last.id],
          date: DateTime.utc(2026, 12, 20, 8),
          shares: {'me': 15, g.members.last.id: 25},
        ),
        from: 'AED',
        to: 'INR',
        rate: 23.5,
      ),
    );
    await store.createGroup(name: 'Flat', currency: 'AED');

    final now = DateTime.utc(2026, 12, 24, 8);
    final provider = MemoryBackupProvider(clock: () => now);
    final key = BackupCrypto.randomBytes(32);
    BackupEngine engine() =>
        BackupEngine(provider: provider, dataKey: key, clock: () => now);
    final stats = await engine().backup(db: db);

    final fresh = PulseDatabase(NativeDatabase.memory());
    addTearDown(fresh.close);
    final tmp = await Directory.systemTemp.createTemp('pulse_bk_632');
    addTearDown(() => tmp.delete(recursive: true));
    await engine().restoreInto(
      target: fresh,
      manifestName: stats.manifestName,
      attachmentsDir: Directory('${tmp.path}/files'),
    );

    Future<List<Map<String, Object?>>> rows(
      PulseDatabase d,
      String sql,
    ) async => [for (final r in await d.customSelect(sql).get()) r.data];
    for (final sql in [
      'SELECT id, name, currency FROM split_groups ORDER BY id',
      'SELECT id, amount_minor, shares, original_amount_minor, '
          'original_currency FROM split_expenses ORDER BY id',
      'SELECT id, currency, balance_anchor_minor FROM accounts ORDER BY id',
    ]) {
      expect(await rows(fresh, sql), await rows(db, sql), reason: sql);
    }
    final restored = await LocalSplitsStore(fresh).groups();
    final goa = restored.firstWhere((x) => x.name == 'Goa trip');
    expect(goa.currency, 'INR');
    expect(goa.expenses.single.amount, 940);
    expect(
      goa.expenses.single.shares!.values.fold<double>(0, (a, v) => a + v),
      940,
    );
    expect(goa.expenses.single.originalAmount, 40);
    expect(goa.expenses.single.originalCurrency, 'AED');
    expect(restored.firstWhere((x) => x.name == 'Flat').currency, 'AED');
    final acc = await fresh.select(fresh.accounts).getSingle();
    expect(acc.currency, 'INR');
  });
}
