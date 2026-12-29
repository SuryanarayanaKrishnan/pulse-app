import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/providers.dart';

import '../../qa/harness.dart';
import '../../qa/seed.dart';

void main() {
  testWidgets('a flat month reads "No change", not a green +0.0%', (
    tester,
  ) async {
    AppClock.source = () => DateTime(2026, 12, 11, 10);
    addTearDown(() => AppClock.source = DateTime.now);
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/wealth',
      size: const Size(1170, 3000),
    );
    await seedTypical(app);
    // A flat month: everything was there in November and worth the same.
    final db = app.db!;
    await app.real(() async {
      final before = DateTime.utc(2026, 11, 3);
      await db
          .update(db.accounts)
          .write(AccountsCompanion(createdAt: Value(before)));
      await db
          .update(db.assets)
          .write(AssetsCompanion(createdAt: Value(before)));
      final repo = app.container.read(repositoryProvider);
      final net =
          ((await repo.assets()).fold<double>(
                    0,
                    (s, a) => s + (a.isLiability ? -a.value : a.value),
                  ) *
                  100)
              .round();
      await db
          .into(db.netWorthSnapshots)
          .insert(
            NetWorthSnapshotsCompanion.insert(
              id: 'nov',
              snapshotDate: '2026-11-20',
              assetsMinor: net,
              liabilitiesMinor: 0,
              netWorthMinor: net,
            ),
          );
    });
    app.container
      ..invalidate(assetsProvider)
      ..invalidate(netWorthProvider);
    await app.settle(10);
    app.errors.uninstall();
    expect(find.text('No change this month'), findsOneWidget);
    expect(find.text('+0.0% this month'), findsNothing);
    await shutDown(tester);
  });
}
