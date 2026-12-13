import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/types.dart' show TxnSource;
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';

/// "Left on the table" for found history (#337) through the real on-device
/// pipeline, with synthetic cards and payments only.
void main() {
  final now = DateTime.utc(2026, 3, 12, 8);
  const today = CalDate(2026, 3, 12);
  final from = today.addDays(-29);
  late PulseDatabase db;
  late IngestPipeline pipeline;
  late LocalPulseRepository repo;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalog = CatalogService(
      db: db,
      bundled: () async =>
          File('test/fixtures/catalog/cards_small.json').readAsStringSync(),
    );
    await catalog.loadBundled();
    pipeline = IngestPipeline(db, clock: () => now);
    addTearDown(pipeline.dispose);
    repo = LocalPulseRepository(
      db: db,
      catalog: catalog,
      pipeline: pipeline,
      clock: () => now,
    );
  });

  Future<void> pay(
    String last4,
    int minor,
    String merchant,
    String id, {
    DateTime? at,
  }) => pipeline.ingest(
    IngestInput(
      channel: TxnSource.googleWallet,
      externalId: id,
      receivedAt: at ?? now,
      appName: 'Wallet',
      fields: IngestFields(
        amountMinor: minor,
        merchant: merchant,
        last4: last4,
        postedAt: at ?? now,
      ),
    ),
  );

  test('groceries on the wrong card: the AED left on the table, by '
      'category, with the card that earns more', () async {
    await repo.addCard(
      catalogId: 'adcb-lulu-platinum',
      last4: '1111',
      limit: 20000,
    );
    await repo.addCard(
      catalogId: 'emirates-nbd-go4it',
      last4: '2222',
      limit: 20000,
    );
    // Wrong card first, then the right one: caps fill in posting order,
    // and the Lulu groceries cap (1,000 units) is exactly one AED 500
    // shop, so the order decides whether the miss is real.
    await pay('2222', 50000, 'Carrefour', 'w1');
    await pay(
      '1111',
      50000,
      'Carrefour',
      'r1',
      at: now.add(const Duration(hours: 1)),
    );

    final m = await repo.foundMissed(from, today);
    expect(m.show, isTrue);
    expect(m.totalMinor, greaterThan(0));
    expect(m.categories, hasLength(1));
    expect(m.categories.single.categoryId, 'groceries');
    expect(m.categories.single.categoryLabel, 'Groceries');
    expect(m.categories.single.payments, 1, reason: 'the right card is fine');
    expect(m.categories.single.bestTitle, contains('Lulu'));
    expect(m.estimated, isTrue, reason: 'seeded catalog terms are unverified');
  });

  test('one card: nothing to compare, nothing shown', () async {
    await repo.addCard(
      catalogId: 'emirates-nbd-go4it',
      last4: '2222',
      limit: 20000,
    );
    await pay('2222', 50000, 'Carrefour', 's1');
    final m = await repo.foundMissed(from, today);
    expect(m.show, isFalse);
    expect(m.totalMinor, 0);
  });

  test('payments before the window are not counted', () async {
    await repo.addCard(
      catalogId: 'adcb-lulu-platinum',
      last4: '1111',
      limit: 20000,
    );
    await repo.addCard(
      catalogId: 'emirates-nbd-go4it',
      last4: '2222',
      limit: 20000,
    );
    await pay('2222', 50000, 'Carrefour', 'w1');
    final m = await repo.foundMissed(today.addDays(1), today.addDays(30));
    expect(m.show, isFalse);
  });
}
