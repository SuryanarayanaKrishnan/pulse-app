import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where the database passphrase lives. Production keeps it in the platform
/// keystore (iOS Keychain, Android Keystore); it never touches the database
/// file, preferences or logs.
abstract class DatabaseKeyStore {
  /// The existing key, or a freshly generated one stored first.
  Future<String> loadOrCreate();

  /// Makes [key] the database key from now on (after a restore swapped in a
  /// database that was created with it).
  Future<void> replace(String key);

  /// The key the database had before the last [replace], if this store
  /// still holds it.
  Future<String?> previousKey();
}

/// 256 random bits, base64url without padding (safe inside a PRAGMA literal).
String generateDatabaseKey([Random? random]) {
  final r = random ?? Random.secure();
  final bytes = List<int>.generate(32, (_) => r.nextInt(256));
  return base64Url.encode(bytes).replaceAll('=', '');
}

class SecureStorageKeyStore implements DatabaseKeyStore {
  SecureStorageKeyStore({
    FlutterSecureStorage? storage,
    this.storageKey = 'pulse.db.key.v1',
  }) : _storage =
           storage ??
           const FlutterSecureStorage(
             // Readable after the first unlock so the background Apple Pay
             // intent can reach the database; never synced to iCloud.
             iOptions: IOSOptions(
               accessibility: KeychainAccessibility.first_unlock_this_device,
             ),
           );

  final FlutterSecureStorage _storage;
  final String storageKey;
  Future<String>? _pending;

  @override
  Future<String> loadOrCreate() => _pending ??= _load();

  Future<String> _load() async {
    final existing = await _storage.read(key: storageKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final key = generateDatabaseKey();
    await _storage.write(key: storageKey, value: key);
    return key;
  }

  @override
  Future<void> replace(String key) async {
    final old = await _storage.read(key: storageKey);
    // Keep the previous key so the pre-restore safety copy stays openable.
    if (old != null && old.isNotEmpty)
      await _storage.write(key: '$storageKey.prev', value: old);
    await _storage.write(key: storageKey, value: key);
    _pending = Future.value(key);
  }

  /// The key the database had before the last restore, if any.
  @override
  Future<String?> previousKey() => _storage.read(key: '$storageKey.prev');
}

/// For tests.
class MemoryKeyStore implements DatabaseKeyStore {
  MemoryKeyStore([this._key, this._previous]);
  String? _key;
  String? _previous;
  @override
  Future<String> loadOrCreate() async => _key ??= generateDatabaseKey();
  @override
  Future<void> replace(String key) async {
    if (_key != null) _previous = _key;
    _key = key;
  }

  @override
  Future<String?> previousKey() async => _previous;
}
