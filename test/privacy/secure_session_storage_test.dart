import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/privacy/secure_session_storage.dart';
import 'package:pulse/core/privacy/secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'secure_storage_fakes.dart';

const _url = 'https://synthproj.supabase.co';
const _legacyKey = 'sb-synthproj-auth-token';

/// True when any preference value holds [needle] (a token or session).
Future<bool> _prefsHold(String needle) async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getKeys().any(
    (k) => '${prefs.get(k)}'.contains(needle) || k.contains(needle),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PlacedSecureStorage secure;

  setUp(() {
    secure = PlacedSecureStorage()..install();
    SharedPreferences.setMockInitialValues({});
  });

  test('the old preferences key matches what supabase_flutter used', () {
    expect(legacySessionPrefsKey(_url), _legacyKey);
  });

  group('sign-in session', () {
    test('a new sign-in is saved in secure storage only', () async {
      final store = SecureSessionStorage(supabaseUrl: _url);
      await store.initialize();
      expect(await store.hasAccessToken(), isFalse);

      final session = syntheticSessionJson(refreshToken: 'synthetic-r-new');
      await store.persistSession(session);

      expect(secure.everything[secureSessionKey], session);
      expect(await _prefsHold('synthetic-r-new'), isFalse);
      expect(await store.accessToken(), session);
    });

    test('an update from an earlier build stays signed in', () async {
      final session = syntheticSessionJson(refreshToken: 'synthetic-r-old');
      SharedPreferences.setMockInitialValues({
        _legacyKey: session,
        'unrelated.pref': 'kept',
      });
      final store = SecureSessionStorage(supabaseUrl: _url);
      await store.initialize();

      expect(await store.hasAccessToken(), isTrue);
      expect(await store.accessToken(), session);
      expect(secure.everything[secureSessionKey], session);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(_legacyKey), isFalse);
      expect(await _prefsHold('synthetic-r-old'), isFalse);
      expect(prefs.getString('unrelated.pref'), 'kept');

      // The next start finds it straight away.
      final again = SecureSessionStorage(supabaseUrl: _url);
      expect(await again.accessToken(), session);
    });

    test('a newer secure copy wins over an old preferences copy', () async {
      final newer = syntheticSessionJson(refreshToken: 'synthetic-r-2');
      await pulseSecureStorage.write(key: secureSessionKey, value: newer);
      SharedPreferences.setMockInitialValues({
        _legacyKey: syntheticSessionJson(refreshToken: 'synthetic-r-1'),
      });
      final store = SecureSessionStorage(supabaseUrl: _url);
      expect(await store.accessToken(), newer);
      expect(await _prefsHold('synthetic-r-1'), isFalse);
    });

    test('a background task reads the session the app saved', () async {
      final session = syntheticSessionJson(refreshToken: 'synthetic-r-bg');
      await SecureSessionStorage(supabaseUrl: _url).persistSession(session);

      // A separate isolate builds its own instance over the same storage.
      final background = SecureSessionStorage(supabaseUrl: _url);
      await background.initialize();
      expect(await background.hasAccessToken(), isTrue);
      expect(await background.accessToken(), session);
    });

    test('a reinstall starts signed out, as before', () async {
      // Keychain items survive deleting the app on iOS; preferences don't.
      await pulseSecureStorage.write(
        key: secureSessionKey,
        value: syntheticSessionJson(refreshToken: 'synthetic-r-leftover'),
      );
      final store = SecureSessionStorage(supabaseUrl: _url);
      expect(await store.hasAccessToken(), isFalse);
      expect(secure.everything.containsKey(secureSessionKey), isFalse);

      // Signing in after that is kept across restarts.
      final session = syntheticSessionJson(refreshToken: 'synthetic-r-again');
      await store.persistSession(session);
      final restart = SecureSessionStorage(supabaseUrl: _url);
      expect(await restart.accessToken(), session);
    });

    test('an unreadable keystore deletes nothing and can be retried', () async {
      final session = syntheticSessionJson(refreshToken: 'synthetic-r-kept');
      SharedPreferences.setMockInitialValues({_legacyKey: session});
      secure.failReads = true;
      final store = SecureSessionStorage(supabaseUrl: _url);

      await expectLater(
        store.initialize(),
        throwsA(isA<SecureStorageReadError>()),
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(_legacyKey), session, reason: 'not deleted');
      expect(secure.writes, 0);

      secure.failReads = false;
      await store.initialize();
      expect(await store.accessToken(), session);
      expect(prefs.containsKey(_legacyKey), isFalse);
    });

    test('if the move fails the old copy is kept for next time', () async {
      final session = syntheticSessionJson(refreshToken: 'synthetic-r-wf');
      SharedPreferences.setMockInitialValues({_legacyKey: session});
      secure.failWrites = true;
      final store = SecureSessionStorage(supabaseUrl: _url);
      await store.initialize();

      expect(await store.accessToken(), session, reason: 'still signed in');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(_legacyKey), session);
    });

    test('signing out clears the session everywhere', () async {
      final store = SecureSessionStorage(supabaseUrl: _url);
      await store.persistSession(syntheticSessionJson());
      SharedPreferences.setMockInitialValues({_legacyKey: 'stale'});

      await store.removePersistedSession();

      expect(await store.hasAccessToken(), isFalse);
      expect(secure.everything.containsKey(secureSessionKey), isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(_legacyKey), isFalse);
    });

    test('kept under a key "Reset everything" clears', () {
      expect(secureSessionKey, startsWith('pulse.'));
      expect(secureSessionKey, isNot(startsWith('pulse.backup.')));
      expect(secureSessionKey, isNot(startsWith('pulse.db.key')));
      expect(securePkcePrefix, startsWith('pulse.auth.'));
    });
  });

  group('sign-in code verifier', () {
    test('is written to secure storage, not preferences', () async {
      final pkce = SecurePkceStorage();
      await pkce.setItem(key: legacyPkcePrefsKey, value: 'synthetic-verifier');

      expect(
        secure.everything['$securePkcePrefix$legacyPkcePrefsKey'],
        'synthetic-verifier',
      );
      expect(await _prefsHold('synthetic-verifier'), isFalse);
      expect(await pkce.getItem(key: legacyPkcePrefsKey), 'synthetic-verifier');

      await pkce.removeItem(key: legacyPkcePrefsKey);
      expect(await pkce.getItem(key: legacyPkcePrefsKey), isNull);
    });

    test('one left by an earlier build mid sign-in is moved', () async {
      SharedPreferences.setMockInitialValues({
        legacyPkcePrefsKey: 'synthetic-old-verifier',
      });
      final pkce = SecurePkceStorage();
      expect(
        await pkce.getItem(key: legacyPkcePrefsKey),
        'synthetic-old-verifier',
      );
      expect(await _prefsHold('synthetic-old-verifier'), isFalse);
      expect(
        secure.everything['$securePkcePrefix$legacyPkcePrefsKey'],
        'synthetic-old-verifier',
      );
    });
  });

  test('the app and both background tasks start Supabase the same way', () {
    // Every start goes through startSupabase, which hands Supabase the
    // secure session and verifier storage; a bare Supabase.initialize would
    // fall back to plain preferences.
    final starters = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final src = f.readAsStringSync();
      if (src.contains('Supabase.initialize(') &&
          !f.path.endsWith('core/privacy/secure_session_storage.dart')) {
        starters.add(f.path);
      }
      if (src.contains('startSupabase(')) starters.add('uses:${f.path}');
    }
    expect(
      starters.where((s) => !s.startsWith('uses:')),
      isEmpty,
      reason: 'no direct Supabase.initialize outside startSupabase',
    );
    for (final file in [
      'lib/main.dart',
      'lib/data/mail_background.dart',
      'lib/backup/background.dart',
    ]) {
      expect(starters, contains('uses:$file'));
    }
  });
}
