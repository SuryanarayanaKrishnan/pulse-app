import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/backup/auto_backup.dart';
import 'package:pulse/backup/backup_controller.dart';
import 'package:pulse/backup/backup_crypto.dart';
import 'package:pulse/backup/backup_keystore.dart';
import 'package:pulse/backup/backup_provider.dart';
import 'package:pulse/backup/backup_state.dart';
import 'package:pulse/backup/db_snapshot.dart';
import 'package:pulse/backup/kv_mirror.dart';
import 'package:pulse/backup/recovery_phrase.dart';
import 'package:pulse/backup/recovery_secret_store.dart';
import 'package:pulse/backup/restore_service.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/core/privacy/secure_storage.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/db_key.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/open.dart';
import 'package:pulse/data/providers.dart';

import '../backup/support.dart';
import 'flow_harness.dart';

/// Journey: a tester uses Pulse, then the app is deleted (or a 7-day
/// sideload is re-installed from scratch) and installed again. Nothing is
/// set up by hand: backup switched itself on at sign-in, and signing in on
/// the fresh install brings everything back, preferences included, without
/// typing a phrase. Capture that runs again afterwards adds no duplicates.
///
/// A "phone" here is two parts, because that is what a delete separates:
/// * the app container (database files, preferences): wiped on delete;
/// * the keystore: iOS Keychain survives a delete; Android's does not, but
///   the recovery phrase comes back through Android Auto Backup.
class _Keystore {
  final dbKey = MemoryKeyStore();
  final backupKey = MemoryBackupKeyStore();
  final phrase = MemoryRecoverySecretStore();
}

class _Install {
  _Install(this.dir, this.kv, this.keystore, this.db, this.backup);
  final Directory dir;
  final MemoryKvStore kv;
  final _Keystore keystore;
  PulseDatabase db;
  BackupService backup;
}

void main() {
  late Directory root;
  late MemoryBackupProvider cloud;
  var now = DateTime.utc(2026, 12, 2, 9);
  var installs = 0;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    root = await Directory.systemTemp.createTemp('pulse_reinstall');
    cloud = MemoryBackupProvider(id: 'supabase', clock: () => now);
    now = DateTime.utc(2026, 12, 2, 9);
  });
  tearDown(() => root.delete(recursive: true));

  Future<PulseDatabase> openAt(Directory dir, _Keystore k) =>
      openEncryptedDatabase(keys: k.dbKey, directory: dir, background: false);

  Future<BackupService> serviceFor(PulseDatabase db, KvStore kv, _Keystore k) =>
      BackupService(
        db: db,
        kv: kv,
        keys: k.backupKey,
        cloud: cloud,
        analytics: NoopAnalytics(),
        exportDir: () async => root,
        kdf: KdfParams.testing,
        chunkSize: 4096,
        clock: () => now,
        phraseStore: k.phrase,
      ).load();

  /// A fresh install: empty container, whatever keystore the phone has.
  Future<_Install> install(_Keystore k) async {
    final dir = Directory('${root.path}/install${installs++}')..createSync();
    final kv = MemoryKvStore();
    final db = await openAt(dir, k);
    return _Install(dir, kv, k, db, await serviceFor(db, kv, k));
  }

  AutoBackup auto(_Install i) => AutoBackup(
    cloud: cloud,
    kv: i.kv,
    keys: i.keystore.backupKey,
    secrets: i.keystore.phrase,
    backup: i.backup,
    hasLocalData: () => DeviceRestoreHost.hasUserData(i.db),
    restore: RestoreService(
      host: DeviceRestoreHost(
        supportDir: i.dir,
        attachmentsDir: Directory('${i.dir.path}/attachments'),
        keys: i.keystore.dbKey,
        live: i.db,
      ),
      analytics: NoopAnalytics(),
      adopt: (env, dk, dest) => BackupService.adoptRestored(
        kv: i.kv,
        keys: i.keystore.backupKey,
        envelope: env,
        dataKey: dk,
        destination: dest,
        now: now,
      ),
    ),
  );

  /// What the app does after a restore: open the swapped-in database and put
  /// the mirrored preferences back.
  Future<void> reopen(_Install i) async {
    i.db = await openAt(i.dir, i.keystore);
    await restoreKvFromDb(i.kv, i.db);
    i.backup = await serviceFor(i.db, i.kv, i.keystore);
  }

  /// Every preference the backup must carry, set to a recognisable value.
  Map<String, String> prefs() => {
    for (final k in mirroredKvKeys) k: '{"pref":"$k"}',
  };

  /// The first install: sign in, use the app for a while.
  Future<(_Install, Map<String, List<List<Object?>>>)> useTheApp(
    _Keystore k,
  ) async {
    final a = await install(k);
    final first = await auto(a).afterSignIn();
    expect(
      first.result,
      AutoBackupResult.turnedOn,
      reason: 'nobody has to set backup up',
    );
    expect(a.backup.state.enabled, isTrue);
    expect(
      a.backup.state.wifiOnly,
      isFalse,
      reason: 'a sideloaded phone on mobile data still backs up',
    );
    expect(RecoveryPhrase.isValid((await k.phrase.load())!), isTrue);

    await populate(a.db, a.dir, transactions: 120);
    a.kv.data.addAll(prefs());
    a.kv.data['analytics.install_id'] = 'device-only';
    // The change watcher backs up shortly after the change (or on pause).
    now = now.add(const Duration(hours: 3));
    await a.backup.markDirty();
    final stats = await a.backup.backupNow(trigger: 'auto');
    expect(stats, isNotNull);
    expect(a.backup.state.lastError, isNull);
    final before = await fingerprint(a.db);
    await a.db.close();
    return (a, before);
  }

  Future<void> expectSame(
    _Install b,
    Map<String, List<List<Object?>>> before,
  ) async {
    final after = await fingerprint(b.db);
    for (final t in ['transactions', 'accounts', 'app_settings']) {
      expect(after[t], before[t], reason: '$t came back as it was');
    }
    for (final e in prefs().entries) {
      expect(b.kv.data[e.key], e.value, reason: '${e.key} came back');
    }
    expect(b.kv.data.containsKey('analytics.install_id'), isFalse);
  }

  test('iPhone: delete and reinstall, sign in, everything is back with nothing typed', () async {
    final keychain = _Keystore();
    final (_, before) = await useTheApp(keychain);

    // Deleted. The Keychain stays; the container does not.
    now = now.add(const Duration(days: 2));
    final b = await install(keychain);
    expect(await DeviceRestoreHost.hasUserData(b.db), isFalse);
    final out = await auto(b).afterSignIn();
    expect(out.result, AutoBackupResult.restored);
    expect(
      out.backupTime,
      DateTime.utc(2026, 12, 2, 12),
      reason: '"restored up to" the last backup',
    );
    await reopen(b);
    await expectSame(b, before);

    // Backups carry on into the same backup, with no new setup.
    expect(b.backup.state.enabled, isTrue);
    expect((await auto(b).ensureOn()).result, AutoBackupResult.alreadyOn);
    await b.db.customStatement(
      "INSERT INTO accounts (id, type, name) VALUES ('a2', 'bank', 'New')",
    );
    now = now.add(const Duration(hours: 1));
    await b.backup.markDirty();
    expect(await b.backup.backupNow(trigger: 'auto'), isNotNull);
    expect(b.backup.state.lastError, isNull);
    await b.db.close();
  });

  test('iPhone with only the data key left (backup set up by hand with a passphrase)', () async {
    final keychain = _Keystore();
    final a = await install(keychain);
    await populate(a.db, a.dir, transactions: 40);
    await a.backup.enable(
      secret: 'my own long passphrase 42!',
      secretKind: 'passphrase',
      destination: BackupDestination.cloud,
    );
    expect(
      await keychain.phrase.load(),
      isNull,
      reason: 'a passphrase is never stored',
    );
    final before = await fingerprint(a.db);
    await a.db.close();

    final b = await install(keychain);
    final out = await auto(b).afterSignIn();
    expect(
      out.result,
      AutoBackupResult.restored,
      reason: 'the data key in the Keychain opens it',
    );
    await reopen(b);
    final after = await fingerprint(b.db);
    expect(after['transactions'], before['transactions']);
    await b.db.close();
  });

  test(
    'Android: keystore wiped on uninstall, phrase back from Auto Backup',
    () async {
      final first = _Keystore();
      final (_, before) = await useTheApp(first);
      final phrase = await first.phrase.load();

      final reinstalled = _Keystore()..phrase.phrase = phrase;
      final b = await install(reinstalled);
      final out = await auto(b).afterSignIn();
      expect(out.result, AutoBackupResult.restored);
      await reopen(b);
      await expectSame(b, before);
      await b.db.close();
    },
  );

  test(
    'a new phone with no key asks for the phrase, then nothing else',
    () async {
      final (_, _) = await useTheApp(_Keystore());
      final b = await install(_Keystore());
      final out = await auto(b).afterSignIn();
      expect(out.result, AutoBackupResult.needsSecret);
      expect(out.backupTime, isNotNull, reason: 'we can say when it is from');
      expect(
        await DeviceRestoreHost.hasUserData(b.db),
        isFalse,
        reason: 'nothing was changed',
      );
      await b.db.close();
    },
  );

  test('a stale key from an older backup falls back to asking', () async {
    final k = _Keystore();
    await useTheApp(k);
    final stale = _Keystore()
      ..backupKey.key = BackupCrypto.randomBytes(32)
      ..phrase.phrase = RecoveryPhrase.generate().join(' ');
    final b = await install(stale);
    final out = await auto(b).afterSignIn();
    expect(out.result, AutoBackupResult.needsSecret);
    await b.db.close();
  });

  test('a phone that already has its own data is never overwritten', () async {
    await useTheApp(_Keystore());
    final b = await install(_Keystore());
    await populate(b.db, b.dir, transactions: 5);
    final mine = await fingerprint(b.db);
    final objects = Map.of(cloud.objects);
    expect((await auto(b).afterSignIn()).result, AutoBackupResult.leftAlone);
    expect(await fingerprint(b.db), mine);
    expect(cloud.objects.keys, objects.keys, reason: 'the cloud is untouched');
    await b.db.close();
  });

  test(
    'opening the app never restores; turning backup off is respected',
    () async {
      final k = _Keystore();
      await useTheApp(k);
      final b = await install(k);
      expect((await auto(b).ensureOn()).result, AutoBackupResult.leftAlone);
      expect(await DeviceRestoreHost.hasUserData(b.db), isFalse);
      await b.db.close();

      final c = await install(_Keystore());
      cloud.objects.clear();
      expect((await auto(c).ensureOn()).result, AutoBackupResult.turnedOn);
      await c.backup.disable();
      expect(await c.keystore.phrase.load(), isNull);
      expect((await auto(c).ensureOn()).result, AutoBackupResult.optedOut);
      expect(c.backup.state.enabled, isFalse);
      await c.db.close();
    },
  );

  test(
    'a saved phrase that cannot be read just now is never replaced',
    () async {
      final k = _Keystore();
      final kept = RecoveryPhrase.generate().join(' ');
      final i = await install(k);
      final locked = _LockedPhraseStore(kept);
      final a = AutoBackup(
        cloud: cloud,
        kv: i.kv,
        keys: k.backupKey,
        secrets: locked,
        backup: i.backup,
        hasLocalData: () async => false,
      );
      final out = await a.ensureOn();
      expect(out.result, AutoBackupResult.failed);
      expect(i.backup.state.enabled, isFalse);
      expect(locked.saves, 0, reason: 'no new phrase over the saved one');

      locked.locked = false;
      expect((await a.ensureOn()).result, AutoBackupResult.turnedOn);
      expect(locked.phrase, kept, reason: 'the saved phrase is reused');
      await i.db.close();
    },
  );

  test('signed out: nothing happens', () async {
    final i = await install(_Keystore());
    final a = AutoBackup(
      cloud: const UnavailableBackupProvider(
        id: 'supabase',
        label: 'x',
        reason: 'Sign in to use cloud backup.',
      ),
      kv: i.kv,
      keys: i.keystore.backupKey,
      secrets: i.keystore.phrase,
      backup: i.backup,
      hasLocalData: () async => false,
    );
    expect((await a.afterSignIn()).result, AutoBackupResult.signedOut);
    await i.db.close();
  });

  _catchUpTest();
}

/// After a restore, capture runs again over messages the old install already
/// logged (an Android SMS inbox re-read, an email backfill from the restore
/// date): they must not become second payments.
void _catchUpTest() {
  IngestInput sms(String body, DateTime at) => IngestInput(
    channel: TxnSource.sms,
    rawText: body,
    sender: 'ENBD',
    receivedAt: at,
  );

  test('capture catching up after a restore adds no duplicates', () async {
    final f = await Flow.open(
      now: dubai(2026, 12, 2, 9),
      seed: (f) async {
        await f.repo.addCard(
          catalogId: 'enbd-skywards-infinite',
          last4: '1234',
          limit: 20000,
        );
      },
    );
    final logged = sms(
      'Purchase of AED 45.00 with Credit Card ending 1234 at CARREFOUR, DUBAI.',
      dubai(2026, 12, 1, 8),
    );
    final pipe = f.c.read(ingestPipelineProvider)!;
    expect((await pipe.ingest(logged)).status, IngestStatus.stored);

    // Restored onto a new install.
    final fresh = PulseDatabase(NativeDatabase.memory());
    addTearDown(fresh.close);
    await importTables(fresh, await dumpTables(f.db));
    final c2 = ProviderContainer(
      overrides: [
        databaseHolderProvider.overrideWith(() => DatabaseHolder(fresh)),
        analyticsProvider.overrideWithValue(NoopAnalytics()),
      ],
    );
    addTearDown(c2.dispose);
    AppClock.source = () => f.now;
    final pipe2 = c2.read(ingestPipelineProvider)!;

    // The same message again, plus one that arrived after the backup.
    final again = await pipe2.ingest(logged);
    expect(again.status, isNot(IngestStatus.stored));
    final missed = await pipe2.ingest(
      sms(
        'Purchase of AED 20.00 with Credit Card ending 1234 at STARBUCKS, DUBAI.',
        dubai(2026, 12, 2, 7),
      ),
    );
    expect(
      missed.status,
      IngestStatus.stored,
      reason: 'what happened after the backup is still captured',
    );
    final txs = await c2.read(transactionsProvider.future);
    expect(txs.map((t) => t.amount).toList()..sort(), [20.0, 45.0]);
  });
}

/// A phrase store whose keystore can't be read until [locked] is cleared.
class _LockedPhraseStore implements RecoverySecretStore {
  _LockedPhraseStore(this.phrase);
  String phrase;
  bool locked = true;
  int saves = 0;

  @override
  Future<String?> load() async {
    if (locked) {
      throw const SecureStorageReadError('pulse.backup.phrase.v1', 'locked');
    }
    return phrase;
  }

  @override
  Future<void> save(String v) async {
    saves++;
    phrase = v;
  }

  @override
  Future<void> clear() async {}
}
