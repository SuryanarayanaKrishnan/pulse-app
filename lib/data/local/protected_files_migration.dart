import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:path/path.dart' as p;

import 'database.dart';
import 'encrypted_attachments.dart';

/// Settings key set once every file the ledger refers to is in encrypted
/// storage.
const protectedFilesMigratedSetting = 'files.protected.v1';

/// Tables that refer to files, and the column holding the JSON list of paths.
/// Backups carry these files and restores seal them again
/// (`encryptedAttachmentTables` must list the same tables).
const fileColumns = {
  'jewellery_items': 'photo_paths',
  'document_attachments': 'file_paths',
  'vault_entries': 'photo_paths',
};

/// What one run of [ProtectedFilesMigration] did.
class ProtectedFilesReport {
  const ProtectedFilesReport({
    this.encrypted = 0,
    this.moved = 0,
    this.missing = 0,
    this.failed = 0,
    this.removed = 0,
    this.skipped = false,
  });

  /// Files that were kept as they were added and are now sealed.
  final int encrypted;

  /// Files that were already sealed and moved into the new folder.
  final int moved;

  /// Paths whose file is on neither the old nor the new place.
  final int missing;

  /// Files that could not be moved this time; the next run tries again.
  final int failed;

  /// Leftover copies deleted from the old folder.
  final int removed;

  /// True when an earlier run had already finished.
  final bool skipped;

  bool get complete => failed == 0;
}

/// Moves the files the ledger refers to (Wealth documents, jewellery photos,
/// family vault papers) into [storage]: a file kept as it was added is
/// sealed, one that is already sealed is moved as it is. Each row is pointed
/// at the new file before the old one is deleted.
///
/// Safe to stop at any point and run again: a file is only deleted once no
/// row refers to it, a row only changes once its new file is fully written,
/// and a later run picks up whatever is left. Once nothing is left it notes
/// [protectedFilesMigratedSetting] and later runs return straight away.
class ProtectedFilesMigration {
  ProtectedFilesMigration({
    required this.db,
    required this.storage,
    required this.legacyDir,
  });

  final PulseDatabase db;
  final EncryptedAttachmentStorage storage;

  /// Where earlier versions kept the files (`Documents/attachments`).
  final Future<Directory> Function() legacyDir;

  static final _running = <PulseDatabase, Future<ProtectedFilesReport>>{};

  /// Runs the migration once at a time per database.
  Future<ProtectedFilesReport> run() {
    final busy = _running[db];
    if (busy != null) return busy;
    // The callback must not hand back the removed future: whenComplete
    // would then wait for itself.
    final f = _run().whenComplete(() {
      _running.remove(db);
    });
    _running[db] = f;
    return f;
  }

  Future<ProtectedFilesReport> _run() async {
    if (await db.setting(protectedFilesMigratedSetting) == 'done') {
      return const ProtectedFilesReport(skipped: true);
    }
    final root = await storage.root();
    final rootPath = p.normalize(root.absolute.path);
    final legacy = await legacyDir();
    var encrypted = 0, moved = 0, missing = 0, failed = 0;

    for (final e in fileColumns.entries) {
      final rows = await db
          .customSelect('SELECT id, ${e.value} AS paths FROM ${e.key}')
          .get();
      for (final row in rows) {
        final id = row.read<String>('id');
        for (final path in _decode(row.readNullable<String>('paths'))) {
          if (path.startsWith('demo:')) continue;
          final here = p.normalize(File(path).absolute.path);
          if (p.isWithin(rootPath, here) && File(here).existsSync()) continue;
          try {
            final src = _source(path, legacy);
            if (src == null) {
              // Already moved by a run that stopped before saving the row,
              // or gone. Point the row at the moved file when there is one.
              final already = await storage.locate(path);
              if (already != null && p.isWithin(rootPath, already.path)) {
                await _repoint(e.key, e.value, id, path, already.path);
              } else {
                missing++;
              }
              continue;
            }
            final bytes = await src.readAsBytes();
            final String dest;
            if (EncryptedAttachmentStorage.isEncrypted(bytes)) {
              dest = await storage.adopt(bytes, p.basename(src.path));
              moved++;
            } else {
              final name = p.basename(src.path);
              dest = await storage.store(
                bytes,
                extension: EncryptedAttachmentStorage.extensionOf(name),
                baseName: p.basenameWithoutExtension(name),
              );
              encrypted++;
            }
            await _repoint(e.key, e.value, id, path, dest);
            if (p.normalize(src.absolute.path) != p.normalize(dest)) {
              await src.delete();
            }
          } on Object catch (err) {
            failed++;
            debugPrint('Could not move a file into private storage: $err');
          }
        }
      }
    }

    final removed = await _sweep(legacy, rootPath);
    await _clearPartials(root);
    if (failed == 0) {
      await db.putSetting(protectedFilesMigratedSetting, 'done');
    }
    return ProtectedFilesReport(
      encrypted: encrypted,
      moved: moved,
      missing: missing,
      failed: failed,
      removed: removed,
    );
  }

  /// The file [path] refers to: where it was saved, or the file of the same
  /// name in the old folder (the app's folders can move with an update).
  static File? _source(String path, Directory legacy) {
    final f = File(path);
    if (f.existsSync()) return f;
    final name = p.basename(path);
    if (name.isEmpty || name == '.' || name == '..') return null;
    final g = File(p.join(legacy.path, name));
    return g.existsSync() ? g : null;
  }

  /// Replaces [from] with [to] in the row's list, reading the list again
  /// inside the transaction so an edit made meanwhile is kept.
  Future<void> _repoint(
    String table,
    String column,
    String id,
    String from,
    String to,
  ) => db.transaction(() async {
    final row = await db
        .customSelect(
          'SELECT $column AS paths FROM $table WHERE id = ?',
          variables: [Variable.withString(id)],
        )
        .getSingleOrNull();
    if (row == null) return;
    final raw = row.readNullable<String>('paths');
    final list = _decode(raw);
    if (!list.contains(from)) return;
    final next = [for (final x in list) x == from ? to : x];
    await db.customUpdate(
      'UPDATE $table SET $column = ? WHERE id = ?',
      variables: [
        Variable.withString(jsonEncode(next)),
        Variable.withString(id),
      ],
      updates: {
        for (final t in db.allTables)
          if (t.actualTableName == table) t,
      },
    );
  });

  /// Deletes files in the old folder that no row refers to any more (left
  /// when a run stopped between saving a row and deleting the old file), and
  /// the folder itself once it is empty.
  Future<int> _sweep(Directory legacy, String rootPath) async {
    if (!legacy.existsSync()) return 0;
    if (p.isWithin(legacy.absolute.path, rootPath) ||
        p.equals(legacy.absolute.path, rootPath)) {
      return 0;
    }
    final referenced = await referencedPaths(db);
    final names = {for (final x in referenced) p.basename(x)};
    var removed = 0;
    for (final f in legacy.listSync().whereType<File>()) {
      final full = p.normalize(f.absolute.path);
      if (referenced.contains(full) || names.contains(p.basename(full))) {
        continue;
      }
      try {
        await f.delete();
        removed++;
      } on Object catch (e) {
        debugPrint('Could not delete an old copy: $e');
      }
    }
    try {
      if (legacy.listSync().isEmpty) await legacy.delete();
    } on Object {
      // Not empty or not ours to remove; harmless.
    }
    return removed;
  }

  /// Half-written files left by a run that stopped mid-write.
  static Future<void> _clearPartials(Directory root) async {
    if (!root.existsSync()) return;
    for (final f in root.listSync().whereType<File>()) {
      if (!f.path.endsWith('.part')) continue;
      try {
        await f.delete();
      } on Object {
        // Tried again next time.
      }
    }
  }

  /// Every file path the ledger refers to, normalised.
  @visibleForTesting
  static Future<Set<String>> referencedPaths(PulseDatabase db) async {
    final out = <String>{};
    for (final e in fileColumns.entries) {
      final rows = await db
          .customSelect('SELECT ${e.value} AS paths FROM ${e.key}')
          .get();
      for (final r in rows) {
        for (final x in _decode(r.readNullable<String>('paths'))) {
          if (!x.startsWith('demo:'))
            out.add(p.normalize(File(x).absolute.path));
        }
      }
    }
    return out;
  }

  static List<String> _decode(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final v = jsonDecode(raw);
      return v is List ? v.whereType<String>().toList() : const [];
    } on FormatException {
      return const [];
    }
  }
}
