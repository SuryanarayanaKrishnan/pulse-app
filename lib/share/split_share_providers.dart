import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../core/env/env.dart';
import '../core/network/cloud_access.dart';
import '../core/sync/sync_scheduler.dart';
import '../core/sync/sync_state.dart';
import '../core/sync/sync_transport.dart';
import '../data/providers.dart';
import '../data/repository.dart';
import '../data/split_share_service.dart';
import '../sync/file_sync_state_store.dart';
import 'relay_transport.dart';
import '../core/demo/demo_gate.dart';

/// How a shared split group reaches the other phones: the share relay on our
/// backend. Null where nothing can leave the phone (demo data, web, no
/// server in this build). Tests override it with a memory "server" or point
/// it at a real relay.
final splitShareTransportProvider =
    Provider<SyncTransport Function(String channel, List<int> key)?>((ref) {
      final db = ref.watch(localDatabaseProvider);
      if (Env.demoData || kIsWeb || db == null || !Env.useApi) return null;
      if (DemoGate.isDemo(db)) return null;
      final dio = ref.watch(dioProvider);
      return (channel, key) => RelayTransport(
        dio,
        channel: channel,
        key: key,
        signedIn: () => currentCloudAccess().isReady,
      );
    });

/// Where each group's log position is kept: a file beside the database (see
/// `FileSyncStateStore` for why not a table).
final splitShareStateProvider =
    Provider<SyncStateStore Function(String groupId)?>((ref) {
      final db = ref.watch(localDatabaseProvider);
      if (kIsWeb || db == null || DemoGate.isDemo(db)) return null;
      return (id) => FileSyncStateStore(
        locate: () async => File(
          '${(await getApplicationSupportDirectory()).path}/pulse-split-$id.json',
        ),
        db: db,
        settingKey: 'split_epoch.$id',
      );
    });

/// Null without an on-device database (widget tests on demo data).
final splitShareServiceProvider = Provider<SplitShareService?>((ref) {
  final db = ref.watch(localDatabaseProvider);
  if (db == null) return null;
  final repo = ref.watch(repositoryProvider);
  final svc = SplitShareService(
    db: db,
    ledger: repo is SplitLedger ? repo as SplitLedger : null,
    transportFor: ref.watch(splitShareTransportProvider),
    stateStoreFor: ref.watch(splitShareStateProvider),
  );
  // Something arrived from a friend's phone: every screen showing groups,
  // balances or my transactions reads it again.
  final sub = svc.changes.listen((_) => invalidateLedgerFrom(ref));
  ref.onDispose(() {
    sub.cancel();
    svc.dispose();
  });
  return svc;
});

/// Whether a group is shared, and how (null: only on this phone).
final splitShareConfigProvider = FutureProvider.family((ref, String groupId) {
  ref.watch(splitGroupsProvider);
  return ref.watch(splitShareServiceProvider)?.config(groupId);
});

const _splitTables = {
  'split_groups',
  'split_members',
  'split_expenses',
  'split_settlements',
};

/// Syncs shared groups shortly after a local change and when the app comes
/// back to the front. Null where groups cannot be shared.
final splitShareSchedulerProvider = Provider<SyncScheduler?>((ref) {
  final db = ref.watch(localDatabaseProvider);
  final svc = ref.watch(splitShareServiceProvider);
  if (db == null || svc == null || !svc.available) return null;
  if (DemoGate.isDemo(db)) return null;
  final sched = SyncScheduler(
    debounce: const Duration(seconds: 5),
    run: (_) async {
      try {
        await svc.syncAll();
        return true;
      } catch (_) {
        return false;
      }
    },
  );
  final sub = db.tableUpdates().listen((u) {
    if (u.any((t) => _splitTables.contains(t.table))) sched.onLocalWrite();
  });
  ref.onDispose(() {
    sub.cancel();
    sched.dispose();
  });
  return sched;
});
