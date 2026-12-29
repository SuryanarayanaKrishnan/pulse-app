// A backup made by the tester build 4c9b43d (schema v17), opened by this
// build on a new phone with the recovery phrase. The objects in
// test/fixtures/upgrade/backup_4c9b43d.json were written by 4c9b43d's own
// backup code (see make_backup_4c9b43d.dart.txt there) from the same
// synthetic ledger the update test uses, with two papers attached.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/backup/attachment_files.dart';
import 'package:pulse/backup/backup_provider.dart';
import 'package:pulse/backup/restore_service.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/data/local/db_key.dart';
import 'package:pulse/data/local/encrypted_attachments.dart';
import 'package:pulse/data/local/open.dart';

import 'upgrade_snapshot.dart';

const _fixtures = 'test/fixtures/upgrade';
final _phrase = '${List.filled(11, 'abandon').join(' ')} about';

Object? _json(String name) =>
    jsonDecode(File('$_fixtures/$name').readAsStringSync());
Object? _enc(Object? v) => v is List<int> ? {'blob': base64Encode(v)} : v;
Object? _plain(Object? v) => jsonDecode(jsonEncode(v, toEncodable: _enc));

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('a backup from 4c9b43d restores in full on a new phone', () async {
    final cloud = MemoryBackupProvider(
      id: 'supabase',
      clock: () => DateTime.utc(2026, 12, 20, 9),
    );
    for (final e in (_json('backup_4c9b43d.json')! as Map).entries) {
      await cloud.write(e.key as String, base64Decode(e.value as String));
    }

    final dir = await Directory.systemTemp.createTemp('pulse_new_phone');
    addTearDown(() => dir.delete(recursive: true));
    final keys = MemoryKeyStore();
    final live = await openEncryptedDatabase(
      keys: keys,
      directory: dir,
      background: false,
    );
    final host = DeviceRestoreHost(
      supportDir: dir,
      attachmentsDir: Directory('${dir.path}/attachments'),
      keys: keys,
      live: live,
    );
    final svc = RestoreService(
      host: host,
      analytics: NoopAnalytics(),
      adopt: (env, key, dest) async {},
    );
    final u = await svc.unlock(cloud, _phrase, source: 'cloud');
    final stats = await svc.restore(u, u.versions.first);
    expect(stats.attachments, 2);

    final db = await openEncryptedDatabase(
      keys: keys,
      directory: dir,
      background: false,
    );
    addTearDown(db.close);

    final before = (_json('raw_tables.json')! as Map).cast<String, Object?>();
    final after = _plain(await rawTables(db))! as Map<String, Object?>;
    var rows = 0;
    for (final t in before.keys) {
      final old = (before[t]! as List).cast<Map<String, Object?>>();
      final now = (after[t]! as List).cast<Map<String, Object?>>();
      expect(now.length, old.length, reason: '$t keeps every row');
      for (var i = 0; i < old.length; i++) {
        rows++;
        final cols = old[i].keys.where((k) => !_moved.contains(k));
        expect(
          {for (final k in cols) k: now[i][k]},
          {for (final k in cols) k: old[i][k]},
          reason: '$t row $i',
        );
      }
    }
    expect(rows, greaterThan(100));

    // Rows from before the rupee splits are dirhams.
    for (final g in after['split_groups']! as List) {
      expect((g as Map)['currency'], 'AED');
    }

    // Both papers open, sealed under the new phone's key.
    final files = EncryptedAttachmentStorage(keys: keys);
    for (final (t, col, text) in [
      ('document_attachments', 'file_paths', 'synthetic deed paper'),
      ('vault_entries', 'photo_paths', 'synthetic policy paper'),
    ]) {
      final first = (after[t]! as List).first as Map;
      final path = (jsonDecode(first[col] as String) as List).single as String;
      expect(utf8.decode((await files.read(path))!), text, reason: t);
      expect(
        EncryptedAttachmentStorage.isEncrypted(File(path).readAsBytesSync()),
        isTrue,
        reason: '$t is sealed on this phone',
      );
    }
  });
}

/// Files get a new place on the new phone.
const _moved = {'file_paths', 'photo_paths'};
