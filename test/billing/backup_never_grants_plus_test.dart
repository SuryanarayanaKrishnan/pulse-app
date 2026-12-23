import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase_platform_interface/in_app_purchase_platform_interface.dart';
import 'package:pulse/backup/backup_crypto.dart';
import 'package:pulse/backup/backup_engine.dart';
import 'package:pulse/backup/backup_exclusions.dart';
import 'package:pulse/backup/backup_format.dart';
import 'package:pulse/backup/backup_provider.dart';
import 'package:pulse/backup/db_snapshot.dart';
import 'package:pulse/backup/kv_mirror.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/billing/billing_config.dart';
import 'package:pulse/core/billing/billing_contracts.dart';
import 'package:pulse/core/billing/products.dart';
import 'package:pulse/core/billing/secure_entitlement_cache.dart';
import 'package:pulse/core/billing/store_entitlement_service.dart';
import 'package:pulse/core/entitlement/entitlement.dart';
import 'package:pulse/data/local/database.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_store.dart';

PulseDatabase _db() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  return PulseDatabase(NativeDatabase.memory());
}

/// Words that would show an entitlement made it into a backup.
const _markers = [
  'entitlement',
  'pulse.billing',
  PlusProducts.yearly,
  PlusProducts.monthly,
];

final _cached = CachedEntitlement(
  productId: PlusProducts.yearly,
  source: EntitlementSource.appStore,
  lastVerifiedAt: DateTime.utc(2027, 1, 10),
  expiresAt: DateTime.utc(2028, 1, 10),
  willRenew: true,
);

/// Writes a snapshot in the engine's on-store layout from [dumps] exactly as
/// given: what an older app (or a hand-made file) could have produced,
/// entitlement rows included.
Future<String> _writeRawSnapshot(
  MemoryBackupProvider provider,
  Uint8List dataKey,
  List<TableDump> dumps, {
  required int schemaVersion,
}) async {
  final chunkKey = await BackupCrypto.subKey(dataKey, 'chunk');
  final manifestKey = await BackupCrypto.subKey(dataKey, 'manifest');
  final idKey = await BackupCrypto.subKey(dataKey, 'id');
  final tables = <TableEntry>[];
  for (final d in dumps) {
    final plain = encodeChunk(d.name, d.columns, d.rows);
    final id = await BackupCrypto.chunkId(idKey, plain);
    provider.objects['$chunkPrefix$id'] = await BackupCrypto.seal(
      chunkKey,
      plain,
      aad: utf8.encode(id),
    );
    tables.add(TableEntry(name: d.name, rows: d.rows.length, chunks: [id]));
  }
  final all = [for (final t in tables) ...t.chunks]..sort();
  final manifest = BackupManifest(
    format: backupFormatVersion,
    appSchemaVersion: schemaVersion,
    createdAt: DateTime.utc(2026, 12, 1),
    id: 'legacy-snapshot-0001',
    tables: tables,
    attachments: const [],
    skippedAttachments: 0,
    treeHash: await BackupCrypto.chunkId(idKey, utf8.encode(all.join(','))),
  );
  const name = '${manifestPrefix}000001764547200000-legacy00.bin';
  provider.objects[name] = await BackupCrypto.seal(
    manifestKey,
    manifest.encode(),
    aad: utf8.encode(name),
  );
  return name;
}

/// Every object in [provider], decrypted.
Future<List<String>> _plaintexts(
  MemoryBackupProvider provider,
  Uint8List dataKey,
) async {
  final chunkKey = await BackupCrypto.subKey(dataKey, 'chunk');
  final manifestKey = await BackupCrypto.subKey(dataKey, 'manifest');
  final out = <String>[];
  for (final e in provider.objects.entries) {
    if (e.key.startsWith(chunkPrefix)) {
      final id = e.key.substring(chunkPrefix.length);
      out.add(
        utf8.decode(
          await BackupCrypto.open(chunkKey, e.value, aad: utf8.encode(id)),
          allowMalformed: true,
        ),
      );
    } else if (e.key.startsWith(manifestPrefix)) {
      out.add(
        utf8.decode(
          await BackupCrypto.open(
            manifestKey,
            e.value,
            aad: utf8.encode(e.key),
          ),
        ),
      );
    }
  }
  return out;
}

Future<Map<String, String>> _settings(PulseDatabase db) async {
  final d = (await dumpTables(db)).firstWhere((t) => t.name == settingsTable);
  final k = d.indexOfColumn('key'), v = d.indexOfColumn('value');
  return {for (final r in d.rows) r[k] as String: r[v] as String};
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late Uint8List dataKey;
  late MemoryBackupProvider store;
  late Map<String, String> keystore;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('pulse_plus_bk');
    dataKey = BackupCrypto.randomBytes(32);
    store = MemoryBackupProvider(clock: () => DateTime.utc(2026, 12, 23));
    keystore = {};
    FlutterSecureStorage.setMockInitialValues(keystore);
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() => tmp.delete(recursive: true));

  group('which keys count as the plan', () {
    test('every entitlement key, raw, prefixed or mirrored', () {
      for (final k in entitlementStorageKeys) {
        expect(isEntitlementKey(k), isTrue, reason: k);
        expect(isEntitlementKey('kv.$k'), isTrue, reason: 'kv.$k');
        expect(isEntitlementKey('pulse.$k'), isTrue, reason: 'pulse.$k');
        expect(isEntitlementKey('kv.pulse.$k'), isTrue, reason: 'kv.pulse.$k');
      }
      expect(isEntitlementKey(SecureEntitlementCache.storageKey), isTrue);
      expect(isEntitlementKey('billing.entitlement.v1'), isTrue);
      expect(isEntitlementKey('pulse.billing.entitlement.v2'), isTrue);
      expect(isEntitlementKey('entitlement_expires'), isTrue);
      expect(isEntitlementKey('Entitlement_Plan'), isTrue);
    });

    test('no preference the backup keeps is mistaken for one', () {
      for (final k in mirroredKvKeys) {
        expect(isEntitlementKey(k), isFalse, reason: k);
      }
      for (final k in [
        'theme',
        'seeded_at',
        'upsell.dismissed',
        'home.currency',
        'caps.prefs',
        'capture.user_senders',
      ]) {
        expect(isEntitlementKey(k), isFalse, reason: k);
      }
    });

    test('the mirror\'s allow-list carries no entitlement key', () {
      expect(mirroredKvKeys.where(isEntitlementKey), isEmpty);
    });
  });

  group('backup export', () {
    test('carries no beta flag, store cache or entitlement row, but keeps the rest', () async {
      // A phone with beta Plus on, a store cache in the keystore, a mirrored
      // preference, and entitlement rows someone wrote into app_settings.
      SharedPreferences.setMockInitialValues({
        'entitlement_plan': 'plus',
        'entitlement_offer': 'plus-yearly',
        'entitlement_since': '2026-12-01T00:00:00.000Z',
        'pulse.capture.user_senders': '["ADCB-ALERTS"]',
        'pulse.entitlement_plan': 'plus',
      });
      await SecureEntitlementCache().write(_cached);
      expect(keystore, contains(SecureEntitlementCache.storageKey));

      final db = _db();
      addTearDown(db.close);
      await db.putSetting('theme', 'dark');
      await db.putSetting('kv.entitlement_plan', 'plus');
      await db.putSetting('entitlement_plan', 'plus');
      await db.putSetting(
        'kv.${SecureEntitlementCache.storageKey}',
        SecureEntitlementCache.encode(_cached),
      );
      await db.putSetting('billing.entitlement.v1', 'plus');

      final mirrored = await mirrorKvToDb(SharedPrefsKvStore(), db);
      expect(mirrored, 1, reason: 'only the bank sender list is mirrored');

      await BackupEngine(
        provider: store,
        dataKey: dataKey,
        clock: () => DateTime.utc(2026, 12, 23),
      ).backup(db: db);

      final plain = (await _plaintexts(store, dataKey)).join('\n');
      expect(plain, contains('ADCB-ALERTS'), reason: 'decryption worked');
      expect(plain, contains('dark'));
      for (final m in _markers) {
        expect(plain, isNot(contains(m)), reason: m);
      }
      // Ciphertext too (belt and braces).
      for (final o in store.objects.values) {
        expect(latin1.decode(o), isNot(contains('entitlement')));
      }
      // The phone's own state is untouched by making a backup.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('entitlement_plan'), 'plus');
      expect(await SecureEntitlementCache().read(), isNotNull);
    });

    test('the mirror never copies an entitlement key a store holds', () async {
      final db = _db();
      addTearDown(db.close);
      final kv = MemoryKvStore();
      for (final k in entitlementStorageKeys) {
        kv.data[k] = 'plus';
      }
      kv.data['caps.prefs'] = '{"x":1}';
      await mirrorKvToDb(kv, db);
      final s = await _settings(db);
      expect(s.keys.where(isEntitlementKey), isEmpty);
      expect(s['kv.caps.prefs'], '{"x":1}');
    });
  });

  group('restoring a backup that carries entitlement keys', () {
    late PulseDatabase oldPhone;
    late String snapshot;

    setUp(() async {
      // An older (or hand-made) backup with every kind of entitlement entry.
      oldPhone = _db();
      await oldPhone.putSetting('theme', 'dark');
      await oldPhone.putSetting('kv.capture.user_senders', '["ADCB-ALERTS"]');
      await oldPhone.putSetting('kv.entitlement_plan', 'plus');
      await oldPhone.putSetting('kv.entitlement_offer', 'plus-yearly');
      await oldPhone.putSetting('entitlement_plan', 'plus');
      await oldPhone.putSetting(
        SecureEntitlementCache.storageKey,
        SecureEntitlementCache.encode(_cached),
      );
      await oldPhone.putSetting(
        'kv.${SecureEntitlementCache.storageKey}',
        SecureEntitlementCache.encode(_cached),
      );
      final dumps = await dumpTables(oldPhone);
      final settings = dumps.firstWhere((d) => d.name == settingsTable);
      final keyCol = settings.indexOfColumn('key');
      expect(
        settings.rows.where((r) => isEntitlementKey(r[keyCol] as String)),
        isNotEmpty,
        reason: 'the crafted backup really carries them',
      );
      snapshot = await _writeRawSnapshot(
        store,
        dataKey,
        dumps,
        schemaVersion: oldPhone.schemaVersion,
      );
    });

    tearDown(() => oldPhone.close());

    Future<PulseDatabase> restoreOntoNewPhone() async {
      final fresh = _db();
      addTearDown(fresh.close);
      await BackupEngine(provider: store, dataKey: dataKey).restoreInto(
        target: fresh,
        manifestName: snapshot,
        attachmentsDir: Directory('${tmp.path}/files'),
      );
      return fresh;
    }

    test('the entries are dropped and everything else comes back', () async {
      final fresh = await restoreOntoNewPhone();
      final s = await _settings(fresh);
      expect(s.keys.where(isEntitlementKey), isEmpty);
      expect(s['theme'], 'dark');
      expect(s['kv.capture.user_senders'], '["ADCB-ALERTS"]');

      await restoreKvFromDb(SharedPrefsKvStore(), fresh);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('pulse.capture.user_senders'), '["ADCB-ALERTS"]');
      for (final k in prefs.getKeys()) {
        expect(isEntitlementKey(k), isFalse, reason: k);
      }
      expect(keystore, isEmpty, reason: 'a restore never writes the keystore');
    });

    test('store mode: the restored phone is on Free', () async {
      final fresh = await restoreOntoNewPhone();
      await restoreKvFromDb(SharedPrefsKvStore(), fresh);

      final fake = FakeStorePlatform(
        products: [fakeProduct(PlusProducts.yearly)],
      );
      InAppPurchasePlatform.instance = fake;
      final c = ProviderContainer(
        overrides: [
          billingModeProvider.overrideWithValue(BillingMode.store),
          storePlatformProvider.overrideWithValue(() => fake),
        ],
      );
      addTearDown(c.dispose);
      final e = await c.read(entitlementProvider.notifier).loaded();
      expect(e.isPlus, isFalse);
      expect(await SecureEntitlementCache().read(), isNull);
      // Even the beta's own reader finds nothing to unlock.
      expect((await MockEntitlementService().load()).isPlus, isFalse);
    });

    test(
      'beta: a tester\'s own Plus flag on this phone is left as it is',
      () async {
        // Restoring never carried the flag before #651 either; it only stays
        // on the phone that bought it.
        SharedPreferences.setMockInitialValues({'entitlement_plan': 'plus'});
        final fresh = await restoreOntoNewPhone();
        await restoreKvFromDb(SharedPrefsKvStore(), fresh);
        final e = await MockEntitlementService().load();
        expect(e.isPlus, isTrue);
        expect(e.mock, isTrue);
      },
    );
  });
}
