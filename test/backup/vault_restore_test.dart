import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/backup/attachment_files.dart';
import 'package:pulse/backup/backup_controller.dart';
import 'package:pulse/backup/backup_crypto.dart';
import 'package:pulse/backup/backup_engine.dart';
import 'package:pulse/backup/backup_format.dart';
import 'package:pulse/backup/backup_keystore.dart';
import 'package:pulse/backup/backup_provider.dart';
import 'package:pulse/backup/backup_state.dart';
import 'package:pulse/backup/key_envelope.dart';
import 'package:pulse/backup/recovery_phrase.dart';
import 'package:pulse/backup/restore_service.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/vault/release.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/db_key.dart';
import 'package:pulse/data/local/encrypted_attachments.dart';
import 'package:pulse/data/local/open.dart';
import 'package:pulse/data/local/vault_store.dart';
import 'package:pulse/data/vault_service.dart';

import 'support.dart';

/// Synthetic paper: a PDF header, a marker string and random bytes.
Uint8List paper(String marker, {int size = 6000, int seed = 3}) {
  final rng = Random(seed);
  return Uint8List.fromList([
    ...utf8.encode('%PDF-1.7 $marker '),
    ...List.generate(size, (_) => rng.nextInt(256)),
  ]);
}

Future<void> addVaultEntry(
  PulseDatabase db,
  String id,
  List<String> paths, {
  String institution = 'Sample Bank',
}) => db
    .into(db.vaultEntries)
    .insert(
      VaultEntriesCompanion.insert(
        id: id,
        type: 'identity',
        institution: institution,
        title: const Value('Passport copy'),
        photoPaths: Value(jsonEncode(paths)),
      ),
    );

VaultService vaultService(PulseDatabase db, EncryptedAttachmentStorage s) =>
    VaultService(
      store: LocalVaultStore(db),
      storage: s,
      relay: const UnavailableInactivityRelay(),
      sources: () async => const VaultSourceData(),
    );

bool containsBytes(List<int> haystack, List<int> needle) {
  outer:
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) continue outer;
    }
    return true;
  }
  return false;
}

void main() {
  group('engine', () {
    late Directory tmp;
    late PulseDatabase db;
    late MemoryBackupProvider store;
    late Uint8List dataKey;
    final now = DateTime.utc(2026, 3, 1, 10);

    BackupEngine engine() => BackupEngine(
      provider: store,
      dataKey: dataKey,
      chunkSize: 2048,
      clock: () => now,
    );

    EncryptedAttachmentStorage storageAt(String dir, DatabaseKeyStore keys) =>
        EncryptedAttachmentStorage(
          keys: keys,
          root: () async => Directory('${tmp.path}/$dir'),
        );

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('pulse_vault_bk');
      db = memoryDb();
      store = MemoryBackupProvider(clock: () => now);
      dataKey = BackupCrypto.randomBytes(32);
    });

    tearDown(() async {
      await db.close();
      await tmp.delete(recursive: true);
    });

    Future<String> importPaper(
      EncryptedAttachmentStorage s,
      Uint8List bytes, [
      String name = 'passport.pdf',
    ]) async {
      final src = File('${tmp.path}/$name')..writeAsBytesSync(bytes);
      final stored = await s.import(src.path);
      src.deleteSync();
      return stored;
    }

    test('after an app update moved its folder, the papers are still in the '
        'backup (#773)', () async {
      final keys = MemoryKeyStore('k');
      final paper1 = paper('KEPT AFTER UPDATE');
      final saved = await storageAt(
        'before',
        keys,
      ).store(paper1, extension: '.pdf');
      await addVaultEntry(db, 'v1', [saved]);
      await addVaultEntry(db, 'v2', ['${tmp.path}/before/really-gone.pdf.enc']);
      // What an iPhone does on an update: same files, another folder.
      await Directory('${tmp.path}/before').rename('${tmp.path}/after');
      final now = storageAt('after', keys);

      final stats = await engine().backup(db: db, readFile: now.read);
      expect(stats.attachments, 1);
      expect(stats.skippedAttachments, 1, reason: 'one file is really gone');
      final m = await engine().readManifest(stats.manifestName);
      expect(m.attachments.single.origPath, saved);
      expect(m.attachments.single.plain, isTrue);
      expect(m.attachments.single.size, paper1.length);
    });

    test(
      'a paper survives backup and restore under a fresh key store',
      () async {
        final original = paper('vault-marker-one');
        final oldPhone = storageAt('old', MemoryKeyStore('old-phone-key'));
        final stored = await importPaper(oldPhone, original);
        await addVaultEntry(db, 'v1', [stored]);

        final stats = await engine().backup(db: db, readFile: oldPhone.read);
        expect(stats.attachments, 1);
        final m = await engine().readManifest(stats.manifestName);
        expect(m.attachments.single.plain, isTrue);
        expect(m.attachments.single.size, original.length);
        // The store only ever holds the backup's own ciphertext.
        for (final o in store.objects.values) {
          expect(containsBytes(o, utf8.encode('vault-marker-one')), isFalse);
        }

        final fresh = memoryDb();
        addTearDown(fresh.close);
        final newKeys = MemoryKeyStore();
        final newPhone = storageAt('new', newKeys);
        final r = await engine().restoreInto(
          target: fresh,
          manifestName: stats.manifestName,
          attachmentsDir: Directory('${tmp.path}/plain'),
          files: RestoreFiles(storage: newPhone),
        );
        expect(r.attachments, 1);
        expect(r.filesToAddAgain, 0);

        final entry = (await LocalVaultStore(fresh).entries()).single;
        final path = entry.photoPaths.single;
        expect(path, startsWith('${tmp.path}/new'));
        expect(path, endsWith('.pdf.enc'));
        final onDisk = File(path).readAsBytesSync();
        expect(EncryptedAttachmentStorage.isEncrypted(onDisk), isTrue);
        expect(containsBytes(onDisk, utf8.encode('vault-marker-one')), isFalse);
        expect(await vaultService(fresh, newPhone).readFile(path), original);
        // Sealed under the new phone's key, not the old one.
        await expectLater(
          storageAt('new', MemoryKeyStore('old-phone-key')).read(path),
          throwsA(anything),
        );
        expect(await filesToAddAgain(fresh), isEmpty);
      },
    );

    test(
      'a file this phone cannot open is backed up exactly as stored',
      () async {
        final elsewhere = storageAt('old', MemoryKeyStore('some-other-key'));
        final stored = await importPaper(elsewhere, paper('kept-as-is'));
        await addVaultEntry(db, 'v1', [stored]);
        final reader = storageAt('old', MemoryKeyStore('this-phone-key'));

        final stats = await engine().backup(db: db, readFile: reader.read);
        final a = (await engine().readManifest(stats.manifestName))
            .attachments
            .single;
        expect(a.plain, isFalse);
        expect(a.size, File(stored).lengthSync());

        // A phone that holds that key can still bring it back.
        final fresh = memoryDb();
        addTearDown(fresh.close);
        final target = storageAt('new', MemoryKeyStore());
        await engine().restoreInto(
          target: fresh,
          manifestName: stats.manifestName,
          attachmentsDir: Directory('${tmp.path}/plain'),
          files: RestoreFiles(
            storage: target,
            earlierKeys: ['this-phone-key', 'some-other-key'],
          ),
        );
        final path = (await LocalVaultStore(
          fresh,
        ).entries()).single.photoPaths.single;
        expect(await target.read(path), paper('kept-as-is'));
      },
    );

    test(
      'jewellery photos and document scans are sealed on restore too',
      () async {
        final files = await populate(db, tmp, transactions: 10);
        final stats = await engine().backup(
          db: db,
          readFile: storageAt('old', MemoryKeyStore('k')).read,
        );
        final m = await engine().readManifest(stats.manifestName);
        expect(m.attachments.every((a) => a.plain), isTrue);
        final fresh = memoryDb();
        addTearDown(fresh.close);
        final target = storageAt('new', MemoryKeyStore());
        await engine().restoreInto(
          target: fresh,
          manifestName: stats.manifestName,
          attachmentsDir: Directory('${tmp.path}/plain'),
          files: RestoreFiles(storage: target),
        );
        final jewel = await fresh.select(fresh.jewelleryItems).getSingle();
        final paths = (jsonDecode(jewel.photoPaths) as List).cast<String>();
        expect(paths.first, startsWith('${tmp.path}/new'));
        expect(paths.first, endsWith('.jpg.enc'));
        final onDisk = File(paths.first).readAsBytesSync();
        expect(EncryptedAttachmentStorage.isEncrypted(onDisk), isTrue);
        expect(await target.read(paths.first), files[0].readAsBytesSync());
        final doc = await fresh.select(fresh.documentAttachments).getSingle();
        final dp = (jsonDecode(doc.filePaths) as List).cast<String>();
        expect(await target.read(dp.first), files[2].readAsBytesSync());
        expect(Directory('${tmp.path}/plain').listSync(), isEmpty);
      },
    );

    test('files of tables left out are still written as they are', () async {
      final files = await populate(db, tmp, transactions: 10);
      final stats = await engine().backup(
        db: db,
        readFile: storageAt('old', MemoryKeyStore('k')).read,
      );
      final fresh = memoryDb();
      addTearDown(fresh.close);
      final plainDir = Directory('${tmp.path}/plain');
      await engine().restoreInto(
        target: fresh,
        manifestName: stats.manifestName,
        attachmentsDir: plainDir,
        files: RestoreFiles(
          storage: storageAt('new', MemoryKeyStore()),
          encryptedTables: const {'vault_entries'},
        ),
      );
      final jewel = await fresh.select(fresh.jewelleryItems).getSingle();
      final paths = (jsonDecode(jewel.photoPaths) as List).cast<String>();
      expect(paths.first, startsWith(plainDir.path));
      expect(File(paths.first).readAsBytesSync(), files[0].readAsBytesSync());
    });

    test('an entry with the old manifest shape reads as sealed', () {
      final e = AttachmentEntry.fromJson({
        'orig': '/x/a.pdf.enc',
        'name': 'a.pdf.enc',
        'size': 10,
        'fileId': 'f',
        'chunks': ['c'],
      });
      expect(e.plain, isFalse);
      expect(e.toJson().containsKey('plain'), isFalse);
      final p = AttachmentEntry(
        origPath: '/x/a.pdf.enc',
        name: 'a.pdf.enc',
        size: 10,
        fileId: 'f',
        chunks: const ['c'],
        plain: true,
      );
      expect(AttachmentEntry.fromJson(p.toJson()).plain, isTrue);
    });
  });

  group('reading after a key change', () {
    late Directory tmp;
    setUp(() async => tmp = await Directory.systemTemp.createTemp('pulse_rk'));
    tearDown(() => tmp.delete(recursive: true));

    test(
      'a file sealed before the last key change opens and is sealed again',
      () async {
        final keys = MemoryKeyStore('first-key');
        final s = EncryptedAttachmentStorage(
          keys: keys,
          root: () async => Directory('${tmp.path}/att'),
        );
        final src = File('${tmp.path}/a.jpg')
          ..writeAsBytesSync(paper('reseal'));
        final stored = await s.import(src.path);
        await keys.replace('second-key');
        expect(await keys.previousKey(), 'first-key');

        expect(await s.read(stored), paper('reseal'));
        // Now readable with the current key alone.
        final onlyCurrent = EncryptedAttachmentStorage(
          keys: MemoryKeyStore('second-key'),
          root: () async => Directory('${tmp.path}/att'),
        );
        expect(await onlyCurrent.read(stored), paper('reseal'));
        expect(File('$stored.part').existsSync(), isFalse);
      },
    );

    test('a file under an unknown key is refused, not shown garbled', () async {
      final s = EncryptedAttachmentStorage(
        keys: MemoryKeyStore('a'),
        root: () async => Directory('${tmp.path}/att'),
      );
      final src = File('${tmp.path}/a.jpg')..writeAsBytesSync(paper('x'));
      final stored = await s.import(src.path);
      final other = EncryptedAttachmentStorage(
        keys: MemoryKeyStore('b', 'c'),
        root: () async => Directory('${tmp.path}/att'),
      );
      await expectLater(other.read(stored), throwsA(anything));
      // Left untouched.
      expect(await s.read(stored), paper('x'));
    });
  });

  /// Old phone -> cloud -> phone, with real encrypted database files and the
  /// device restore host.
  group('device restore', () {
    late Directory root;
    late MemoryBackupProvider cloud;
    late String phrase;
    late MemoryKeyStore oldKeys;
    late Directory oldDir;
    late List<File> photos;
    final original = paper('device-paper', size: 9000, seed: 11);
    final now = DateTime.utc(2026, 6, 1, 9);

    Future<PulseDatabase> openAt(Directory dir, DatabaseKeyStore keys) =>
        openEncryptedDatabase(keys: keys, directory: dir, background: false);

    EncryptedAttachmentStorage vaultAt(Directory dir, DatabaseKeyStore k) =>
        EncryptedAttachmentStorage(
          keys: k,
          root: () async => Directory('${dir.path}/attachments'),
        );

    /// Makes the old phone's ledger with a vault paper and backs it up,
    /// either as this version does ([asBefore] false) or as earlier versions
    /// did (files copied as stored).
    Future<void> oldPhoneBackup({required bool asBefore}) async {
      final db = await openAt(oldDir, oldKeys);
      photos = await populate(db, oldDir, transactions: 50);
      final vault = vaultAt(oldDir, oldKeys);
      final src = File('${oldDir.path}/scan.pdf')..writeAsBytesSync(original);
      await addVaultEntry(db, 'v1', [await vault.import(src.path)]);
      src.deleteSync();
      final svc = await BackupService(
        db: db,
        kv: MemoryKvStore(),
        keys: MemoryBackupKeyStore(),
        cloud: cloud,
        analytics: RecordingAnalytics(),
        exportDir: () async => oldDir,
        kdf: KdfParams.testing,
        chunkSize: 2048,
        clock: () => now,
        readAttachment: asBefore ? null : vault.read,
      ).load();
      await svc.enable(
        secret: phrase,
        secretKind: 'phrase',
        destination: BackupDestination.cloud,
      );
      expect(svc.state.lastError, isNull);
      await db.close();
    }

    Future<
      ({
        PulseDatabase db,
        MemoryKeyStore keys,
        Directory dir,
        RestoreStats stats,
      })
    >
    restoreOn(Directory dir, MemoryKeyStore keys) async {
      final live = await openAt(dir, keys);
      final host = DeviceRestoreHost(
        supportDir: dir,
        attachmentsDir: Directory('${dir.path}/attachments'),
        keys: keys,
        live: live,
      );
      final svc = RestoreService(
        host: host,
        analytics: RecordingAnalytics(),
        adopt: (KeyEnvelope e, Uint8List k, BackupDestination d) async {},
      );
      final u = await svc.unlock(cloud, phrase, source: 'cloud');
      final stats = await svc.restore(u, u.versions.first);
      final reopened = await openAt(dir, keys);
      addTearDown(reopened.close);
      return (db: reopened, keys: keys, dir: dir, stats: stats);
    }

    setUp(() async {
      root = await Directory.systemTemp.createTemp('pulse_vault_dev');
      cloud = MemoryBackupProvider(id: 'supabase', clock: () => now);
      phrase = RecoveryPhrase.generate().join(' ');
      oldKeys = MemoryKeyStore();
      oldDir = Directory('${root.path}/old')..createSync();
    });
    tearDown(() => root.delete(recursive: true));

    Future<void> expectPaperReadable(
      ({
        PulseDatabase db,
        MemoryKeyStore keys,
        Directory dir,
        RestoreStats stats,
      })
      p,
    ) async {
      final entry = (await LocalVaultStore(p.db).entries()).single;
      final path = entry.photoPaths.single;
      expect(path, startsWith('${p.dir.path}/attachments'));
      final storage = vaultAt(p.dir, p.keys);
      expect(await vaultService(p.db, storage).readFile(path), original);
      // Sealed under the phone's current key alone.
      final current = await p.keys.loadOrCreate();
      expect(
        await vaultAt(p.dir, MemoryKeyStore(current)).read(path),
        original,
      );
      expect(await filesToAddAgain(p.db), isEmpty);
    }

    test('new phone with no earlier key reads the paper', () async {
      await oldPhoneBackup(asBefore: false);
      final dir = Directory('${root.path}/new')..createSync();
      final p = await restoreOn(dir, MemoryKeyStore());
      expect(p.stats.attachments, 4);
      expect(p.stats.filesToAddAgain, 0);
      await expectPaperReadable(p);
      // The old phone's key was never on this phone.
      expect(await p.keys.previousKey(), isNot(await oldKeys.loadOrCreate()));
      // Jewellery photos and document scans came along, sealed too.
      final jewel = await p.db.select(p.db.jewelleryItems).getSingle();
      final jp = (jsonDecode(jewel.photoPaths) as List).cast<String>();
      expect(
        await vaultAt(p.dir, p.keys).read(jp.first),
        photos[0].readAsBytesSync(),
      );
    });

    test('same phone: restore replaces the key and the paper reads', () async {
      await oldPhoneBackup(asBefore: false);
      final before = await oldKeys.loadOrCreate();
      final p = await restoreOn(oldDir, oldKeys);
      expect(p.stats.filesToAddAgain, 0);
      expect(await oldKeys.loadOrCreate(), isNot(before));
      await expectPaperReadable(p);
    });

    group('backup made by an earlier version', () {
      test('restores on the same phone and reads the paper', () async {
        await oldPhoneBackup(asBefore: true);
        final p = await restoreOn(oldDir, oldKeys);
        expect(p.stats.filesToAddAgain, 0);
        await expectPaperReadable(p);
      });

      test(
        'restores on the same phone after another restore in between',
        () async {
          await oldPhoneBackup(asBefore: true);
          // A restore since then moved the key the paper was sealed under to
          // the previous slot.
          final first = await restoreOn(oldDir, oldKeys);
          await first.db.close();
          expect(await oldKeys.previousKey(), isNotNull);
          final p = await restoreOn(oldDir, oldKeys);
          await expectPaperReadable(p);
        },
      );

      test(
        'on a new phone keeps everything else and lists the paper',
        () async {
          await oldPhoneBackup(asBefore: true);
          final dir = Directory('${root.path}/new')..createSync();
          final p = await restoreOn(dir, MemoryKeyStore());
          expect(p.stats.filesToAddAgain, 1);
          expect(p.stats.attachments, 3);

          final entry = (await LocalVaultStore(p.db).entries()).single;
          expect(entry.institution, 'Sample Bank');
          expect(entry.photoPaths, isEmpty);
          expect(await filesToAddAgain(p.db), [
            const FileToAddAgain(table: 'vault_entries', id: 'v1'),
          ]);
          final n = await p.db
              .customSelect('SELECT count(*) AS n FROM transactions')
              .getSingle();
          expect(n.read<int>('n'), 50);
          final jewel = await p.db.select(p.db.jewelleryItems).getSingle();
          final jp = (jsonDecode(jewel.photoPaths) as List).cast<String>();
          expect(
            await vaultAt(dir, p.keys).read(jp.first),
            photos[0].readAsBytesSync(),
          );
          // Nothing unreadable was written to the phone: every file there
          // (the jewellery photos and the deed scan) opens with its key.
          final onDisk = Directory('${dir.path}/attachments')
              .listSync()
              .whereType<File>()
              .toList();
          expect(onDisk, hasLength(3));
          for (final f in onDisk) {
            expect(await vaultAt(dir, p.keys).read(f.path), isNotNull);
          }

          // The vault lists it until a paper is added again.
          final storage = vaultAt(dir, p.keys);
          final vault = vaultService(p.db, storage);
          expect((await vault.papersToAddAgain()).single.id, 'v1');
          final src = File('${root.path}/again.pdf')
            ..writeAsBytesSync(original);
          final added = await vault.addPhoto(src.path);
          await vault.saveEntry(entry.copyWith(photoPaths: [added]));
          expect(await vault.papersToAddAgain(), isEmpty);
          expect(await vault.readFile(added), original);
        },
      );
    });
  });

  test('the note can be dismissed and keeps other tables', () async {
    final db = memoryDb();
    addTearDown(db.close);
    await addVaultEntry(db, 'v1', const []);
    await noteFilesToAddAgain(db, const [
      FileToAddAgain(table: 'vault_entries', id: 'v1'),
      FileToAddAgain(table: 'document_attachments', id: 'd1'),
    ]);
    // Adding the same row again does not list it twice.
    await noteFilesToAddAgain(db, const [
      FileToAddAgain(table: 'vault_entries', id: 'v1'),
    ]);
    expect(await filesToAddAgain(db), hasLength(2));
    final tmp = await Directory.systemTemp.createTemp('pulse_note');
    addTearDown(() => tmp.delete(recursive: true));
    final vault = vaultService(
      db,
      EncryptedAttachmentStorage(
        keys: MemoryKeyStore('k'),
        root: () async => tmp,
      ),
    );
    expect(await vault.papersToAddAgain(), hasLength(1));
    await vault.dismissPapersToAddAgain();
    expect(await vault.papersToAddAgain(), isEmpty);
    expect(await filesToAddAgain(db), [
      const FileToAddAgain(table: 'document_attachments', id: 'd1'),
    ]);
    await clearFilesToAddAgain(db);
    expect(await filesToAddAgain(db), isEmpty);
    await db.putSetting(filesToAddAgainSetting, 'not json');
    expect(await filesToAddAgain(db), isEmpty);
  });
}
