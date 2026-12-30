import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;

import '../data/local/database.dart';
import '../data/local/encrypted_attachments.dart';
import '../data/local/ids.dart';
import '../data/local/protected_files_migration.dart' show fileColumns;
import 'attachment_files.dart';
import 'backup_crypto.dart';
import 'backup_format.dart';
import 'backup_provider.dart';
import 'db_snapshot.dart';
import 'key_envelope.dart';

const keyObject = 'key.json';
const manifestPrefix = 'manifests/';
const chunkPrefix = 'chunks/';

/// Rewrites a dump made by an older schema into the shape the current schema
/// expects. Keyed by the schema version it upgrades FROM (n -> n+1). Empty
/// today: v1 -> v2 only added tables, which restore by simply being absent.
typedef RowUpgrader = void Function(Map<String, TableDump> tables);

class BackupStats {
  const BackupStats({
    required this.manifestName,
    required this.createdAt,
    required this.chunksUploaded,
    required this.chunksReused,
    required this.bytesUploaded,
    required this.rows,
    required this.attachments,
    required this.skippedAttachments,
  });
  final String manifestName;
  final DateTime createdAt;
  final int chunksUploaded;
  final int chunksReused;
  final int bytesUploaded;
  final int rows;
  final int attachments;
  final int skippedAttachments;
}

class RestoreStats {
  const RestoreStats({
    required this.rows,
    required this.attachments,
    required this.createdAt,
    this.filesToAddAgain = 0,
  });
  final int rows;
  final int attachments;
  final DateTime createdAt;

  /// Files the snapshot carried in a form this phone cannot open (see
  /// [filesToAddAgainSetting]); everything else was restored.
  final int filesToAddAgain;
}

/// Creates, lists and restores encrypted snapshots on a [BackupProvider].
///
/// Layout in the store:
/// ```
/// key.json                     wrapped data key + Argon2id parameters
/// manifests/<time>-<id>.bin    encrypted manifest per snapshot
/// chunks/<hmac id>             encrypted, content-addressed pieces
/// ```
/// A snapshot exists only once its manifest is written, and the manifest is
/// written last, so an interrupted upload leaves unreferenced chunks but
/// never a half snapshot.
class BackupEngine {
  BackupEngine({
    required this.provider,
    required this.dataKey,
    this.chunkSize = 2 * 1024 * 1024,
    this.rowsPerChunk = 400,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final BackupProvider provider;
  final Uint8List dataKey;
  final int chunkSize;
  final int rowsPerChunk;
  final DateTime Function() _clock;

  SecretKey? _chunkKey, _manifestKey, _idKey;

  Future<void> _init() async {
    _chunkKey ??= await BackupCrypto.subKey(dataKey, 'chunk');
    _manifestKey ??= await BackupCrypto.subKey(dataKey, 'manifest');
    _idKey ??= await BackupCrypto.subKey(dataKey, 'id');
  }

  /// A snapshot id from the key envelope in [provider], or null.
  static Future<KeyEnvelope?> readEnvelope(BackupProvider provider) async {
    final bytes = await provider.read(keyObject);
    return bytes == null ? null : KeyEnvelope.decode(bytes);
  }

  // ---- backup -------------------------------------------------------------

  /// Files are stored in the snapshot as the person added them: [readFile]
  /// opens files the phone keeps encrypted (see [EncryptedAttachmentStorage]),
  /// so a restore on any phone can seal them again under its own key. The
  /// snapshot itself is end-to-end encrypted like everything else in it.
  Future<BackupStats> backup({
    required PulseDatabase db,
    int keep = 5,
    bool prune = true,
    AttachmentReader? readFile,
    void Function(double progress)? onProgress,
  }) async {
    await _init();
    await provider.ensureReady();
    final existing = {for (final o in await provider.list(chunkPrefix)) o.name};
    var uploaded = 0, reused = 0, bytes = 0;

    Future<String> put(Uint8List plain) async {
      final id = await BackupCrypto.chunkId(_idKey!, plain);
      final name = '$chunkPrefix$id';
      if (existing.contains(name)) {
        reused++;
      } else {
        final sealed = await BackupCrypto.seal(
          _chunkKey!,
          plain,
          aad: utf8.encode(id),
        );
        await provider.write(name, sealed);
        existing.add(name);
        uploaded++;
        bytes += sealed.length;
      }
      return id;
    }

    final dumps = await dumpTables(db);
    final tables = <TableEntry>[];
    for (final d in dumps) {
      final ids = <String>[];
      for (var i = 0; i < d.rows.length; i += rowsPerChunk) {
        final end = i + rowsPerChunk > d.rows.length
            ? d.rows.length
            : i + rowsPerChunk;
        ids.add(
          await put(
            Uint8List.fromList(
              encodeChunk(d.name, d.columns, d.rows.sublist(i, end)),
            ),
          ),
        );
      }
      tables.add(TableEntry(name: d.name, rows: d.rows.length, chunks: ids));
    }
    onProgress?.call(0.2);

    final paths = _attachmentPaths(dumps);
    final attachments = <AttachmentEntry>[];
    var skipped = 0;
    var done = 0;
    for (final path in paths) {
      final f = File(path);
      final here = await f.exists();
      final ids = <String>[];
      var size = 0;
      // Encrypted files are opened so the snapshot holds their content. One
      // that cannot be opened here is kept exactly as it is on disk, so a
      // restore can still try the keys it has.
      final sealed =
          here && EncryptedAttachmentStorage.isEncrypted(await _head(f));
      Uint8List? content;
      // A saved path can name a folder that is gone: an iPhone gives the app
      // a new one on every update. [readFile] then finds the file by name.
      if ((sealed || !here) && readFile != null) {
        try {
          content = await readFile(path);
        } on Object {
          content = null;
        }
      }
      if (!here && content == null) {
        skipped++;
        continue;
      }
      if (content != null) {
        for (var i = 0; i < content.length; i += chunkSize) {
          final end = i + chunkSize > content.length
              ? content.length
              : i + chunkSize;
          ids.add(await put(Uint8List.sublistView(content, i, end)));
        }
        size = content.length;
      } else {
        final raf = await f.open();
        try {
          while (true) {
            final part = await raf.read(chunkSize);
            if (part.isEmpty) break;
            size += part.length;
            ids.add(await put(part));
          }
        } finally {
          await raf.close();
        }
      }
      final fileId = await BackupCrypto.chunkId(
        _idKey!,
        utf8.encode(ids.join(',')),
      );
      attachments.add(
        AttachmentEntry(
          origPath: path,
          name: p.basename(path),
          size: size,
          fileId: fileId,
          chunks: ids,
          plain: content != null || !sealed,
        ),
      );
      onProgress?.call(0.2 + 0.7 * (++done / paths.length));
    }

    final now = _clock().toUtc();
    final id = newId();
    final draft = BackupManifest(
      format: backupFormatVersion,
      appSchemaVersion: db.schemaVersion,
      createdAt: now,
      id: id,
      tables: tables,
      attachments: attachments,
      skippedAttachments: skipped,
      treeHash: '',
    );
    final manifest = BackupManifest(
      format: draft.format,
      appSchemaVersion: draft.appSchemaVersion,
      createdAt: now,
      id: id,
      tables: tables,
      attachments: attachments,
      skippedAttachments: skipped,
      treeHash: await _treeHash(draft.allChunks),
    );
    final name =
        '$manifestPrefix${now.millisecondsSinceEpoch.toString().padLeft(15, '0')}-${id.substring(0, 8)}.bin';
    final sealed = await BackupCrypto.seal(
      _manifestKey!,
      manifest.encode(),
      aad: utf8.encode(name),
    );
    await provider.write(name, sealed);
    bytes += sealed.length;
    onProgress?.call(0.95);

    if (prune) await pruneOld(keep: keep);
    onProgress?.call(1);
    return BackupStats(
      manifestName: name,
      createdAt: now,
      chunksUploaded: uploaded,
      chunksReused: reused,
      bytesUploaded: bytes,
      rows: manifest.rowCount,
      attachments: attachments.length,
      skippedAttachments: skipped,
    );
  }

  /// The first bytes of [f], enough to recognise an encrypted file.
  static Future<Uint8List> _head(File f) async {
    final raf = await f.open();
    try {
      return await raf.read(64);
    } finally {
      await raf.close();
    }
  }

  Future<String> _treeHash(Set<String> chunkIds) {
    final sorted = chunkIds.toList()..sort();
    return BackupCrypto.chunkId(_idKey!, utf8.encode(sorted.join(',')));
  }

  /// Tables that refer to files, and the column holding the JSON list.
  /// Tables that refer to files: the same list the move into encrypted
  /// storage uses, so a new table is added in one place.
  static const _fileColumns = fileColumns;

  /// File paths the ledger refers to (jewellery photos, document scans).
  static List<String> _attachmentPaths(Iterable<TableDump> dumps) =>
      _pathTables(dumps).keys.toList()..sort();

  /// Each file path the ledger refers to, with the table that refers to it.
  static Map<String, String> _pathTables(Iterable<TableDump> dumps) {
    final out = <String, String>{};
    for (final d in dumps) {
      final col = _fileColumns[d.name];
      if (col == null) continue;
      final i = d.indexOfColumn(col);
      if (i < 0) continue;
      for (final row in d.rows) {
        final v = row[i];
        if (v is! String) continue;
        try {
          for (final path in (jsonDecode(v) as List).whereType<String>()) {
            if (!path.startsWith('demo:')) out.putIfAbsent(path, () => d.name);
          }
        } catch (_) {}
      }
    }
    return out;
  }

  // ---- versions, retention ------------------------------------------------

  /// Readable snapshots, newest first. Manifests that fail authentication
  /// are left out (and counted by [corruptManifests] on the last call).
  int corruptManifests = 0;

  Future<List<BackupVersion>> versions() async {
    await _init();
    corruptManifests = 0;
    final names = [for (final o in await provider.list(manifestPrefix)) o.name]
      ..sort();
    final out = <BackupVersion>[];
    for (final n in names.reversed) {
      try {
        out.add(BackupVersion(objectName: n, manifest: await readManifest(n)));
      } on BackupIntegrityError {
        corruptManifests++;
      } on FormatException {
        corruptManifests++;
      }
    }
    return out;
  }

  Future<BackupManifest> readManifest(String name) async {
    await _init();
    final blob = await provider.read(name);
    if (blob == null) throw const NoBackupFound();
    final plain = await BackupCrypto.open(
      _manifestKey!,
      blob,
      aad: utf8.encode(name),
    );
    final m = BackupManifest.decode(plain);
    if (m.treeHash != await _treeHash(m.allChunks))
      throw const BackupIntegrityError('manifest');
    return m;
  }

  /// Keeps the newest [keep] snapshots and deletes chunks nothing refers to
  /// any more. Chunks younger than [grace], or whose age the provider cannot report, are never deleted, so a backup
  /// running on another device is not undermined.
  Future<int> pruneOld({
    required int keep,
    Duration grace = const Duration(hours: 2),
  }) async {
    final all = [for (final o in await provider.list(manifestPrefix)) o.name]
      ..sort();
    final drop = all.length > keep
        ? all.sublist(0, all.length - keep)
        : <String>[];
    if (drop.isNotEmpty) await provider.delete(drop);
    final live = <String>{};
    for (final n in all.skip(drop.length)) {
      try {
        live.addAll((await readManifest(n)).allChunks);
      } catch (_) {
        // Cannot read a kept manifest: delete nothing, to be safe.
        return drop.length;
      }
    }
    final cutoff = _clock().subtract(grace);
    final stale = [
      for (final o in await provider.list(chunkPrefix))
        if (!live.contains(o.name.substring(chunkPrefix.length)) &&
            (o.modified != null && o.modified!.isBefore(cutoff)))
          o.name,
    ];
    if (stale.isNotEmpty) await provider.delete(stale);
    return drop.length;
  }

  /// Removes everything this backup owns from the destination.
  static Future<void> deleteEverything(BackupProvider provider) async {
    final names = [for (final o in await provider.list('')) o.name];
    if (names.isNotEmpty) await provider.delete(names);
  }

  // ---- restore ------------------------------------------------------------

  /// Reads a snapshot into [target] (a database that has just been created,
  /// never the live one) and copies its files into [attachmentsDir].
  ///
  /// With [files], files of the tables it encrypts are written through its
  /// encrypted storage, sealed under the restored database's key. A snapshot
  /// from an earlier version may carry such a file sealed under the old
  /// phone's key: it is opened with a key this phone still holds, and when
  /// none opens it the file is left out, the rest is restored, and the entry
  /// is listed under [filesToAddAgainSetting].
  ///
  /// Nothing is written until every piece has been found, decrypted and
  /// verified; files written along the way are removed again if a later step
  /// fails.
  Future<RestoreStats> restoreInto({
    required PulseDatabase target,
    required String manifestName,
    required Directory attachmentsDir,
    RestoreFiles? files,
    Map<int, RowUpgrader> upgraders = const {},
    void Function(double progress)? onProgress,
  }) async {
    await _init();
    final m = await readManifest(manifestName);
    if (m.format > backupFormatVersion ||
        m.appSchemaVersion > target.schemaVersion)
      throw const BackupTooNew();

    final have = {for (final o in await provider.list(chunkPrefix)) o.name};
    final missing = m.allChunks
        .where((c) => !have.contains('$chunkPrefix$c'))
        .length;
    if (missing > 0) throw BackupIncomplete(missing);

    Future<Uint8List> fetch(String id) async {
      final blob = await provider.read('$chunkPrefix$id');
      if (blob == null) throw const BackupIncomplete(1);
      final plain = await BackupCrypto.open(
        _chunkKey!,
        blob,
        aad: utf8.encode(id),
      );
      if (await BackupCrypto.chunkId(_idKey!, plain) != id)
        throw const BackupIntegrityError('chunk');
      return plain;
    }

    Future<Uint8List> fetchFile(AttachmentEntry a) async {
      final out = BytesBuilder(copy: false);
      for (final id in a.chunks) {
        out.add(await fetch(id));
      }
      if (out.length != a.size) throw const BackupIntegrityError('file size');
      return out.takeBytes();
    }

    // 1. Tables, in memory (they are small next to photos).
    final dumps = <String, TableDump>{};
    for (final t in m.tables) {
      TableDump? merged;
      for (final id in t.chunks) {
        final d = decodeChunk(await fetch(id));
        if (merged == null) {
          merged = d;
        } else {
          merged.rows.addAll(d.rows);
        }
      }
      dumps[t.name] = merged ?? TableDump(t.name, const [], []);
    }
    onProgress?.call(0.3);
    for (var v = m.appSchemaVersion; v < target.schemaVersion; v++) {
      upgraders[v]?.call(dumps);
    }

    // 2. Files.
    final owners = _pathTables(dumps.values);
    await attachmentsDir.create(recursive: true);
    final written = <String>[];
    final remap = <String, String>{};
    final unreadable = <String>{};

    Future<void> writeFile(String dest, List<int> bytes) async {
      written.add(dest);
      await File(dest).writeAsBytes(bytes, flush: true);
    }

    String plainDest(String ext) =>
        p.join(attachmentsDir.path, '${newId()}${ext.isEmpty ? '.jpg' : ext}');

    try {
      var done = 0;
      for (final a in m.attachments) {
        final encrypts = files != null && files.encrypts(owners[a.origPath]);
        final ext = EncryptedAttachmentStorage.extensionOf(a.name);
        if (a.plain && !encrypts) {
          // Streamed: plain files can be large.
          final dest = plainDest(ext);
          written.add(dest);
          final sink = File(dest).openWrite();
          try {
            for (final id in a.chunks) {
              sink.add(await fetch(id));
            }
          } finally {
            await sink.close();
          }
          if (await File(dest).length() != a.size)
            throw const BackupIntegrityError('file size');
          remap[a.origPath] = dest;
        } else {
          var content = await fetchFile(a);
          if (!a.plain && EncryptedAttachmentStorage.isEncrypted(content)) {
            if (files == null) {
              // No way to open it here: keep it exactly as it was.
              final dest = plainDest(p.extension(a.name));
              await writeFile(dest, content);
              remap[a.origPath] = dest;
              onProgress?.call(0.3 + 0.6 * (++done / m.attachments.length));
              continue;
            }
            final opened = await files.openSealed(content);
            if (opened == null) {
              unreadable.add(a.origPath);
              onProgress?.call(0.3 + 0.6 * (++done / m.attachments.length));
              continue;
            }
            content = opened;
          }
          if (encrypts) {
            final dest = await files.storage.store(content, extension: ext);
            written.add(dest);
            remap[a.origPath] = dest;
          } else {
            final dest = plainDest(ext);
            await writeFile(dest, content);
            remap[a.origPath] = dest;
          }
        }
        onProgress?.call(0.3 + 0.6 * (++done / m.attachments.length));
      }

      final toAddAgain = <FileToAddAgain>[];
      for (final e in _fileColumns.entries) {
        toAddAgain.addAll(
          _remapPaths(dumps[e.key], e.value, remap, drop: unreadable),
        );
      }

      // 3. Database.
      await importTables(target, dumps.values);
      if (toAddAgain.isNotEmpty) await noteFilesToAddAgain(target, toAddAgain);
      onProgress?.call(1);
      return RestoreStats(
        rows: m.rowCount,
        attachments: m.attachments.length - unreadable.length,
        createdAt: m.createdAt,
        filesToAddAgain: toAddAgain.length,
      );
    } catch (_) {
      for (final path in written) {
        try {
          final f = File(path);
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
      }
      rethrow;
    }
  }

  /// Points [column] of [d] at the restored files, and leaves out [drop]ped
  /// ones. Returns the rows that lost a file that way.
  static List<FileToAddAgain> _remapPaths(
    TableDump? d,
    String column,
    Map<String, String> remap, {
    Set<String> drop = const {},
  }) {
    if (d == null) return const [];
    final i = d.indexOfColumn(column);
    if (i < 0) return const [];
    final idAt = d.indexOfColumn('id');
    final lost = <FileToAddAgain>[];
    for (final row in d.rows) {
      final v = row[i];
      if (v is! String) continue;
      try {
        final before = (jsonDecode(v) as List).whereType<String>().toList();
        final list = [
          for (final x in before)
            if (!drop.contains(x)) remap[x] ?? x,
        ];
        row[i] = jsonEncode(list);
        final id = idAt < 0 ? null : row[idAt];
        if (list.length != before.length && id is String) {
          lost.add(FileToAddAgain(table: d.name, id: id));
        }
      } catch (_) {}
    }
    return lost;
  }
}
