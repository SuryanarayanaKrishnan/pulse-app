import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/capture_platform.dart';
import 'package:pulse/capture/capture_service.dart';
import 'package:pulse/capture/ingest_queue.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';

/// Owner check, 2026-12-15: an Apple Pay tap logged by the Wallet automation
/// (the iPhone Shortcut writes it to Pulse's inbox) is one payment. Reading
/// the inbox again does not add it twice, and the bank's text for the same
/// payment, arriving in a later read, folds into it. The other order (text
/// first, tap later) is one payment too. Synthetic data only.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('pulse/shortcut_inbox');
  final inbox = <Map<String, Object?>>[];
  final acked = <String>[];
  final now = DateTime.utc(2026, 12, 15, 8);
  final ts = now.millisecondsSinceEpoch ~/ 1000;

  setUp(() {
    inbox.clear();
    acked.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'peekPending':
              return [...inbox];
            case 'ackPending':
              final ids = ((call.arguments as Map)['ids'] as List)
                  .cast<String>();
              acked.addAll(ids);
              inbox.removeWhere((e) => ids.contains(e['id']));
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
  });

  Future<(LocalPulseRepository, CaptureService)> open() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalog = CatalogService(
      db: db,
      bundled: () async =>
          File('test/fixtures/catalog/cards_small.json').readAsStringSync(),
    );
    await catalog.loadBundled();
    final pipeline = IngestPipeline(db, clock: () => now);
    addTearDown(pipeline.dispose);
    final repo = LocalPulseRepository(
      db: db,
      catalog: catalog,
      pipeline: pipeline,
      clock: () => now,
    );
    await repo.addCard(
      catalogId: 'emirates-nbd-skywards-infinite',
      last4: '1234',
      limit: 20000,
    );
    final kv = MemoryKvStore();
    final service = CaptureService(
      platform: AppleInboxCapturePlatform(),
      queue: IngestQueue(
        store: kv,
        sender: localIngestSender(pipeline),
        clock: () => now,
      ),
      kv: kv,
      analytics: NoopAnalytics(),
      clock: () => now,
    );
    return (repo, service);
  }

  Map<String, Object?> tap(String id, {int at = 0}) => {
    'id': id,
    'amount': 'AED 64.50',
    'merchant': 'SPINNEYS',
    'card': 'Emirates NBD',
    'ts': ts + at,
  };

  Map<String, Object?> sms(String id, {int at = 0}) => {
    'id': id,
    'kind': 'sms',
    'body':
        'Purchase of AED 64.50 with Credit Card ending 1234 at SPINNEYS, '
        'DUBAI. Avl Cr. Limit is AED 14,935.50',
    'ts': ts + at,
  };

  test('a Wallet tap is logged once; a second read of the inbox adds nothing; '
      'the bank text for it later merges in', () async {
    final (repo, service) = await open();
    inbox.add(tap('w1'));
    await service.drain();
    var txs = await repo.transactions();
    expect(txs, hasLength(1), reason: 'the tap is logged');
    expect(txs.single.amount, 64.5);
    expect(acked, contains('w1'), reason: 'the inbox item is cleared');

    // The phone hands the same item over again (ack lost, app restarted).
    inbox.add(tap('w1'));
    await service.drain();
    expect(await repo.transactions(), hasLength(1), reason: 'replayed tap');

    // A minute later the bank's text for the same payment arrives.
    inbox.add(sms('s1', at: 60));
    await service.drain();
    txs = await repo.transactions();
    expect(
      txs,
      hasLength(1),
      reason:
          'tap + text must be one payment: '
          '${txs.map((t) => '${t.merchant} ${t.amount} ${t.source}').join(' | ')}',
    );
  });

  test('text first, Wallet tap after: still one payment', () async {
    final (repo, service) = await open();
    inbox.add(sms('s1'));
    await service.drain();
    expect(await repo.transactions(), hasLength(1));
    inbox.add(tap('w1', at: 25));
    await service.drain();
    final txs = await repo.transactions();
    expect(
      txs,
      hasLength(1),
      reason: txs.map((t) => '${t.merchant} ${t.amount}').join(' | '),
    );
  });

  test(
    'two real taps at the same shop and price, an hour apart, stay two',
    () async {
      final (repo, service) = await open();
      inbox.add(tap('w1'));
      await service.drain();
      inbox.add(tap('w2', at: 3600));
      await service.drain();
      expect(await repo.transactions(), hasLength(2));
    },
  );
}
