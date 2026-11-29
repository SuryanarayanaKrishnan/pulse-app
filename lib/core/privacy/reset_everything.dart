import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/local/database.dart';
import '../../features/auth/session.dart';

/// Set by `main.dart`: starts the app again from scratch (reopens storage,
/// rebuilds every provider) so nothing from the old session survives in memory.
Future<void> Function()? appRestartHook;

/// Secure-storage keys that must survive a sign-out: the database passphrase
/// (without it the existing file could never be opened again) and the backup
/// key (so a backup can still be restored after signing back in).
bool keepSecureKey(String key) =>
    key.startsWith('pulse.db.key') || key.startsWith('pulse.backup.');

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

Future<void> wipeSecureStorage(FlutterSecureStorage storage) async {
  final all = await storage.readAll();
  for (final k in all.keys) {
    if (k.startsWith('pulse.') && !keepSecureKey(k)) {
      await storage.delete(key: k);
    }
  }
}

/// Sign out and forget everything on this phone: the account, the ledger,
/// every preference and first-run step (so onboarding starts again), the
/// statement passwords and household key. Then restarts the app.
Future<void> resetEverything({
  required SessionController session,
  PulseDatabase? db,
  FlutterSecureStorage? secure,
}) async {
  try {
    await session.signOut();
  } catch (_) {}
  if (db != null) await wipeLedger(db);
  final prefs = await SharedPreferences.getInstance();
  await prefs.clear();
  await wipeSecureStorage(secure ?? const FlutterSecureStorage());
  final restart = appRestartHook;
  if (restart != null) await restart();
}
