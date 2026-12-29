import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'secure_storage.dart';

/// Where the sign-in session lives now: the Keychain (this device only) or
/// the Android Keystore, through [pulseSecureStorage].
const secureSessionKey = 'pulse.auth.session.v1';

/// A preference (holding no secret) that says this install has used the
/// secure session store, so a session found in the Keychain without it is a
/// leftover from before the app was deleted.
const sessionStoreMarkerKey = 'pulse.auth.secure_session_store';

/// Prefix for the short-lived sign-in code verifier (email link sign-in).
const securePkcePrefix = 'pulse.auth.pkce.';

/// The preferences key supabase_flutter used by default for the session
/// (`Supabase.initialize` in supabase_flutter 2.x:
/// `"sb-${Uri.parse(url).host.split(".").first}-auth-token"`).
String legacySessionPrefsKey(String supabaseUrl) =>
    'sb-${Uri.parse(supabaseUrl).host.split('.').first}-auth-token';

/// The preferences key the default code-verifier storage used
/// (gotrue `'${Constants.defaultStorageKey}-code-verifier'`).
const legacyPkcePrefsKey = 'supabase.auth.token-code-verifier';

/// Keeps the sign-in session in the phone's secure storage instead of plain
/// preferences, and moves a session saved by an earlier build across once,
/// so people who update stay signed in.
///
/// Every isolate (the app, the background mail read, the daily backup) makes
/// its own instance over the same secure storage, so they all see the
/// session the app saved.
class SecureSessionStorage extends LocalStorage {
  SecureSessionStorage({
    required String supabaseUrl,
    this.storage = pulseSecureStorage,
    Future<SharedPreferences> Function()? prefs,
  }) : _legacyKey = legacySessionPrefsKey(supabaseUrl),
       _prefs = prefs ?? SharedPreferences.getInstance;

  final String _legacyKey;
  final FlutterSecureStorage storage;
  final Future<SharedPreferences> Function() _prefs;

  Future<void>? _ready;
  String? _session;

  /// Reads the saved session once and moves an older one out of
  /// preferences. Throws [SecureStorageReadError] when secure storage can't
  /// be read; nothing is deleted then, and calling again retries.
  @override
  Future<void> initialize() {
    final ready = _ready ??= _load();
    return ready.catchError((Object e, StackTrace s) {
      if (identical(_ready, ready)) _ready = null;
      Error.throwWithStackTrace(e, s);
    });
  }

  Future<void> _load() async {
    var stored = await readSecure(storage, secureSessionKey);
    final prefs = await _prefs();
    final legacy = prefs.getString(_legacyKey);
    final hasLegacy = legacy != null && legacy.isNotEmpty;
    if (stored != null &&
        !hasLegacy &&
        prefs.get(sessionStoreMarkerKey) == null) {
      // Keychain items outlive deleting the app on iOS, preferences don't. A
      // fresh install starts signed out, as it always has.
      await storage.delete(key: secureSessionKey);
      stored = null;
    }
    if (!hasLegacy) {
      _session = stored;
    } else if (stored != null && stored.isNotEmpty) {
      // Both exist: secure storage only ever holds what this build saved,
      // which is newer than what an earlier build left behind.
      _session = stored;
      await prefs.remove(_legacyKey);
    } else {
      _session = legacy;
      try {
        await storage.write(key: secureSessionKey, value: legacy);
        // Only forget the old copy once the new one reads back the same.
        if (await readSecure(storage, secureSessionKey) == legacy) {
          await prefs.remove(_legacyKey);
        }
      } on Object catch (e) {
        // Still signed in for this run from the copy in memory; the move is
        // tried again next start because the old copy was kept.
        debugPrint(
          'Sign-in session kept where it was for now: ${e.runtimeType}',
        );
      }
    }
    await _mark(prefs);
  }

  Future<void> _mark([SharedPreferences? p]) async {
    try {
      final prefs = p ?? await _prefs();
      if (prefs.get(sessionStoreMarkerKey) == null) {
        await prefs.setString(sessionStoreMarkerKey, '1');
      }
    } on Object {
      // Written again on the next save.
    }
  }

  Future<void> _ensureReady() => initialize();

  @override
  Future<bool> hasAccessToken() async {
    await _ensureReady();
    return _session != null && _session!.isNotEmpty;
  }

  @override
  Future<String?> accessToken() async {
    await _ensureReady();
    return _session;
  }

  @override
  Future<void> persistSession(String persistSessionString) async {
    await storage.write(key: secureSessionKey, value: persistSessionString);
    _session = persistSessionString;
    await _mark();
  }

  @override
  Future<void> removePersistedSession() async {
    _session = null;
    await storage.delete(key: secureSessionKey);
    // Belt and braces: a copy an earlier build left must not outlive a
    // sign-out either.
    try {
      final prefs = await _prefs();
      await prefs.remove(_legacyKey);
    } on Object {
      // Preferences unavailable: nothing more to clear.
    }
  }
}

/// Keeps the sign-in code verifier (needed between asking for an email link
/// and opening it) in secure storage too. One left in preferences by an
/// earlier build is moved across when it is first asked for.
class SecurePkceStorage extends GotrueAsyncStorage {
  SecurePkceStorage({
    this.storage = pulseSecureStorage,
    Future<SharedPreferences> Function()? prefs,
  }) : _prefs = prefs ?? SharedPreferences.getInstance;

  final FlutterSecureStorage storage;
  final Future<SharedPreferences> Function() _prefs;

  static String _secureKey(String key) => '$securePkcePrefix$key';

  @override
  Future<String?> getItem({required String key}) async {
    final stored = await readSecure(storage, _secureKey(key));
    if (stored != null) return stored;
    final prefs = await _prefs();
    final legacy = prefs.getString(key);
    if (legacy == null) return null;
    await storage.write(key: _secureKey(key), value: legacy);
    await prefs.remove(key);
    return legacy;
  }

  @override
  Future<void> setItem({required String key, required String value}) =>
      storage.write(key: _secureKey(key), value: value);

  @override
  Future<void> removeItem({required String key}) async {
    await storage.delete(key: _secureKey(key));
    final prefs = await _prefs();
    await prefs.remove(key);
  }
}

bool _supabaseStarted = false;

/// Starts Supabase with the session and code verifier in secure storage.
///
/// Used by the app and by both background tasks, so they all read the same
/// session. Safe to call again: after the first success it does nothing.
/// Throws [SecureStorageReadError] before Supabase is touched when the saved
/// session can't be read, so a later call can try again cleanly.
Future<void> startSupabase({
  required String url,
  required String publishableKey,
  SecureSessionStorage? sessionStorage,
  GotrueAsyncStorage? pkceStorage,
}) async {
  if (_supabaseStarted) return;
  final session = sessionStorage ?? SecureSessionStorage(supabaseUrl: url);
  await session.initialize();
  await Supabase.initialize(
    url: url,
    publishableKey: publishableKey,
    authOptions: FlutterAuthClientOptions(
      localStorage: session,
      pkceAsyncStorage: pkceStorage ?? SecurePkceStorage(),
    ),
  );
  _supabaseStarted = true;
}

/// For tests that start Supabase more than once.
@visibleForTesting
void resetSupabaseStartedForTest() => _supabaseStarted = false;
