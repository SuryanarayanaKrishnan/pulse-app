import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// One keychain/keystore configuration for everything Pulse keeps secret on
/// this phone: the database key, backup keys, the household key, statement
/// passwords and the sign-in session.
///
/// iOS: readable after the first unlock since the phone started, so the
/// Wallet intent and the background mail read and backup still run while the
/// phone is locked, and `this_device`, so nothing goes to iCloud Keychain or
/// to a new phone through a backup.
const pulseIOSOptions = IOSOptions(
  accessibility: KeychainAccessibility.first_unlock_this_device,
);

/// Android: the package's standard AES-GCM storage with an RSA-wrapped key,
/// as before, but a value that can't be decrypted is reported, not deleted.
/// A read that fails once (for example while the keystore is busy) must never
/// cost the database key: without it the ledger could not be opened again.
///
/// Only `resetOnError` differs from the options used until now. It decides
/// what happens after an error and has no part in where or how values are
/// stored, so everything written earlier stays readable (see
/// test/privacy/secure_storage_test.dart).
const pulseAndroidOptions = AndroidOptions(resetOnError: false);

/// The shared secure storage. Every store uses this one so they all agree.
const pulseSecureStorage = FlutterSecureStorage(
  iOptions: pulseIOSOptions,
  aOptions: pulseAndroidOptions,
);

/// The phone's secure storage could not be read just now. Nothing was
/// deleted; trying again (after unlocking the phone) usually works.
class SecureStorageReadError implements Exception {
  const SecureStorageReadError(this.key, this.cause);

  /// Which item was being read (never its value).
  final String key;
  final Object cause;

  @override
  String toString() =>
      "This phone's secure storage could not be read just now. Nothing was "
      'deleted. Unlock the phone, then try again.';
}

/// Reads [key], turning a platform failure into [SecureStorageReadError] so
/// callers can tell "not there" (null) from "couldn't look" (an error) and
/// never treat a failed read as a missing value.
Future<String?> readSecure(FlutterSecureStorage storage, String key) async {
  try {
    return await storage.read(key: key);
  } on PlatformException catch (e) {
    throw SecureStorageReadError(key, e);
  }
}
