// Entry point compiled into the PREVIOUS tester build by
// tool/upgrade (see .github/workflows/upgrade-check.yml). Gives that build
// the data of a long-time user (synthetic), using its own key store, file
// store and preferences, then starts it for real once.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/env/env.dart';
import 'package:pulse/data/local/db_key.dart';
import 'package:pulse/data/local/encrypted_attachments.dart';
import 'package:pulse/data/local/open_native.dart';
import 'package:pulse/data/statement_password_store.dart';
import 'package:pulse/main.dart' as app;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'upgrade_fixture.g.dart';

const _dbKey =
    '0f1e2d3c4b5a69788796a5b4c3d2e1f00f1e2d3c4b5a69788796a5b4c3d2e1f0';

/// To the log (Android) and to a file the simulator script reads (iPhone,
/// where a build started without a debugger does not print to the console).
void _say(String s) {
  debugPrint('UPGRADE-SEED $s');
  try {
    File('${Directory.systemTemp.path}/upgrade-log.txt').writeAsStringSync(
      'UPGRADE-SEED $s\n',
      mode: FileMode.append,
      flush: true,
    );
  } on Object {
    // The log line is enough.
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _say('started');
  try {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('upgrade.seeded') != true) {
      final keys = SecureStorageKeyStore();
      await keys.loadOrCreate();
      await keys.replace(_dbKey);
      _say('database key saved');
      final support = await getApplicationSupportDirectory();
      await support.create(recursive: true);
      await File(p.join(support.path, 'pulse.db'))
          .writeAsBytes(base64Decode(fixtureDb), flush: true);

      // One paper kept as it was added, one sealed vault photo: the two ways
      // that build stored files.
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory(p.join(docs.path, 'attachments'));
      await dir.create(recursive: true);
      final plain = File(p.join(dir.path, 'seed-passport.jpg'));
      await plain.writeAsString('passport scan (synthetic)', flush: true);
      final tmp = File(p.join(Directory.systemTemp.path, 'vault-paper.pdf'));
      await tmp.writeAsString('vault paper (synthetic)', flush: true);
      String sealed;
      try {
        sealed = await EncryptedAttachmentStorage(keys: keys).import(tmp.path);
      } on PlatformException {
        // On Android 4c9b43d could not seal files at all; a plain one stands in.
        _say('this build cannot seal files here');
        sealed = p.join(dir.path, 'seed-vault.pdf');
        await tmp.copy(sealed);
      }
      final db = await openEncryptedDatabase(background: false);
      await db.customUpdate(
        'UPDATE document_attachments SET file_paths = ? WHERE id = ?',
        variables: [
          Variable.withString(jsonEncode([plain.path])),
          const Variable('seed-passport'),
        ],
      );
      await db.customUpdate(
        'UPDATE vault_entries SET photo_paths = ? WHERE id = ?',
        variables: [
          Variable.withString(jsonEncode([sealed])),
          const Variable('seed-v1'),
        ],
      );
      await db.close();

      _say('records and files saved');
      final kv = SharedPrefsKvStore();
      for (final e in fixtureKv.entries) {
        await kv.write(e.key, e.value);
      }
      for (final k in ['onboarded', 'signed_in', 'connected']) {
        await kv.write('session.$k', '1');
      }
      await kv.write('session.demo', '0');
      await kv.write('ingest_token', 'upgrade-token');
      await kv.write('start.choice', 'fresh');

      await SecureStatementPasswordStore().save('upgrade-test', 'kept-1234');
      const FlutterSecureStorage store = FlutterSecureStorage(
        iOptions: IOSOptions(
          accessibility: KeychainAccessibility.first_unlock_this_device,
        ),
      );
      await store.write(key: 'pulse.household.key.v1', value: 'household-key');

      // A made-up sign-in session that never expires, saved where that build
      // kept it. Not a real token.
      String b64(Object o) =>
          base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
      const exp = 4102444800;
      final user = {
        'id': '00000000-0000-4000-8000-000000000001',
        'aud': 'authenticated',
        'email': 'upgrade-test@example.com',
        'app_metadata': <String, Object?>{},
        'user_metadata': <String, Object?>{},
        'created_at': '2026-12-01T00:00:00Z',
      };
      await prefs.setString(
        'sb-${Uri.parse(Env.supabaseUrl).host.split('.').first}-auth-token',
        jsonEncode({
          'access_token':
              '${b64({'alg': 'HS256', 'typ': 'JWT'})}.${b64({'exp': exp, 'sub': user['id']})}.c3ludGhldGlj',
          'token_type': 'bearer',
          'expires_in': 3600,
          'expires_at': exp,
          'refresh_token': 'synthetic-refresh',
          'user': user,
        }),
      );
      await prefs.setBool('upgrade.seeded', true);
    }
    _say('starting the app');
    await app.main();
    _say('app started');
    await Future<void>.delayed(const Duration(seconds: 12));
    // What the previous build itself makes of the sign-in, for comparison.
    _say(
      'signed in as '
      '${Supabase.instance.client.auth.currentSession?.user.email}',
    );
    _say('DONE');
  } catch (e, s) {
    _say('FAILED $e\n$s');
  }
}
