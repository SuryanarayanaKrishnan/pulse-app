import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/backup/backup_providers.dart';
import 'package:pulse/backup/demo_backup.dart';
import 'package:pulse/capture/capture_confirmation.dart';
import 'package:pulse/capture/captured_event.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/demo/demo_gate.dart';
import 'package:pulse/core/env/env.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/demo_seed.dart';
import 'package:pulse/data/gmail_fill_providers.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/household/household_providers.dart';
import 'package:pulse/share/split_share_providers.dart';
import 'package:pulse/sync/sync_providers.dart';

import 'flow_harness.dart' show dubai;

/// Journey: a new install opens on the demo household, looks around, then
/// "Start with my money". The demo runs the real app on the verified card
/// catalog; nothing of it reaches the person's own ledger, a backup, the
/// server or the OS; and a payment that arrives meanwhile is kept for them.
Future<String> _catalog() async =>
    File('assets/catalog/cards.json').readAsStringSync();

Future<PulseDatabase> _demo() => openDemoHousehold(
  open: () => PulseDatabase(NativeDatabase.memory()),
  bundledCatalog: _catalog,
);

Future<PulseDatabase> _own() async {
  final db = PulseDatabase(NativeDatabase.memory());
  await CatalogService(db: db, bundled: _catalog).loadBundled();
  return db;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  tearDown(() {
    DemoGate.db = null;
    Env.debugReleaseOverride = null;
  });

  // Seeding is relative to today: across month, year and February edges,
  // and either side of the 25th (the demo payday).
  for (final now in [
    dubai(2026, 12, 5, 10),
    dubai(2026, 12, 25, 0, 30),
    dubai(2026, 12, 31, 23, 50),
    dubai(2027, 1, 1, 0, 10),
    dubai(2027, 2, 28, 9),
    dubai(2028, 2, 29, 9),
    dubai(2027, 3, 24, 9),
  ]) {
    test(
      'the demo household opens with a full month on ${now.toIso8601String()}',
      () async {
        final prev = AppClock.source;
        AppClock.source = () => now;
        addTearDown(() => AppClock.source = prev);
        // A release build: the demo must not lean on sample fallbacks.
        Env.debugReleaseOverride = true;
        final demo = await _demo();
        addTearDown(demo.close);
        final own = await _own();
        addTearDown(own.close);
        DemoGate.db = demo;
        final c = ProviderContainer(
          overrides: [
            databaseHolderProvider.overrideWith(
              () => DatabaseHolder(demo, own),
            ),
            analyticsProvider.overrideWithValue(NoopAnalytics()),
          ],
        );
        addTearDown(c.dispose);

        final cards = await c.read(myCardsProvider.future);
        expect(cards, hasLength(3));
        final txs = await c.read(transactionsProvider.future);
        expect(txs.length, greaterThanOrEqualTo(25));
        // Only the salary typed in Settings and a friend's split share are
        // not captured; every payment arrived by itself.
        expect(
          txs
              .where((t) => t.source == TxSource.manual)
              .where(
                (t) => t.category.id != 'salary' && t.merchant != 'Cleaning',
              )
              .map((t) => t.merchant),
          isEmpty,
          reason: 'the demo shows payments arriving by themselves',
        );
        final safe = await c.read(safeToSpendProvider.future);
        expect(safe.today, greaterThan(0), reason: 'Safe to spend is not zero');
        final plan = await c.read(budgetPlanProvider.future);
        expect(
          plan.plannedMinor,
          greaterThan(0),
          reason: 'the demo has a budget',
        );
        expect(
          plan.spentMinor,
          greaterThan(0),
          reason: 'and spending in this cycle',
        );
        final home = await c.read(currentFlexPlanProvider.future);
        expect(home.plannedMinor, plan.plannedMinor, reason: 'Home agrees');
        expect((await c.read(splitGroupsProvider.future)), hasLength(1));
        expect((await c.read(netWorthProvider.future)).total, greaterThan(0));
      },
    );
  }

  test(
    'demo cards carry the verified catalog facts, not made-up ones',
    () async {
      final demo = await _demo();
      addTearDown(demo.close);
      DemoGate.db = demo;
      final c = ProviderContainer(
        overrides: [
          databaseHolderProvider.overrideWith(() => DatabaseHolder(demo)),
          analyticsProvider.overrideWithValue(NoopAnalytics()),
        ],
      );
      addTearDown(c.dispose);
      final repo = c.read(repositoryProvider);
      final catalog = {
        for (final k in await repo.cardCatalog()) k.issuer + k.name: k,
      };
      for (final card in await repo.myCards()) {
        final cat = catalog[card.issuer + card.name];
        expect(
          cat,
          isNotNull,
          reason: '${card.issuer} ${card.name} is in the catalog',
        );
        expect(card.categoryRates, cat!.categoryRates);
        expect(card.baseRate, cat.baseRate);
      }
    },
  );

  test(
    'nothing in the demo reaches backup, sync, sharing, Gmail or reminders',
    () async {
      final demo = await _demo();
      addTearDown(demo.close);
      final own = await _own();
      addTearDown(own.close);
      DemoGate.db = demo;
      final c = ProviderContainer(
        overrides: [
          databaseHolderProvider.overrideWith(() => DatabaseHolder(demo, own)),
          analyticsProvider.overrideWithValue(NoopAnalytics()),
        ],
      );
      addTearDown(c.dispose);
      expect(c.read(backupSchedulerProvider), isNull);
      expect(c.read(backupControllerProvider), isA<DemoBackupController>());
      expect(c.read(autoBackupProvider), isNull);
      expect(c.read(syncServiceProvider), isNull);
      expect(c.read(householdSchedulerProvider), isNull);
      expect(c.read(splitShareSchedulerProvider), isNull);
      expect(c.read(splitShareTransportProvider), isNull);
      expect(c.read(gmailFillServiceProvider), isNull);
      expect(c.read(cardDueRemindersProvider), isNull);
      expect(c.read(captureConfirmerProvider), isA<NoopCaptureConfirmer>());
    },
  );

  test('a payment that arrives during the demo waits, then lands in the own ledger', () async {
    final prev = AppClock.source;
    final now = dubai(2026, 12, 5, 10);
    AppClock.source = () => now;
    addTearDown(() => AppClock.source = prev);
    final demo = await _demo();
    addTearDown(demo.close);
    final own = await _own();
    addTearDown(own.close);
    DemoGate.db = demo;
    final kv = MemoryKvStore();
    final c = ProviderContainer(
      overrides: [
        databaseHolderProvider.overrideWith(() => DatabaseHolder(demo, own)),
        analyticsProvider.overrideWithValue(NoopAnalytics()),
        kvStoreProvider.overrideWithValue(kv),
      ],
    );
    addTearDown(c.dispose);
    final demoBefore = (await c.read(transactionsProvider.future)).length;

    final sms = CapturedEvent(
      id: 'sms:demo-1',
      kind: 'sms',
      sender: 'MASHREQ',
      body: 'Your Mashreq Card ending 4821 was used for AED 57.00 at CARREFOUR on 05-Dec-2026.',
      timestamp: now,
    );
    final queue = c.read(ingestQueueProvider);
    await queue.enqueue(sms.toPending(now));
    final r = await queue.flush();
    expect(r.sent, 0, reason: 'the demo ledger never takes a real payment');
    expect(queue.pendingCount.value, 1, reason: 'it is kept, not dropped');
    c.invalidate(transactionsProvider);
    expect((await c.read(transactionsProvider.future)).length, demoBefore);

    // "Start with my money".
    c.read(databaseHolderProvider.notifier).useOwn();
    DemoGate.db = null;
    final after = c.read(ingestQueueProvider);
    final r2 = await after.flush();
    expect(r2.dropped, 0);
    expect(after.pendingCount.value, 0, reason: 'handed to the own ledger');
    c.invalidate(transactionsProvider);
    final mine = await c.read(transactionsProvider.future);
    expect(
      mine.length,
      lessThanOrEqualTo(1),
      reason: 'only the real payment, none of the demo',
    );
    expect(mine.where((t) => t.merchant == 'Talabat'), isEmpty);
    expect(await c.read(bankAccountsProvider.future), isEmpty);
    expect(
      await c.read(myCardsProvider.future),
      isEmpty,
      reason: 'no demo card follows the person into their own ledger',
    );
    expect(await c.read(splitGroupsProvider.future), isEmpty);
  });

  test(
    'the own ledger on disk is never written while the demo shows',
    () async {
      final demo = await _demo();
      addTearDown(demo.close);
      final own = await _own();
      addTearDown(own.close);
      DemoGate.db = demo;
      final c = ProviderContainer(
        overrides: [
          databaseHolderProvider.overrideWith(() => DatabaseHolder(demo, own)),
          analyticsProvider.overrideWithValue(NoopAnalytics()),
        ],
      );
      addTearDown(c.dispose);
      final repo = c.read(repositoryProvider);
      await repo.addManualTransaction(
        merchant: 'Played with in the demo',
        amount: 10,
        category: (await repo.categories()).first,
      );
      expect(await own.select(own.transactions).get(), isEmpty);
    },
  );
}
