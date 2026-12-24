import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pulse/backup/attachment_files.dart'
    show encryptedAttachmentTables;
import 'package:pulse/backup/backup_controller.dart';
import 'package:pulse/backup/backup_crypto.dart';
import 'package:pulse/backup/backup_keystore.dart';
import 'package:pulse/backup/backup_provider.dart';
import 'package:pulse/backup/backup_state.dart';
import 'package:pulse/backup/key_envelope.dart';
import 'package:pulse/backup/recovery_phrase.dart';
import 'package:pulse/backup/restore_service.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/vault/release.dart';
import 'package:pulse/data/local/attachments.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/db_key.dart';
import 'package:pulse/data/local/encrypted_attachments.dart';
import 'package:pulse/data/local/open.dart';
import 'package:pulse/data/local/price_service.dart';
import 'package:pulse/data/local/protected_files.dart';
import 'package:pulse/data/local/protected_files_migration.dart';
import 'package:pulse/data/local/vault_store.dart';
import 'package:pulse/data/local/wealth_store.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/vault_service.dart';
import 'package:pulse/data/wealth_models.dart';
import 'package:pulse/data/wealth_service.dart';
import 'package:pulse/features/wealth/wealth_widgets.dart';

import '../backup/support.dart' show memoryDb;

final _now = DateTime(2026, 11, 24, 10);

/// Synthetic scan: an image header, a marker and random bytes.
Uint8List scan(String marker, {int size = 4000, int seed = 5}) {
  final rng = Random(seed);
  return Uint8List.fromList([
    0xFF, 0xD8, 0xFF, 0xE0, // JPEG start
    ...utf8.encode(' $marker '),
    ...List.generate(size, (_) => rng.nextInt(256)),
  ]);
}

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

WealthService wealthService(
  WealthStore store,
  AttachmentStorage storage, {
  Future<void> Function(Iterable<String>)? discard,
}) => WealthService(
  store: store,
  prices: PriceService(store: store, dio: null, clock: () => _now),
  fundLookup: FundLookup(null),
  storage: storage,
  discardSources: discard,
  clock: () => _now,
);

VaultService vaultService(PulseDatabase db, AttachmentStorage s) =>
    VaultService(
      store: LocalVaultStore(db),
      storage: s,
      relay: const UnavailableInactivityRelay(),
      sources: () async => const VaultSourceData(),
    );

/// Fails the [failOn]th file it is asked to seal (counting from 1), as a run
/// that stops part way would.
class FlakyStorage extends EncryptedAttachmentStorage {
  FlakyStorage({required super.keys, required super.root, this.failOn = 2});
  final int failOn;
  int calls = 0;

  @override
  Future<String> store(
    List<int> content, {
    String extension = '',
    String? baseName,
  }) {
    if (++calls == failOn) throw const FileSystemException('disk full');
    return super.store(content, extension: extension, baseName: baseName);
  }
}

void main() {
  late Directory tmp;
  late Directory legacy;
  late Directory private;
  late MemoryKeyStore keys;

  EncryptedAttachmentStorage storage([DatabaseKeyStore? k]) =>
      EncryptedAttachmentStorage(keys: k ?? keys, root: () async => private);

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('pulse_docs');
    legacy = Directory('${tmp.path}/Documents/attachments')
      ..createSync(recursive: true);
    private = Directory('${tmp.path}/Support/private_files');
    keys = MemoryKeyStore('device-key');
  });
  tearDown(() => tmp.delete(recursive: true));

  /// A picked file, in a folder standing in for the picker's temporary one.
  File picked(String name, List<int> bytes) => File('${tmp.path}/picker/$name')
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes);

  test('every table with files is moved, backed up and sealed on restore', () {
    expect(encryptedAttachmentTables, fileColumns.keys.toSet());
  });

  group('new files', () {
    test('a document scan is encrypted on disk and opens again', () async {
      final db = memoryDb();
      addTearDown(db.close);
      final s = storage();
      final svc = wealthService(
        LocalWealthStore(db),
        s,
        discard: (paths) => deleteTemporaryCopies(
          paths,
          roots: [Directory('${tmp.path}/picker')],
        ),
      );
      final original = scan('passport-page');
      final src = picked('passport.jpg', original);
      final saved = await svc.saveDocument(
        WealthDocument(
          id: 'd1',
          title: 'Passport',
          category: DocCategory.passport,
          createdAt: _now,
        ),
        newFileSources: [src.path],
      );
      final path = saved.filePaths.single;
      expect(p.isWithin(private.path, path), isTrue);
      expect(path, endsWith('.jpg.enc'));
      final onDisk = File(path).readAsBytesSync();
      expect(EncryptedAttachmentStorage.isEncrypted(onDisk), isTrue);
      expect(containsBytes(onDisk, utf8.encode('passport-page')), isFalse);
      expect(await s.read(path), original);
      // The picker's copy is gone; nothing readable is left behind.
      expect(src.existsSync(), isFalse);
      expect(legacy.listSync(), isEmpty);
    });

    test('a jewellery photo is encrypted on disk and opens again', () async {
      final db = memoryDb();
      addTearDown(db.close);
      final s = storage();
      final discarded = <String>[];
      final svc = wealthService(
        LocalWealthStore(db),
        s,
        discard: (paths) async => discarded.addAll(paths),
      );
      final original = scan('ring-photo', seed: 9);
      final src = picked('ring.jpg', original);
      final saved = await svc.saveJewellery(
        JewelleryItem(
          id: 'j1',
          name: 'Gold ring',
          weightGrams: 10,
          karat: 22,
          createdAt: _now,
        ),
        newPhotoSources: [src.path],
      );
      final path = saved.photoPaths.single;
      final onDisk = File(path).readAsBytesSync();
      expect(EncryptedAttachmentStorage.isEncrypted(onDisk), isTrue);
      expect(containsBytes(onDisk, utf8.encode('ring-photo')), isFalse);
      expect(await s.read(path), original);
      expect(discarded, [src.path]);
      // Removing it deletes the sealed file.
      await svc.deleteJewellery('j1');
      expect(File(path).existsSync(), isFalse);
    });

    test('a vault paper drops the picker copy once stored', () async {
      final db = memoryDb();
      addTearDown(db.close);
      final discarded = <String>[];
      final svc = VaultService(
        store: LocalVaultStore(db),
        storage: storage(),
        relay: const UnavailableInactivityRelay(),
        sources: () async => const VaultSourceData(),
        discardSources: (paths) async => discarded.addAll(paths),
      );
      final src = picked('deed.pdf', scan('deed'));
      final stored = await svc.addPhoto(src.path);
      expect(p.isWithin(private.path, stored), isTrue);
      expect(discarded, [src.path]);
    });

    test(
      'temporary copies are deleted only inside the temporary folders',
      () async {
        final inside = picked('a.jpg', [1, 2, 3]);
        final outside = File('${tmp.path}/mine/original.jpg')
          ..createSync(recursive: true)
          ..writeAsBytesSync([4, 5, 6]);
        await deleteTemporaryCopies(
          [
            inside.path,
            outside.path,
            'demo:1',
            '${tmp.path}/picker/../mine/original.jpg',
          ],
          roots: [Directory('${tmp.path}/picker')],
        );
        expect(inside.existsSync(), isFalse);
        expect(outside.existsSync(), isTrue);
      },
    );
  });

  group('files saved by earlier versions', () {
    late PulseDatabase db;
    late Map<String, Uint8List> originals;

    /// The ledger as build 4c9b43d left it: Wealth files copied as they
    /// were into Documents/attachments, vault papers sealed in the same
    /// folder.
    Future<void> asBefore() async {
      final plain = PrivateAttachmentStorage(root: () async => legacy);
      final sealed = EncryptedAttachmentStorage(
        keys: keys,
        root: () async => legacy,
      );
      originals = {
        'ring': scan('ring', seed: 1),
        'chain': scan('chain', seed: 2),
        'deed': scan('deed', seed: 3),
        'policy': scan('policy', seed: 4),
        'passport': scan('passport', seed: 5),
      };
      Future<String> add(AttachmentStorage s, String name) async {
        final src = picked('$name.jpg', originals[name]!);
        return s.import(src.path);
      }

      final ring = await add(plain, 'ring');
      final chain = await add(plain, 'chain');
      await db
          .into(db.jewelleryItems)
          .insert(
            JewelleryItemsCompanion.insert(
              id: 'j1',
              name: 'Gold ring',
              weightGrams: 12.5,
              karat: 22,
              photoPaths: Value(jsonEncode([ring, chain, 'demo:ring'])),
            ),
          );
      await db
          .into(db.documentAttachments)
          .insert(
            DocumentAttachmentsCompanion.insert(
              id: 'd1',
              title: 'Title deed',
              category: 'title_deed',
              filePaths: Value(
                jsonEncode([
                  await add(plain, 'deed'),
                  await add(plain, 'policy'),
                ]),
              ),
            ),
          );
      await db
          .into(db.vaultEntries)
          .insert(
            VaultEntriesCompanion.insert(
              id: 'v1',
              type: 'identity',
              institution: 'Sample Bank',
              photoPaths: Value(jsonEncode([await add(sealed, 'passport')])),
            ),
          );
    }

    ProtectedFilesMigration migration([EncryptedAttachmentStorage? s]) =>
        ProtectedFilesMigration(
          db: db,
          storage: s ?? storage(),
          legacyDir: () async => legacy,
        );

    /// Every file the ledger refers to, opened through the app's storage.
    Future<Map<String, Uint8List?>> everyFile() async {
      final s = storage();
      final wealth = wealthService(LocalWealthStore(db), s);
      final out = <String, Uint8List?>{};
      final jewel = (await wealth.jewelleryViews()).single.item;
      out['ring'] = await s.read(jewel.photoPaths[0]);
      out['chain'] = await s.read(jewel.photoPaths[1]);
      final doc = (await wealth.documents()).single;
      out['deed'] = await s.read(doc.filePaths[0]);
      out['policy'] = await s.read(doc.filePaths[1]);
      final entry = (await LocalVaultStore(db).entries()).single;
      out['passport'] = await vaultService(
        db,
        s,
      ).readFile(entry.photoPaths.single);
      return out;
    }

    Future<List<String>> allPaths() async =>
        (await ProtectedFilesMigration.referencedPaths(db)).toList();

    setUp(() async {
      db = memoryDb();
      await asBefore();
    });
    tearDown(() => db.close());

    test('still open before they are moved', () async {
      expect(await everyFile(), originals);
    });

    test('are sealed, moved and their originals deleted', () async {
      final r = await migration().run();
      expect(r.encrypted, 4);
      expect(r.moved, 1);
      expect(r.failed, 0);
      expect(r.missing, 0);

      for (final path in await allPaths()) {
        expect(p.isWithin(private.path, path), isTrue, reason: path);
        final b = File(path).readAsBytesSync();
        expect(EncryptedAttachmentStorage.isEncrypted(b), isTrue);
        for (final name in originals.keys) {
          expect(containsBytes(b, utf8.encode(' $name ')), isFalse);
        }
      }
      // The demo placeholder is left as it is.
      final jewel = await db.select(db.jewelleryItems).getSingle();
      expect(jsonDecode(jewel.photoPaths), contains('demo:ring'));
      // Nothing is left in Documents.
      expect(legacy.existsSync(), isFalse);
      expect(await everyFile(), originals);
      expect(await db.setting(protectedFilesMigratedSetting), 'done');

      // A second run has nothing to do.
      final again = await migration().run();
      expect(again.skipped, isTrue);
      expect(await everyFile(), originals);
    });

    test('two runs at once share the work and both finish', () async {
      final a = migration().run(), b = migration().run();
      final both = await Future.wait([a, b])
          .timeout(const Duration(seconds: 10));
      expect(identical(both[0], both[1]), isTrue);
      expect(both[0].encrypted, 4);
      expect(await everyFile(), originals);
      // Once finished, a later run starts afresh and finds nothing to do.
      expect((await migration().run()).skipped, isTrue);
    });

    test('a run that stops part way is finished by the next', () async {
      final flaky = FlakyStorage(keys: keys, root: () async => private);
      final first = await migration(flaky).run();
      expect(first.failed, 1);
      expect(first.complete, isFalse);
      expect(await db.setting(protectedFilesMigratedSetting), isNull);
      // Everything opens in between, moved or not.
      expect(await everyFile(), originals);
      // The file that failed is still where it was.
      final left = [
        for (final path in await allPaths())
          if (p.isWithin(legacy.path, path)) path,
      ];
      expect(left, hasLength(1));
      expect(File(left.single).existsSync(), isTrue);

      final second = await migration().run();
      expect(second.failed, 0);
      expect(second.encrypted, 1);
      expect(await everyFile(), originals);
      for (final path in await allPaths()) {
        expect(p.isWithin(private.path, path), isTrue);
      }
      // One sealed file per paper, no strays.
      expect(private.listSync().whereType<File>(), hasLength(5));
      expect(legacy.existsSync(), isFalse);
    });

    test(
      'a run that stopped after saving a row deletes the leftover',
      () async {
        await migration().run();
        // As if the app stopped between pointing the row at the sealed copy
        // and deleting the original: the original is back, nothing uses it.
        final leftover = File('${legacy.path}/stray.jpg')
          ..createSync(recursive: true)
          ..writeAsBytesSync(originals['deed']!);
        await db.putSetting(protectedFilesMigratedSetting, '');
        final r = await migration().run();
        expect(r.removed, 1);
        expect(leftover.existsSync(), isFalse);
        expect(await everyFile(), originals);
      },
    );

    test(
      'a run that stopped after sealing but before saving the row',
      () async {
        // The sealed copy was written, the row still names the original.
        final doc = await db.select(db.documentAttachments).getSingle();
        final deed = (jsonDecode(doc.filePaths) as List).cast<String>().first;
        await storage().store(
          originals['deed']!,
          extension: '.jpg',
          baseName: p.basenameWithoutExtension(deed),
        );
        final r = await migration().run();
        expect(r.failed, 0);
        expect(await everyFile(), originals);
        expect(private.listSync().whereType<File>(), hasLength(5));
      },
    );

    test('files the app folder moved away from are found by name', () async {
      // An update can move the app's folders: rows name the old place.
      final jewel = await db.select(db.jewelleryItems).getSingle();
      final paths = (jsonDecode(jewel.photoPaths) as List).cast<String>();
      final moved = [
        for (final x in paths)
          x.startsWith('demo:')
              ? x
              : '/old/container/Documents/attachments/${p.basename(x)}',
      ];
      await (db.update(db.jewelleryItems)..where((t) => t.id.equals('j1')))
          .write(JewelleryItemsCompanion(photoPaths: Value(jsonEncode(moved))));
      await migration().run();
      expect(await everyFile(), originals);
      // Once moved, the old names still open through the new folder.
      expect(await storage().read(moved.first), originals['ring']);
    });

    test(
      'a file that is gone is left listed and does not stop the run',
      () async {
        final doc = await db.select(db.documentAttachments).getSingle();
        final paths = (jsonDecode(doc.filePaths) as List).cast<String>();
        File(paths.last).deleteSync();
        final r = await migration().run();
        expect(r.missing, 1);
        expect(r.complete, isTrue);
        final after = await db.select(db.documentAttachments).getSingle();
        expect((jsonDecode(after.filePaths) as List), contains(paths.last));
        expect(await db.setting(protectedFilesMigratedSetting), 'done');
      },
    );
  });

  group('backup and restore', () {
    final now = DateTime.utc(2026, 12, 1, 9);

    Future<PulseDatabase> openAt(Directory dir, DatabaseKeyStore k) =>
        openEncryptedDatabase(keys: k, directory: dir, background: false);

    test(
      'documents stay readable on a new phone, before and after moving',
      () async {
        // Old phone: files as 4c9b43d kept them, one backup made then (as
        // that version made it), then the move and a backup after it.
        final oldDir = Directory('${tmp.path}/old')..createSync();
        final oldKeys = MemoryKeyStore();
        final db = await openAt(oldDir, oldKeys);
        final plain = PrivateAttachmentStorage(root: () async => legacy);
        final ring = scan('ring', seed: 21), deed = scan('deed', seed: 22);
        await db
            .into(db.jewelleryItems)
            .insert(
              JewelleryItemsCompanion.insert(
                id: 'j1',
                name: 'Gold ring',
                weightGrams: 10,
                karat: 22,
                photoPaths: Value(
                  jsonEncode([await plain.import(picked('r.jpg', ring).path)]),
                ),
              ),
            );
        await db
            .into(db.documentAttachments)
            .insert(
              DocumentAttachmentsCompanion.insert(
                id: 'd1',
                title: 'Title deed',
                category: 'title_deed',
                filePaths: Value(
                  jsonEncode([await plain.import(picked('d.jpg', deed).path)]),
                ),
              ),
            );
        final clouds = [
          MemoryBackupProvider(id: 'supabase', clock: () => now),
          MemoryBackupProvider(id: 'supabase', clock: () => now),
        ];
        final phrase = RecoveryPhrase.generate().join(' ');
        final oldFiles = EncryptedAttachmentStorage(
          keys: oldKeys,
          root: () async => private,
        );
        Future<BackupService> backupService({required bool asBefore}) =>
            BackupService(
              db: db,
              kv: MemoryKvStore(),
              keys: MemoryBackupKeyStore(),
              cloud: clouds[asBefore ? 0 : 1],
              analytics: NoopAnalytics(),
              exportDir: () async => oldDir,
              kdf: KdfParams.testing,
              chunkSize: 2048,
              clock: () => now,
              readAttachment: asBefore ? null : oldFiles.read,
            ).load();
        final before = await backupService(asBefore: true);
        await before.enable(
          secret: phrase,
          secretKind: 'phrase',
          destination: BackupDestination.cloud,
        );
        expect(before.state.lastError, isNull);

        await ProtectedFilesMigration(
          db: db,
          storage: oldFiles,
          legacyDir: () async => legacy,
        ).run();
        final after = await backupService(asBefore: false);
        await after.enable(
          secret: phrase,
          secretKind: 'phrase',
          destination: BackupDestination.cloud,
        );
        expect(after.state.lastError, isNull);
        await db.close();

        Future<void> restoreAndCheck(int version) async {
          final dir = Directory('${tmp.path}/new$version')..createSync();
          final k = MemoryKeyStore();
          final live = await openAt(dir, k);
          final files = Directory('${dir.path}/private_files');
          final svc = RestoreService(
            host: DeviceRestoreHost(
              supportDir: dir,
              attachmentsDir: files,
              keys: k,
              live: live,
              encryptedFilesDir: () async => files,
            ),
            analytics: NoopAnalytics(),
            adopt: (KeyEnvelope e, Uint8List dk, BackupDestination d) async {},
          );
          final u = await svc.unlock(clouds[version], phrase, source: 'cloud');
          final stats = await svc.restore(u, u.versions.single);
          expect(stats.attachments, 2);
          final restored = await openAt(dir, k);
          addTearDown(restored.close);
          final s = EncryptedAttachmentStorage(
            keys: k,
            root: () async => files,
          );
          final w = wealthService(LocalWealthStore(restored), s);
          final j = (await w.jewelleryViews()).single.item.photoPaths.single;
          final d = (await w.documents()).single.filePaths.single;
          for (final path in [j, d]) {
            expect(p.isWithin(files.path, path), isTrue);
            expect(
              EncryptedAttachmentStorage.isEncrypted(
                File(path).readAsBytesSync(),
              ),
              isTrue,
            );
          }
          expect(await s.read(j), ring);
          expect(await s.read(d), deed);
        }

        await restoreAndCheck(0);
        await restoreAndCheck(1);
      },
    );
  });

  group('showing a photo', () {
    Future<void> pumpImage(WidgetTester tester, String path) async {
      PulseTheme.useGoogleFonts = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [attachmentStorageProvider.overrideWithValue(storage())],
          child: MaterialApp(
            theme: PulseTheme.dark,
            home: SizedBox(
              width: 120,
              height: 120,
              child: AttachmentImage(path),
            ),
          ),
        ),
      );
      // The file is read and opened off the frame.
      for (var i = 0; i < 40 && find.byType(Image).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
    }

    testWidgets('a sealed file is opened in memory, never from disk', (
      tester,
    ) async {
      final path = (await tester.runAsync(
        () => storage().store(scan('shown'), extension: '.jpg'),
      ))!;
      await pumpImage(tester, path);
      final image = tester.widget<Image>(find.byType(Image));
      expect(image.image, isA<MemoryImage>());
      expect((image.image as MemoryImage).bytes, scan('shown'));
    });

    testWidgets('a file that is gone shows the placeholder', (tester) async {
      await pumpImage(tester, '${tmp.path}/nowhere.jpg.enc');
      final image = tester.widget<Image>(find.byType(Image));
      expect(image.image, isA<FileImage>());
    });
  });
}
