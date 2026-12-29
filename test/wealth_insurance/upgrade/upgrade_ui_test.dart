// The real app, opened on a copy of the 4c9b43d database (see
// upgrade_from_4c9b43d_test.dart): the tabs a tester uses every day show
// their own data after the update, with no error on any screen.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/household/household_keys.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/db_key.dart';
import 'package:pulse/data/local/open_native.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/household/household_providers.dart';

import '../../qa/harness.dart';
import '../robustness/support.dart';
import 'upgrade_from_4c9b43d_test.dart' show fixtureDbKey;

final _seededAt = DateTime.utc(2026, 12, 20, 8);

void main() {
  testWidgets('after the update every tab shows the tester\'s own data', (
    tester,
  ) async {
    final prev = AppClock.source;
    AppClock.source = () => _seededAt;
    addTearDown(() => AppClock.source = prev);

    final db = (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('pulse_upgrade_ui');
      addTearDown(() => dir.delete(recursive: true));
      File('test/fixtures/upgrade/pulse.db').copySync('${dir.path}/pulse.db');
      final db = await openEncryptedDatabase(
        keys: MemoryKeyStore(fixtureDbKey),
        directory: dir,
        background: false,
      );
      await CatalogService(
        db: db,
        bundled: () async =>
            File('assets/catalog/cards.json').readAsStringSync(),
      ).loadBundled();
      return db;
    }))!;
    addTearDown(db.close);
    final kv = MemoryKvStore()
      ..data.addAll(
        (jsonDecode(
          File('test/fixtures/upgrade/kv.json').readAsStringSync(),
        ) as Map).cast<String, String>(),
      );

    final app = await launchApp(
      tester,
      data: QaData.demo,
      location: '/wealth',
      overrides: [
        databaseHolderProvider.overrideWith(() => DatabaseHolder(db)),
        kvStoreProvider.overrideWithValue(kv),
        remindersProvider.overrideWithValue(KillableReminders()),
        householdKeyStoreProvider.overrideWithValue(MemoryHouseholdKeyStore()),
      ],
    );
    await qaGuard(app, () async {
      String screen() => app.visibleText.join(' | ');

      // Wealth: the same net worth as on 4c9b43d.
      final worth = await app.real(
        () => app.container.read(netWorthProvider.future),
      );
      expect(worth.total, 777212.19);
      await app.settle(12);
      expect(
        find.textContaining('777,212', findRichText: true),
        findsWidgets,
        reason: screen(),
      );

      Future<void> openTile(AssetKind k, List<String> want) async {
        await app.go('/wealth');
        final tile = find.byKey(Key('wealth-tile-${k.name}'));
        for (var i = 0; i < 30 && tile.evaluate().isEmpty; i++) {
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -300),
            warnIfMissed: false,
          );
          await app.settle(1);
        }
        expect(tile, findsOneWidget, reason: 'no ${k.name} tile: ${screen()}');
        await tester.ensureVisible(tile);
        await app.settle(2);
        await tester.tap(tile, warnIfMissed: false);
        await app.settle();
        for (final w in want) {
          final f = find.textContaining(w);
          for (var i = 0; i < 10 && f.evaluate().isEmpty; i++) {
            await tester.drag(
              find.byType(Scrollable).last,
              const Offset(0, -300),
              warnIfMissed: false,
            );
            await app.settle(1);
          }
          expect(f, findsWidgets, reason: '${k.name}: "$w" in ${screen()}');
        }
      }

      // The old typed fixed deposit sits under "Other fixed deposits".
      await openTile(AssetKind.fixedDeposit, ['Bank deposit']);
      await openTile(AssetKind.gold, ['Bangle', 'Gold coins']);
      await openTile(AssetKind.realEstate, ['Studio flat']);

      await app.go('/cards');
      expect(screen(), contains('Everyday'), reason: screen());
      await app.go('/activity');
      expect(screen(), contains('Carrefour'), reason: screen());
      await app.go('/splits');
      expect(screen(), contains('Flat 1204'), reason: screen());
      await app.go('/budget');
      await app.go('/home');

      expect(app.errors.drain(), isEmpty);
      expect(tester.takeException(), isNull);
    });
    await shutDown(tester);
  });
}
