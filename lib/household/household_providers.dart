import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../core/analytics/analytics.dart';
import '../core/env/env.dart';
import '../core/network/cloud_access.dart';
import '../core/household/household_keys.dart';
import '../core/household/household_models.dart';
import '../core/household/household_store.dart';
import '../core/sync/sync_scheduler.dart';
import '../data/demo_household.dart';
import '../data/household_service.dart';
import '../data/local/household_store.dart';
import '../data/providers.dart';
import '../share/relay_transport.dart';
import '../sync/file_sync_state_store.dart';
import 'secure_household_key_store.dart';
import '../core/demo/demo_gate.dart';

final householdKeyStoreProvider = Provider<HouseholdKeyStore>((ref) {
  final db = ref.watch(localDatabaseProvider);
  if (Env.demoData || kIsWeb || db == null || DemoGate.isDemo(db)) {
    return MemoryHouseholdKeyStore();
  }
  return SecureHouseholdKeyStore();
});

final householdStoreProvider = Provider<HouseholdStore>((ref) {
  final db = ref.watch(localDatabaseProvider);
  if (Env.demoData || db == null) {
    return MemoryHouseholdStore(
      loader: () => demoOwnRows(
        ref.read(repositoryProvider),
        ref.read(goalServiceProvider),
      ),
    );
  }
  return LocalHouseholdStore(
    db,
    wealth: () => ref.read(repositoryProvider).assets(),
    goals: () => ref.read(goalServiceProvider).views(),
  );
});

Future<File> _stateFile(String id) async => File(
  '${(await getApplicationSupportDirectory()).path}/pulse-household-$id.json',
);

/// The household log's tables, to watch for local writes.
const _watched = {
  'transactions',
  'accounts',
  'assets',
  'liabilities',
  'savings_goals',
  'goal_contributions',
  'household_bills',
  'household_limits',
  'household_members',
  'household_configs',
};

final householdServiceProvider = Provider<HouseholdService>((ref) {
  final db = ref.watch(localDatabaseProvider);
  final real = !Env.demoData && !kIsWeb && db != null && !DemoGate.isDemo(db);
  final svc = HouseholdService(
    store: ref.watch(householdStoreProvider),
    keys: ref.watch(householdKeyStoreProvider),
    analytics: ref.watch(analyticsProvider),
    transportFor: real && Env.useApi
        ? (id, key) => RelayTransport(
            ref.read(dioProvider),
            channel: id,
            key: key,
            signedIn: () => currentCloudAccess().isReady,
          )
        : null,
    stateStoreFor: real
        ? (id) => FileSyncStateStore(
            locate: () => _stateFile(id),
            db: db,
            settingKey: 'household_epoch',
          )
        : null,
  );
  ref.onDispose(svc.dispose);
  return svc;
});

/// Debounced sync after local writes and on resume. Null where the log
/// cannot leave the phone (demo data, web, no server).
final householdSchedulerProvider = Provider<SyncScheduler?>((ref) {
  final db = ref.watch(localDatabaseProvider);
  if (Env.demoData || kIsWeb || db == null || !Env.useApi) return null;
  if (DemoGate.isDemo(db)) return null;
  final svc = ref.watch(householdServiceProvider);
  final sched = SyncScheduler(
    run: (_) async {
      try {
        await svc.sync();
        return true;
      } catch (_) {
        return false;
      }
    },
  );
  final sub = db.tableUpdates().listen((u) {
    if (u.any((t) => _watched.contains(t.table))) sched.onLocalWrite();
  });
  ref.onDispose(() {
    sub.cancel();
    sched.dispose();
  });
  return sched;
});

/// The household this phone belongs to; null when there is none.
final householdConfigProvider = FutureProvider<HouseholdConfig?>(
  (ref) => ref.watch(householdServiceProvider).config(),
);

/// Joint data (null without a household). Refresh with [invalidateHousehold].
final jointDataProvider = FutureProvider<JointData?>(
  (ref) => ref.watch(householdServiceProvider).joint(),
);

/// Whether another member re-keyed the household (a new code to adopt) or
/// removed this phone. Refreshes with the joint data.
final householdRotationProvider =
    FutureProvider<({HMember? notice, bool removed})>((ref) async {
      ref.watch(jointDataProvider);
      final svc = ref.watch(householdServiceProvider);
      return (
        notice: await svc.rotationNotice(),
        removed: await svc.iWasRemoved(),
      );
    });

class HouseholdStatusNotifier extends Notifier<HouseholdStatus> {
  @override
  HouseholdStatus build() {
    final s = ref.watch(householdServiceProvider);
    final sub = s.changes.listen((v) {
      state = v;
      if (!v.running) ref.invalidate(jointDataProvider);
    });
    ref.onDispose(sub.cancel);
    return s.status;
  }
}

final householdStatusProvider =
    NotifierProvider<HouseholdStatusNotifier, HouseholdStatus>(
      HouseholdStatusNotifier.new,
    );

/// Refreshes everything after the household or an item's ownership changed.
void invalidateHousehold(WidgetRef ref) {
  ref.invalidate(householdConfigProvider);
  ref.invalidate(jointDataProvider);
  ref.invalidate(householdRotationProvider);
}

/// This item's owner and Private flag (for the detail sheets).
final ownershipProvider = FutureProvider.family<Ownership, (String, String)>(
  (ref, key) => ref.watch(householdServiceProvider).ownership(key.$1, key.$2),
);
