import 'package:flutter/foundation.dart' show debugPrint;

import '../capture/kv_store.dart';
import 'backup_controller.dart';
import 'backup_crypto.dart' show WrongPassphrase;
import 'backup_engine.dart';
import 'backup_keystore.dart';
import 'backup_provider.dart';
import 'backup_state.dart';
import 'recovery_phrase.dart';
import 'recovery_secret_store.dart';
import 'restore_service.dart';

/// What [AutoBackup] did.
enum AutoBackupResult {
  /// No cloud in this build (demo, or Supabase not configured).
  unavailable,

  /// Not signed in: nothing to back up to yet.
  signedOut,

  /// The person turned backup off; it stays off.
  optedOut,

  /// Backups were already running.
  alreadyOn,

  /// First time for this account: backup was switched on with a new
  /// recovery phrase kept on this phone.
  turnedOn,

  /// This phone was empty and the account's latest backup was put back
  /// without typing anything.
  restored,

  /// The account has a backup but this phone holds no key for it (a new
  /// phone, or Android after an uninstall with no Google backup yet): the
  /// person has to enter the recovery phrase.
  needsSecret,

  /// The account has a backup and this phone already has its own data:
  /// nothing is touched automatically (Backup lets the person choose).
  leftAlone,

  /// Something failed (offline...). Nothing on the phone was changed.
  failed,
}

class AutoBackupOutcome {
  const AutoBackupOutcome(this.result, {this.backupTime, this.error});
  final AutoBackupResult result;

  /// When the restored snapshot was made ([AutoBackupResult.restored]), or
  /// when the newest one in the cloud was uploaded ([AutoBackupResult.needsSecret]).
  final DateTime? backupTime;
  final Object? error;

  @override
  String toString() => 'AutoBackupOutcome($result, $backupTime)';
}

/// Makes backup something nobody has to set up, and restore something nobody
/// has to ask for.
///
/// An app cannot run code when it is deleted, so "save the data on delete"
/// is impossible on both iOS and Android. What works is the opposite: back up
/// continuously while the app is used (see [BackupScheduler]), so the cloud
/// always holds the data up to the last change, and bring it back the moment
/// the person signs in on a fresh install.
///
/// * [ensureOn]: whenever a signed-in person opens the app. Turns encrypted
///   cloud backup on with a generated recovery phrase when the account has no
///   backup yet. Never restores, never overwrites.
/// * [afterSignIn]: right after signing in. Same as [ensureOn], and if this
///   phone is empty while the account has a backup, restores the newest one
///   with the key this phone still holds (iOS Keychain survives deleting the
///   app; Android gets the phrase back from Auto Backup).
class AutoBackup {
  AutoBackup({
    required this.cloud,
    required this.kv,
    required this.keys,
    required this.secrets,
    required this.backup,
    required this.hasLocalData,
    this.restore,
  });

  final BackupProvider? cloud;
  final KvStore kv;

  /// The backup data key (iOS Keychain / Android keystore).
  final BackupKeyStore keys;
  final RecoverySecretStore secrets;

  /// The live backup service (for the database open right now).
  final BackupService backup;
  final Future<bool> Function() hasLocalData;

  /// Needed for [afterSignIn] only.
  final RestoreService? restore;

  Future<AutoBackupOutcome> ensureOn() => _run(allowRestore: false);
  Future<AutoBackupOutcome> afterSignIn() => _run(allowRestore: true);

  Future<AutoBackupOutcome> _run({required bool allowRestore}) async {
    final c = cloud;
    if (c == null) return const AutoBackupOutcome(AutoBackupResult.unavailable);
    try {
      await c.ensureReady();
    } on BackupProviderUnavailable {
      return const AutoBackupOutcome(AutoBackupResult.signedOut);
    }
    // The service reads its saved state asynchronously; make sure it has.
    await backup.load();
    if (backup.state.enabled) {
      return const AutoBackupOutcome(AutoBackupResult.alreadyOn);
    }
    if (await kv.read(BackupService.optedOutKey) == '1') {
      return const AutoBackupOutcome(AutoBackupResult.optedOut);
    }
    try {
      final env = await BackupEngine.readEnvelope(c);
      if (env == null) {
        // The account has never been backed up: start now.
        // A phrase that can't be read just now is not replaced: this step
        // fails and runs again later instead.
        final phrase =
            await _validStoredPhrase(strict: true) ??
            RecoveryPhrase.generate().join(' ');
        await backup.enable(
          secret: phrase,
          secretKind: 'phrase',
          destination: BackupDestination.cloud,
        );
        await secrets.save(phrase);
        // Backups are small (only changed chunks go up), and a sideloaded
        // phone may be on mobile data for days: do not wait for Wi-Fi.
        await backup.setWifiOnly(false);
        return const AutoBackupOutcome(AutoBackupResult.turnedOn);
      }
      // The account already has a backup.
      if (await hasLocalData()) {
        return const AutoBackupOutcome(AutoBackupResult.leftAlone);
      }
      if (!allowRestore || restore == null) {
        return const AutoBackupOutcome(AutoBackupResult.leftAlone);
      }
      final r = restore!;
      UnlockedBackup? open;
      final dk = await _safe(keys.load);
      if (dk != null) {
        open = await r.unlockWithDataKey(c, dk, source: 'cloud');
      }
      final phrase = await _validStoredPhrase();
      if (open == null && phrase != null) {
        try {
          open = await r.unlock(c, phrase, source: 'cloud');
        } on WrongPassphrase {
          open = null;
        }
      }
      if (open == null) {
        return AutoBackupOutcome(
          AutoBackupResult.needsSecret,
          backupTime: await _newestUpload(c),
        );
      }
      final v = open.versions.first;
      await r.restore(open, v);
      // A phrase that opened it is worth keeping for the next reinstall.
      if (phrase != null) await secrets.save(phrase);
      return AutoBackupOutcome(
        AutoBackupResult.restored,
        backupTime: v.manifest.createdAt,
      );
    } on Object catch (e) {
      debugPrint('Automatic backup step failed: $e');
      return AutoBackupOutcome(AutoBackupResult.failed, error: e);
    }
  }

  /// With [strict], a phrase store that can't be read throws instead of
  /// looking empty.
  Future<String?> _validStoredPhrase({bool strict = false}) async {
    final p = strict ? await secrets.load() : await _safe(secrets.load);
    return p != null && RecoveryPhrase.isValid(p)
        ? RecoveryPhrase.normalize(p)
        : null;
  }

  static Future<T?> _safe<T>(Future<T?> Function() f) async {
    try {
      return await f();
    } on Object catch (e) {
      debugPrint('Key store read failed: $e');
      return null;
    }
  }

  /// Upload time of the newest snapshot (readable without the key).
  static Future<DateTime?> _newestUpload(BackupProvider c) async {
    try {
      final all = await c.list(manifestPrefix);
      DateTime? best;
      for (final o in all) {
        final t = o.modified;
        if (t != null && (best == null || t.isAfter(best))) best = t;
      }
      return best;
    } on Object {
      return null;
    }
  }
}
