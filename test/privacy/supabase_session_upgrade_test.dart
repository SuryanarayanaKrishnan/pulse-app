import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/privacy/secure_session_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'secure_storage_fakes.dart';

/// Runs the real supabase_flutter: first as build 4c9b43d set it up (library
/// defaults), then as this build does, over the same phone storage.
const _url = 'https://synthproj.supabase.co';
const _key = 'synthetic-publishable-key';

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 50));

Future<bool> _prefsHold(String needle) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  return prefs.getKeys().any((k) => '${prefs.get(k)}'.contains(needle));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an install signed in on the old build stays signed in, and the '
      'session ends up only in secure storage', () async {
    final secure = PlacedSecureStorage()..install();
    SharedPreferences.setMockInitialValues({});

    // 1. The old build: library defaults keep the session in preferences.
    await Supabase.initialize(url: _url, publishableKey: _key);
    final oldSession = syntheticSessionJson(refreshToken: 'synthetic-r-old');
    await Supabase.instance.client.auth.recoverSession(oldSession);
    await _settle();
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString(legacySessionPrefsKey(_url)),
      isNotNull,
      reason: 'the old build saved the session under this key',
    );
    expect(await _prefsHold('synthetic-r-old'), isTrue);
    await Supabase.instance.dispose();

    // 2. This build starts over the same storage.
    resetSupabaseStartedForTest();
    await startSupabase(url: _url, publishableKey: _key);
    await _settle();
    final auth = Supabase.instance.client.auth;
    expect(auth.currentSession?.refreshToken, 'synthetic-r-old');
    expect(await _prefsHold('synthetic-r-old'), isFalse);
    expect(prefs.containsKey(legacySessionPrefsKey(_url)), isFalse);
    expect(
      jsonDecode(secure.everything[secureSessionKey]!)['refresh_token'],
      'synthetic-r-old',
    );

    // 3. A new session (sign-in or refresh) is saved securely too.
    await auth.recoverSession(
      syntheticSessionJson(refreshToken: 'synthetic-r-new').replaceAll(
        '00000000-0000-0000-0000-000000000001',
        '00000000-0000-0000-0000-000000000002',
      ),
    );
    await _settle();
    expect(
      jsonDecode(secure.everything[secureSessionKey]!)['refresh_token'],
      'synthetic-r-new',
    );
    expect(await _prefsHold('synthetic-r-new'), isFalse);
    expect(await _prefsHold('synthetic-r-old'), isFalse);

    // Starting again (a sign-out restarts main) does nothing twice.
    await startSupabase(url: _url, publishableKey: _key);
    await Supabase.instance.dispose();
    resetSupabaseStartedForTest();
  });
}
