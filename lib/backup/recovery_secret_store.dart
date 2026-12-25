import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/privacy/secure_storage.dart';

/// Keeps the recovery phrase that automatic backup made, so a person never
/// has to type anything to get their data back on the same phone, and can
/// read it out in Backup to move to a new one.
///
/// Where it survives deleting the app:
/// * iOS: the Keychain. Keychain items stay on the phone after the app is
///   deleted and come back when the same app (same bundle id, same signing
///   team) is installed again, which is exactly a Sideloadly re-install.
///   `this_device` keeps it out of iCloud.
/// * Android: the keystore is wiped on uninstall, so the phrase is also
///   written to one small file that Android Auto Backup is allowed to copy
///   (see `android/app/src/main/res/xml/backup_rules.xml`). Google only
///   uploads it when the backup is end-to-end encrypted with the phone's
///   screen lock, and puts it back when the app is installed again. Nothing
///   else of the app is in that backup.
abstract class RecoverySecretStore {
  Future<String?> load();
  Future<void> save(String phrase);
  Future<void> clear();
}

/// The file Android Auto Backup may copy. Must match backup_rules.xml and
/// data_extraction_rules.xml.
const androidRecoveryFileName = 'pulse_recovery_phrase';

class SecureRecoverySecretStore implements RecoverySecretStore {
  SecureRecoverySecretStore({
    FlutterSecureStorage? storage,
    Future<Directory> Function()? androidFilesDir,
    bool? android,
  }) : _storage = storage ?? pulseSecureStorage,
       _filesDir = androidFilesDir ?? getApplicationSupportDirectory,
       _android = android ?? (!kIsWeb && Platform.isAndroid);

  final FlutterSecureStorage _storage;
  final Future<Directory> Function() _filesDir;
  final bool _android;
  static const _key = 'pulse.backup.phrase.v1';

  Future<File> _file() async =>
      File(p.join((await _filesDir()).path, androidRecoveryFileName));

  /// The saved phrase, or null when this phone keeps none. Throws
  /// [SecureStorageReadError] when the keystore couldn't be read and there is
  /// no other copy, so "couldn't look" is never mistaken for "none saved".
  @override
  Future<String?> load() async {
    SecureStorageReadError? readError;
    try {
      final v = await readSecure(_storage, _key);
      if (v != null && v.trim().isNotEmpty) return v;
    } on SecureStorageReadError catch (e) {
      debugPrint('Recovery phrase not readable from the keystore yet');
      readError = e;
    }
    String? fromFile;
    if (_android) {
      try {
        final f = await _file();
        if (f.existsSync()) {
          final v = f.readAsStringSync().trim();
          if (v.isNotEmpty) fromFile = v;
        }
      } catch (e) {
        debugPrint('Recovery phrase file not readable: $e');
      }
    }
    if (fromFile == null) {
      if (readError != null) throw readError;
      return null;
    }
    if (readError == null) {
      // Back from Auto Backup after a reinstall: put it in the keystore too.
      try {
        await _storage.write(key: _key, value: fromFile);
      } catch (_) {}
    }
    return fromFile;
  }

  @override
  Future<void> save(String phrase) async {
    await _storage.write(key: _key, value: phrase);
    if (_android) {
      try {
        final f = await _file();
        await f.parent.create(recursive: true);
        await f.writeAsString(phrase, flush: true);
      } catch (e) {
        debugPrint('Recovery phrase file not written: $e');
      }
    }
  }

  @override
  Future<void> clear() async {
    try {
      await _storage.delete(key: _key);
    } catch (_) {}
    if (_android) {
      try {
        final f = await _file();
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
  }
}

class MemoryRecoverySecretStore implements RecoverySecretStore {
  MemoryRecoverySecretStore([this.phrase]);
  String? phrase;
  @override
  Future<String?> load() async => phrase;
  @override
  Future<void> save(String v) async => phrase = v;
  @override
  Future<void> clear() async => phrase = null;
}
