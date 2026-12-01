import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/features/home/dashboard/dashboard_controller.dart';
import 'package:pulse/features/home/dashboard/dashboard_layout.dart';

Future<DashboardLayout> load(MemoryKvStore kv) async {
  final c = ProviderContainer(
    overrides: [kvStoreProvider.overrideWithValue(kv)],
  );
  addTearDown(c.dispose);
  c.read(dashboardProvider);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  return c.read(dashboardProvider).layout;
}

void main() {
  test('a Home still on the earlier calm default is upgraded once', () async {
    final kv = MemoryKvStore()
      ..data[DashboardController.calmMigrationKey] = '1'
      ..data[DashboardController.storageKey] = DashboardLayout.defaults()
          .calmed()
          .encode();
    final l = await load(kv);
    expect(
      l.active.widgets.map((w) => w.kind),
      contains(DashKind.recentCaptures),
    );
    expect(kv.data[DashboardController.fullerMigrationKey], '1');
    expect(
      DashboardLayout.decode(kv.data[DashboardController.storageKey]),
      DashboardLayout.defaults(),
    );
  });

  test('a Home the person changed is left alone', () async {
    final custom = DashboardLayout.defaults().calmed().addWidget(
      DashKind.goals,
    );
    final kv = MemoryKvStore()
      ..data[DashboardController.calmMigrationKey] = '1'
      ..data[DashboardController.storageKey] = custom.encode();
    final l = await load(kv);
    expect(l, custom);
    expect(kv.data[DashboardController.fullerMigrationKey], '1');
  });

  test('removing everything is respected after the upgrade', () async {
    final empty = DashboardLayout.defaults()
        .removeWidget(DashKind.safeToSpend)
        .removeWidget(DashKind.review)
        .removeWidget(DashKind.recentCaptures)
        .removeWidget(DashKind.budgetProgress)
        .removeWidget(DashKind.upcoming);
    final kv = MemoryKvStore()
      ..data[DashboardController.calmMigrationKey] = '1'
      ..data[DashboardController.fullerMigrationKey] = '1'
      ..data[DashboardController.storageKey] = empty.encode();
    expect((await load(kv)).active.widgets, isEmpty);
  });

  test(
    'a fresh install gets the fuller default and no migration later',
    () async {
      final kv = MemoryKvStore();
      final l = await load(kv);
      expect(l, DashboardLayout.defaults());
      expect(kv.data[DashboardController.fullerMigrationKey], '1');
    },
  );
}
