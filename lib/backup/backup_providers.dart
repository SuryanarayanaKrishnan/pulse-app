import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../capture/kv_store.dart';
import '../core/analytics/analytics.dart';
import '../core/env/env.dart';
import '../core/privacy/protected_kv_store.dart';
import '../data/local/catalog_service.dart';
import '../data/local/db_key.dart';
import '../data/local/open.dart';
import '../data/providers.dart';
import 'auto_backup.dart';
import 'backup_controller.dart';
import 'backup_keystore.dart';
import 'backup_provider.dart';
import 'backup_scheduler.dart';
import 'backup_state.dart';
import 'background.dart';
import 'demo_backup.dart';
import 'kv_mirror.dart';
import 'recovery_secret_store.dart';
import 'restore_flow.dart';
import 'restore_service.dart';
import 'supabase_backup_provider.dart';
import '../core/demo/demo_gate.dart';

final backupKvProvider = Provider<KvStore>((ref) => SharedPrefsKvStore());
final backupKeyStoreProvider = Provider<BackupKeyStore>(
  (ref) => SecureBackupKeyStore(),
);
final recoverySecretStoreProvider = Provider<RecoverySecretStore>(
  (ref) => SecureRecoverySecretStore(),
);

/// Supabase Storage when the build has Supabase configured. Drive and iCloud
/// are declared in `backup_provider.dart` but not offered here.
final cloudBackupProvider = Provider<BackupProvider?>((ref) {
  if (Env.demoData || !Env.hasSupabase) return null;
  return SupabaseBackupProvider(Supabase.instance.client);
});

/// The real service when an on-device database exists, a scripted demo
/// otherwise (demo data, web, widget tests).
final backupControllerProvider = Provider<BackupController>((ref) {
  final db = ref.watch(localDatabaseProvider);
  if (Env.demoData || db == null || kIsWeb || DemoGate.isDemo(db))
    return DemoBackupController();
  final svc = BackupService(
    db: db,
    kv: ref.watch(backupKvProvider),
    keys: ref.watch(backupKeyStoreProvider),
    cloud: ref.watch(cloudBackupProvider),
    analytics: ref.watch(analyticsProvider),
    exportDir: () async =>
        Directory('${(await getTemporaryDirectory()).path}/pulse-export'),
    phraseStore: ref.watch(recoverySecretStoreProvider),
    readAttachment: ref.watch(vaultAttachmentStorageProvider).read,
  );
  unawaited(svc.load());
  ref.onDispose(svc.dispose);
  return svc;
});

/// Mirrors the controller's state for widgets.
class BackupStateNotifier extends Notifier<BackupState> {
  @override
  BackupState build() {
    final c = ref.watch(backupControllerProvider);
    final sub = c.changes.listen((s) => state = s);
    ref.onDispose(sub.cancel);
    return c.state;
  }
}

final backupStateProvider = NotifierProvider<BackupStateNotifier, BackupState>(
  BackupStateNotifier.new,
);

/// Starts the change watcher and keeps the daily task in step with the
/// settings. Watch it once from the app root.
final backupSchedulerProvider = Provider<BackupScheduler?>((ref) {
  final db = ref.watch(localDatabaseProvider);
  final c = ref.watch(backupControllerProvider);
  if (Env.demoData || db == null || kIsWeb || DemoGate.isDemo(db)) return null;
  final s = BackupScheduler(service: c, db: db)..start();
  var last = '';
  void sync() {
    final st = c.state;
    final key = '${st.cloud}${st.auto}${st.wifiOnly}';
    if (key == last) return;
    last = key;
    unawaited(
      syncBackgroundSchedule(
        enabled: st.cloud && st.auto,
        wifiOnly: st.wifiOnly,
      ),
    );
  }

  final sub = c.changes.listen((_) => sync());
  ref.onDispose(() {
    sub.cancel();
    s.dispose();
  });
  return s;
});

/// Opens the (possibly just restored) database again and hands it to the app.
final reopenDatabaseProvider = Provider<Future<void> Function()>((ref) {
  return () async {
    final db = await openEncryptedDatabase();
    await CatalogService(db: db).loadBundled();
    // The restored database carries the preferences mirrored into it (bank
    // senders added, what the AI learned...): put them back now, not only on
    // the next cold start.
    try {
      await restoreKvFromDb(ref.read(backupKvProvider), db);
    } on Object catch (e) {
      debugPrint('Preference restore skipped: $e');
    }
    // A backup made by an earlier version carries what Ask Pulse remembers
    // in its preference copy: take it into the database now, as a cold
    // start would, before anything reads it.
    try {
      await migrateProtectedKv(plain: ref.read(backupKvProvider), db: db);
    } on Object catch (e) {
      debugPrint('Moving personal values into the database skipped: $e');
    }
    ref.read(databaseHolderProvider.notifier).replace(db);
  };
});

/// Builds the restore service for the phone's real files and keystore.
typedef _Read = T Function<T>(ProviderListenable<T> provider);

Future<RestoreService> _deviceRestoreService(_Read read) async {
  final db = read(localDatabaseProvider);
  final host = await buildDeviceHost(live: db, keys: SecureStorageKeyStore());
  final kv = read(backupKvProvider);
  final bkeys = read(backupKeyStoreProvider);
  return RestoreService(
    host: host,
    analytics: read(analyticsProvider),
    adopt: (env, dk, dest) => BackupService.adoptRestored(
      kv: kv,
      keys: bkeys,
      envelope: env,
      dataKey: dk,
      destination: dest,
    ),
  );
}

/// Automatic backup and restore (see auto_backup.dart). Null where there is
/// no on-device database or no cloud (demo, web, tests without Supabase).
final autoBackupProvider =
    Provider<AutoBackup Function({RestoreService? restore})?>((ref) {
      final db = ref.watch(localDatabaseProvider);
      final c = ref.watch(backupControllerProvider);
      final cloud = ref.watch(cloudBackupProvider);
      if (Env.demoData || db == null || kIsWeb || cloud == null) return null;
      if (DemoGate.isDemo(db)) return null;
      if (c is! BackupService) return null;
      return ({RestoreService? restore}) => AutoBackup(
        cloud: cloud,
        kv: ref.read(backupKvProvider),
        keys: ref.read(backupKeyStoreProvider),
        secrets: ref.read(recoverySecretStoreProvider),
        backup: c,
        hasLocalData: () => DeviceRestoreHost.hasUserData(db),
        restore: restore,
      );
    });

/// Right after sign-in: turn backup on, or bring this account's data back
/// onto an empty phone and reopen the database. Never throws.
Future<AutoBackupOutcome> runAutoBackupAfterSignIn(WidgetRef ref) async {
  try {
    final make = ref.read(autoBackupProvider);
    if (make == null) {
      return const AutoBackupOutcome(AutoBackupResult.unavailable);
    }
    final out = await make(restore: await _deviceRestoreService(ref.read))
        .afterSignIn()
        .timeout(const Duration(minutes: 3));
    if (out.result == AutoBackupResult.restored) {
      await ref.read(reopenDatabaseProvider)();
    }
    return out;
  } on Object catch (e) {
    debugPrint('Automatic restore skipped: $e');
    return AutoBackupOutcome(AutoBackupResult.failed, error: e);
  }
}

final restoreFlowProvider = FutureProvider<RestoreFlow>((ref) async {
  final db = ref.read(localDatabaseProvider);
  if (Env.demoData || db == null || kIsWeb || DemoGate.isDemo(db))
    return DemoRestoreFlow();
  return RealRestoreFlow(
    service: await _deviceRestoreService(ref.read),
    cloud: ref.read(cloudBackupProvider),
    reopenDb: ref.read(reopenDatabaseProvider),
  );
});
