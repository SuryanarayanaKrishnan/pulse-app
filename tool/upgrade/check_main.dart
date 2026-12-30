// Entry point of the NEW build for .github/workflows/upgrade-check.yml. Starts the
// real app on top of what the previous build left on the phone, waits, then
// looks at the phone's own storage: every record, file, password and the
// sign-in must still be there. Prints one line per check.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/engine/wealth_readers.dart';
import 'package:pulse/core/env/env.dart';
import 'package:pulse/core/privacy/secure_session_storage.dart';
import 'package:pulse/core/privacy/secure_storage.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/db_key.dart';
import 'package:pulse/data/local/encrypted_attachments.dart';
import 'package:pulse/data/local/open_native.dart';
import 'package:pulse/data/statement_password_store.dart';
import 'package:pulse/main.dart' as app;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'upgrade_fixture.g.dart';

var _failed = 0;

/// To the log (Android) and to a file the simulator script reads (iPhone,
/// where a build started without a debugger does not print to the console).
void _say(String s) {
  debugPrint('UPGRADE-CHECK $s');
  try {
    File('${Directory.systemTemp.path}/upgrade-log.txt').writeAsStringSync(
      'UPGRADE-CHECK $s\n',
      mode: FileMode.append,
      flush: true,
    );
  } on Object {
    // The log line is enough.
  }
}

void _check(String what, bool ok, [String detail = '']) {
  if (!ok) _failed++;
  _say(
    '${ok ? 'PASS' : 'FAIL'} $what${ok || detail.isEmpty ? '' : ': $detail'}',
  );
}

/// Written by the app itself while it runs: prices, today's snapshot,
/// settings and the card catalogue of this build.
const _living = {
  'app_settings',
  'price_cache',
  'net_worth_snapshots',
  'catalog_cards',
  'valuation_snapshots',
};

/// Changed on purpose by the update: files move into sealed storage.
const _moved = {'file_paths', 'photo_paths'};

Object? _enc(Object? v) => v is List<int> ? {'blob': base64Encode(v)} : v;

Future<void> _records(PulseDatabase db) async {
  final want = (jsonDecode(utf8.decode(base64Decode(fixtureRows))) as Map)
      .cast<String, Object?>();
  var rows = 0;
  for (final t in want.keys) {
    final old = (want[t]! as List).cast<Map<String, Object?>>();
    if (_living.contains(t) || old.isEmpty) continue;
    final now = [
      for (final r in await db.customSelect('SELECT * FROM "$t"').get())
        jsonDecode(jsonEncode(r.data, toEncodable: _enc)) as Map,
    ];
    final bad = <String>[];
    for (final o in old) {
      rows++;
      final cols = o.keys.where((k) => !_moved.contains(k));
      if (!now.any(
        (n) => cols.every((c) => jsonEncode(n[c]) == jsonEncode(o[c])),
      )) {
        // Say which columns differ from the row with the same id, if any.
        final same = now.where(
          (n) => n['id'] == o['id'] && n['name'] == o['name'],
        );
        bad.add(
          same.isEmpty
              ? '${o['id']} missing'
              : '${o['id']} changed ${cols.where((c) => jsonEncode(same.first[c]) != jsonEncode(o[c])).toList()}',
        );
      }
    }
    _check('$t (${old.length} rows)', bad.isEmpty, bad.join('; '));
  }
  _say('compared $rows rows');
}

Future<void> _file(
  PulseDatabase db,
  EncryptedAttachmentStorage files,
  String table,
  String column,
  String id,
  String text,
) async {
  final row = await db
      .customSelect('SELECT $column AS f FROM $table WHERE id = \'$id\'')
      .getSingle();
  final paths = (jsonDecode(row.read<String>('f')) as List).cast<String>();
  final bytes = paths.isEmpty ? null : await files.read(paths.single);
  _check('$table file opens', bytes != null && utf8.decode(bytes) == text);
  // Asked the way the app asks: an iPhone moves the app's folder on every
  // install, so a saved path can name the folder the last build had.
  final onDisk = paths.isEmpty ? null : await files.locate(paths.single);
  final sealed =
      onDisk != null &&
      EncryptedAttachmentStorage.isEncrypted(onDisk.readAsBytesSync());
  _check('$table file is sealed on disk', sealed);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _say('started');
  try {
    final prefs = await SharedPreferences.getInstance();
    _check(
      'the previous build seeded this phone',
      prefs.getBool('upgrade.seeded') == true,
    );
    final support = await getApplicationSupportDirectory();
    _check(
      'the database file is there',
      File(p.join(support.path, 'pulse.db')).existsSync(),
    );
    await app.main();
    await Future<void>.delayed(const Duration(seconds: 20));

    _check('wealth mail readers are off in this build', !kWealthReadersOn);
    final keys = SecureStorageKeyStore();
    final db = await openEncryptedDatabase(background: false);
    await _records(db);
    final files = EncryptedAttachmentStorage(keys: keys);
    await _file(
      db,
      files,
      'document_attachments',
      'file_paths',
      'seed-passport',
      'passport scan (synthetic)',
    );
    await _file(
      db,
      files,
      'vault_entries',
      'photo_paths',
      'seed-v1',
      'vault paper (synthetic)',
    );
    // Kept in preferences before, in the encrypted database since #747.
    final token =
        await db.setting('device.ingest_token') ??
        await SharedPrefsKvStore().read('ingest_token');
    _check('Shortcut token kept', token == 'upgrade-token', '$token');
    await db.close();

    _check(
      'statement password kept',
      await SecureStatementPasswordStore().read('upgrade-test') == 'kept-1234',
    );
    _check(
      'household key kept',
      await pulseSecureStorage.read(key: 'pulse.household.key.v1') ==
          'household-key',
    );
    final kv = SharedPrefsKvStore();
    for (final e in fixtureKv.entries) {
      if (e.key == 'upsell.dismissed') continue;
      _check(
        'preference ${e.key}',
        await kv.read(e.key) == e.value,
        '${await kv.read(e.key)}',
      );
    }
    _check('no setup again', await kv.read('session.onboarded') == '1');
    _check(
      'still signed in',
      Supabase.instance.client.auth.currentSession?.user.email ==
          'upgrade-test@example.com',
    );
    _check(
      'sign-in moved to secure storage',
      (await pulseSecureStorage.read(key: secureSessionKey) ?? '').contains(
        'synthetic-refresh',
      ),
    );
    _check(
      'no copy of the sign-in left in preferences',
      prefs.getString(legacySessionPrefsKey(Env.supabaseUrl)) == null,
    );
  } catch (e, s) {
    _failed++;
    _say('FAIL stopped: $e\n$s');
  }
  _say(_failed == 0 ? 'RESULT PASS' : 'RESULT FAIL ($_failed)');
}
