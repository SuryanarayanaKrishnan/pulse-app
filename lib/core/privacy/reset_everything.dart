import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../backup/recovery_secret_store.dart';
import '../../capture/inbox_files.dart';
import '../../data/home_widget_sync.dart';
import '../../data/local/database.dart';
import '../../data/local/protected_files.dart';
import '../../data/local/statement_service.dart' show lockedStatementsFolder;
import '../../data/widget_snapshot.dart';
import '../../features/auth/session.dart';
import '../logos/merchant_logos.dart' show merchantLogosFolder;
import '../widgets/disclosure.dart';
import 'secure_storage.dart';

/// Set by `main.dart`: starts the app again from scratch (reopens storage,
/// rebuilds every provider) so nothing from the old session survives in memory.
Future<void> Function()? appRestartHook;

/// Set by `main.dart`: puts a plain "Erasing" screen in place of the app, so
/// nothing reads the database while it is closed and its files removed.
Future<void> Function()? appQuiesceHook;

/// Secure-storage items that hold the database passphrase. Without it the
/// database file could never be opened again, so it is only removed once the
/// file itself is gone.
bool isDatabaseKey(String key) => key.startsWith('pulse.db.key');

/// Deletes every row of every table, then re-seeds nothing: the next start
/// puts the default categories and the bundled card catalog back.
Future<void> wipeLedger(PulseDatabase db) async {
  await db.customStatement('PRAGMA foreign_keys = OFF');
  try {
    await db.transaction(() async {
      for (final t in db.allTables) {
        await db.delete(t).go();
      }
    });
  } finally {
    await db.customStatement('PRAGMA foreign_keys = ON');
  }
}

/// Deletes every item in [storage] (the one configuration every Pulse store
/// writes with, see [pulseSecureStorage]) except those [keep] names. Returns
/// the keys that should have gone but are still there.
Future<List<String>> wipeSecureStorage(
  FlutterSecureStorage storage, {
  bool Function(String key)? keep,
}) async {
  final all = await storage.readAll();
  for (final k in all.keys) {
    if (keep != null && keep(k)) continue;
    await storage.delete(key: k);
  }
  return [
    for (final k in (await storage.readAll()).keys)
      if (keep == null || !keep(k)) k,
  ];
}

/// Names, inside Application Support, that hold the person's data: the
/// database (with its journal files, the copy kept before a restore and a
/// restore in progress), the household, split and sync state files, and the
/// Android copy of the recovery phrase.
bool isPulseDataFile(String name) =>
    name.startsWith('pulse.db') ||
    (name.startsWith('pulse-') && name.endsWith('.json')) ||
    name == androidRecoveryFileName;

/// Folders inside Application Support that hold the person's files: Wealth
/// and vault documents, statements waiting for a password, the iPhone
/// capture inbox and the cached shop logos.
const pulseDataFolders = <String>[
  protectedFilesFolder,
  lockedStatementsFolder,
  appleInboxFolder,
  merchantLogosFolder,
];

/// What erasing could not remove. Names of parts only, never their content.
@immutable
class EraseResult {
  const EraseResult(this.left);
  final List<String> left;
  bool get complete => left.isEmpty;
}

/// Removes everything Pulse keeps on this phone. Every part is injectable so
/// tests can run it over temporary folders and fake plugins.
class LocalDataEraser {
  LocalDataEraser({
    FlutterSecureStorage? secure,
    RecoverySecretStore? recovery,
    Future<Directory> Function()? supportDir,
    Future<Directory> Function()? documentsDir,
    Future<List<Directory>> Function()? scratchDirs,
    Future<void> Function()? clearPreferences,
    Future<void> Function()? clearNativeBuffers,
    Future<void> Function()? clearWidget,
    bool? files,
  }) : _secure = secure ?? pulseSecureStorage,
       _recovery = recovery ?? SecureRecoverySecretStore(),
       _supportDir = supportDir ?? getApplicationSupportDirectory,
       _documentsDir = documentsDir ?? getApplicationDocumentsDirectory,
       _scratchDirs = scratchDirs ?? _defaultScratchDirs,
       _clearPreferences = clearPreferences ?? _defaultClearPreferences,
       _clearNativeBuffers = clearNativeBuffers ?? clearNativeCaptureBuffers,
       _clearWidget = clearWidget ?? _defaultClearWidget,
       _files = files ?? !kIsWeb;

  final FlutterSecureStorage _secure;
  final RecoverySecretStore _recovery;
  final Future<Directory> Function() _supportDir;
  final Future<Directory> Function() _documentsDir;
  final Future<List<Directory>> Function() _scratchDirs;
  final Future<void> Function() _clearPreferences;
  final Future<void> Function() _clearNativeBuffers;
  final Future<void> Function() _clearWidget;
  final bool _files;

  /// Erases in an order that never strands the person: rows first (gone even
  /// if a later step fails), then the database is closed and its files
  /// deleted, and only when they are gone is its key deleted, so a database
  /// that could not be removed still opens on the next start.
  Future<EraseResult> erase({PulseDatabase? db}) async {
    final left = <String>[];
    Future<void> step(String name, Future<void> Function() run) async {
      try {
        await run();
      } on Object catch (e) {
        left.add(name);
        debugPrint('Erase: $name not cleared: ${e.runtimeType}');
      }
    }

    if (db != null) await step('ledger rows', () => wipeLedger(db));
    await step('preferences', () async {
      await _clearPreferences();
      DisclosureSection.forgetAll();
    });
    await step('capture inbox', _clearNativeBuffers);
    await step('home screen widget', _clearWidget);
    final quiesce = appQuiesceHook;
    if (quiesce != null) await step('app', quiesce);
    if (db != null) await step('database connection', db.close);

    // Web keeps the database in the browser; only its rows go there.
    var databaseGone = false;
    if (_files) {
      await step('app files', () async {
        final support = await _supportDir();
        if (support.existsSync()) {
          for (final e in support.listSync(followLinks: false)) {
            final name = p.basename(e.path);
            if (!isPulseDataFile(name) && !pulseDataFolders.contains(name)) {
              continue;
            }
            try {
              e.deleteSync(recursive: true);
            } on Object {
              left.add(name);
            }
          }
        }
        databaseGone =
            !support.existsSync() ||
            !support
                .listSync(followLinks: false)
                .any((e) => p.basename(e.path).startsWith('pulse.db'));
      });
      await step('documents', () async {
        final dir = Directory(
          p.join((await _documentsDir()).path, legacyAttachmentsFolder),
        );
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      await step('temporary files', () async {
        for (final dir in await _scratchDirs()) {
          if (!dir.existsSync()) continue;
          for (final e in dir.listSync(followLinks: false)) {
            try {
              e.deleteSync(recursive: true);
            } on Object {
              // Held open by the system; the OS clears these folders itself.
            }
          }
        }
      });
      if (!databaseGone) left.add('database file');
    }
    await step('recovery phrase', _recovery.clear);
    await step('secure storage', () async {
      final kept = await wipeSecureStorage(
        _secure,
        keep: databaseGone ? null : isDatabaseKey,
      );
      if (kept.isNotEmpty) throw StateError('${kept.length} items left');
    });
    return EraseResult(left);
  }
}

Future<void> _defaultClearPreferences() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.clear();
}

/// Temporary and cache folders: picker copies, backup exports, bug report
/// drafts, statement pages being read, cached prices.
Future<List<Directory>> _defaultScratchDirs() async {
  final out = <Directory>[];
  try {
    out.add(await getTemporaryDirectory());
  } on Object {
    // No platform folder here.
  }
  try {
    final cache = await getApplicationCacheDirectory();
    if (!out.any((d) => d.path == cache.path)) out.add(cache);
  } on Object {
    // No platform folder here.
  }
  return out;
}

/// The widget keeps the last text it was given; give it the neutral one.
Future<void> _defaultClearWidget() async {
  await HomeWidgetBridge().publish(
    buildWidgetSnapshot(
      safe: null,
      cards: const [],
      best: const [],
      now: DateTime.now(),
    ),
  );
}

/// Empties the native buffers that hold captured texts until the app reads
/// them (Android `CaptureStore`, the iPhone inbox and its fallback store),
/// with the same read-and-acknowledge calls the app drains them with.
Future<void> clearNativeCaptureBuffers({
  List<MethodChannel> channels = const [
    MethodChannel('pulse/ingest'),
    MethodChannel('pulse/shortcut_inbox'),
  ],
}) async {
  for (final channel in channels) {
    try {
      // Android hands over at most 200 at a time; a few rounds cover its cap.
      for (var round = 0; round < 10; round++) {
        final raw = await channel.invokeListMethod<Object?>('peekPending');
        final ids = [
          for (final e in raw ?? const <Object?>[])
            if (e is Map && e['id'] != null) '${e['id']}',
        ];
        if (ids.isEmpty) break;
        await channel.invokeMethod<void>('ackPending', {'ids': ids});
      }
    } on Object catch (e) {
      // No such buffer on this platform.
      debugPrint('Capture buffer not cleared: ${e.runtimeType}');
    }
  }
}

/// "Erase everything on this phone": signs out, then removes the ledger and
/// its files, every preference, the keys and saved passwords in secure
/// storage (the database key and backup keys included), the recovery phrase,
/// documents, statements, capture buffers and caches. Then restarts the app,
/// which opens like a new install.
///
/// A backup made earlier can still be restored with its recovery phrase or
/// passphrase.
Future<EraseResult> eraseEverything({
  required SessionController session,
  PulseDatabase? db,
  LocalDataEraser? eraser,
}) async {
  try {
    await session.signOut();
  } catch (_) {}
  final result = await (eraser ?? LocalDataEraser()).erase(db: db);
  final restart = appRestartHook;
  if (restart != null) await restart();
  return result;
}
