import 'package:flutter/foundation.dart';

import '../../capture/kv_store.dart';
import '../../data/local/database.dart';

/// Keys of the small key-value store whose values are personal: raw bank
/// texts waiting to be read, Ask Pulse chats, what Ask Pulse remembers, the
/// names and numbers of people invited to a household, and the Shortcut
/// token. They live in the encrypted database's settings, never in plain
/// preferences.
///
/// The names are the ones [SharedPrefsKvStore] is given (it adds `pulse.`),
/// so the copies earlier builds left in preferences can be found and moved.
const protectedKvKeys = <String>{
  'ingest_queue.v1',
  'ai.askHistory',
  'ai.memory',
  'family.pending_invites',
  'ingest_token',
};

/// Where a protected key lives in the database's settings table.
String protectedSettingKey(String key) => 'device.$key';

/// Keys that earlier builds also copied into the database for backups
/// (`kv.<key>`, see `backup/kv_mirror.dart`). The value now lives in the
/// database itself, so that extra copy is folded in once and then cleared.
const _mirroredBefore = <String>{'ai.memory'};

String _mirrorKey(String key) => 'kv.$key';

/// Sends [protectedKvKeys] to the encrypted database and every other key to
/// [plain] (the phone's preferences).
///
/// [database] is asked on every call, so a restored database is picked up
/// without rebuilding anything. It answers null where there is no ledger of
/// the person's own (widget tests, demo-data builds); protected keys then
/// stay in [plain], as they always did there.
///
/// A value an earlier build left in preferences is moved across the first
/// time it is read (and by [migrateProtectedKv] on start): the plain copy is
/// removed only after the database copy reads back the same.
class ProtectedKvStore implements KvStore {
  ProtectedKvStore({required this.plain, required this.database});

  final KvStore plain;
  final PulseDatabase? Function() database;

  /// Protected keys already checked for a copy in [plain] by this instance.
  final _plainChecked = <String>{};

  static bool isProtected(String key) => protectedKvKeys.contains(key);

  @override
  Future<String?> read(String key) async {
    final db = isProtected(key) ? database() : null;
    if (db == null) return plain.read(key);
    final settingKey = protectedSettingKey(key);
    if (_plainChecked.contains(key)) return db.setting(settingKey);
    String? moved;
    try {
      moved = await moveProtectedValue(plain: plain, db: db, key: key);
      _plainChecked.add(key);
    } on Object catch (e) {
      // Not moved this time: the plain copy stays and is still the value.
      debugPrint('Old copy of $key not moved yet: ${e.runtimeType}');
      return await db.setting(settingKey) ?? await plain.read(key);
    }
    // Read after the move, so a move another caller finished first is seen.
    return await db.setting(settingKey) ?? moved;
  }

  @override
  Future<void> write(String key, String value) async {
    final db = isProtected(key) ? database() : null;
    if (db == null) return plain.write(key, value);
    await db.putSetting(protectedSettingKey(key), value);
    if (!_plainChecked.contains(key)) {
      // A newer value is in the database now: an older plain copy must not
      // be moved over it later.
      await _removePlain(key);
      _plainChecked.add(key);
    }
  }

  @override
  Future<void> remove(String key) async {
    final db = isProtected(key) ? database() : null;
    if (db == null) return plain.remove(key);
    await _deleteSetting(db, protectedSettingKey(key));
    await _removePlain(key);
    _plainChecked.add(key);
  }

  Future<void> _removePlain(String key) async {
    try {
      await plain.remove(key);
    } on Object catch (e) {
      debugPrint('Old copy of $key not removed yet: ${e.runtimeType}');
    }
  }
}

Future<void> _deleteSetting(PulseDatabase db, String key) =>
    (db.delete(db.appSettings)..where((t) => t.key.equals(key))).go();

/// Moves one protected [key] from [plain] into [db] if a plain copy exists.
///
/// * Nothing in the database yet: the plain value is written, read back and
///   compared; only a match removes the plain copy. Returns the value.
/// * Already in the database: that copy is newer (only this build writes
///   it), so the plain copy is just removed. Returns null.
/// * Nothing in [plain]: returns null.
///
/// A failure leaves the plain copy where it was, so nothing is lost and the
/// move is tried again next time.
@visibleForTesting
Future<String?> moveProtectedValue({
  required KvStore plain,
  required PulseDatabase db,
  required String key,
}) async {
  final legacy = await plain.read(key);
  if (legacy == null) return null;
  final settingKey = protectedSettingKey(key);
  final stored = await db.setting(settingKey);
  if (stored != null) {
    await plain.remove(key);
    return null;
  }
  await db.putSetting(settingKey, legacy);
  if (await db.setting(settingKey) == legacy) {
    await plain.remove(key);
  } else {
    debugPrint('Kept the old copy of $key: the new one did not read back');
  }
  return legacy;
}

/// What [migrateProtectedKv] did, for tests and the bug log.
@immutable
class ProtectedKvMigration {
  const ProtectedKvMigration({
    this.moved = const {},
    this.adoptedFromMirror = const {},
    this.failed = const {},
  });

  /// Keys moved out of preferences.
  final Set<String> moved;

  /// Keys taken from the copy an earlier backup carried (`kv.<key>`).
  final Set<String> adoptedFromMirror;

  /// Keys whose move failed this time (the plain copy was kept).
  final Set<String> failed;
}

/// Runs once on every start, after the database opens and before anything
/// reads these keys: moves every protected value an earlier build kept in
/// preferences into [db], then folds in and clears the extra backup copy of
/// values that used to be mirrored.
///
/// Safe to run again: a key already moved has nothing left in preferences.
Future<ProtectedKvMigration> migrateProtectedKv({
  required KvStore plain,
  required PulseDatabase db,
}) async {
  final moved = <String>{};
  final adopted = <String>{};
  final failed = <String>{};
  for (final key in protectedKvKeys) {
    try {
      if (await plain.read(key) == null) continue;
      await moveProtectedValue(plain: plain, db: db, key: key);
      (await plain.read(key) == null ? moved : failed).add(key);
    } on Object catch (e) {
      failed.add(key);
      debugPrint('Moving $key into the database stopped: ${e.runtimeType}');
    }
  }
  for (final key in _mirroredBefore) {
    try {
      final mirror = await db.setting(_mirrorKey(key));
      if (mirror == null) continue;
      final settingKey = protectedSettingKey(key);
      if (mirror.isNotEmpty &&
          await db.setting(settingKey) == null &&
          await plain.read(key) == null) {
        // A database restored from a backup made by an earlier build: the
        // value only came back in its mirror copy.
        await db.putSetting(settingKey, mirror);
        if (await db.setting(settingKey) != mirror) continue;
        adopted.add(key);
      }
      if (await db.setting(settingKey) != null || mirror.isEmpty) {
        await _deleteSetting(db, _mirrorKey(key));
      }
    } on Object catch (e) {
      failed.add(key);
      debugPrint('Folding in the backup copy of $key stopped: $e');
    }
  }
  return ProtectedKvMigration(
    moved: moved,
    adoptedFromMirror: adopted,
    failed: failed,
  );
}
