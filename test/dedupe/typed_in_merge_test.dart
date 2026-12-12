import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/link_replay.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/models.dart';

/// Muse #276: a payment typed in, said by voice or added in chat, and the
/// bank text or wallet tap for the same payment, stay one payment.
/// Muse #277: a no-ts wallet link opened again stays one payment.
final _now = DateTime.utc(2026, 3, 12, 10); // 2 PM in Dubai

void main() {
  late PulseDatabase db;
  late IngestPipeline pipeline;
  late LocalPulseRepository repo;
  var n = 0;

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
    pipeline = IngestPipeline(db, clock: () => _now);
    addTearDown(pipeline.dispose);
    repo = LocalPulseRepository(
      db: db,
      catalog: catalog,
      pipeline: pipeline,
      clock: () => _now,
    );
  });

  Future<IngestOutcome> sms(String merchant, String amount, DateTime when) =>
      pipeline.ingest(
        IngestInput(
          channel: TxnSource.sms,
          sender: 'ENBD',
          rawText:
              'Purchase of AED $amount with Credit Card ending 1234 at '
              '$merchant, DUBAI.',
          receivedAt: when,
        ),
      );

  Future<IngestOutcome> tap(String merchant, String amount, DateTime when) =>
      pipeline.ingest(
        IngestInput(
          channel: TxnSource.appleShortcut,
          fields: IngestFields(
            amountMinor: (double.parse(amount) * 100).round(),
            merchant: merchant,
            last4: '1234',
            postedAt: when,
          ),
          receivedAt: when,
          externalId: 'tap${n++}',
        ),
      );

  Future<Transaction> typed(
    String merchant,
    double amount, {
    DateTime? date,
    SpendCategory category = SpendCategory.dining,
    String? note,
  }) => repo.addManualTransaction(
    merchant: merchant,
    amount: amount,
    category: category,
    date: date,
    note: note,
  );

  Future<List<TxRow>> rows() =>
      (db.select(db.transactions)..where((t) => t.deletedAt.isNull())).get();

  group('typed in first, bank text later', () {
    test('voice or typed coffee, then the text for it: one payment', () async {
      await typed(
        'Starbucks',
        18,
        date: _now.subtract(const Duration(hours: 1)),
      );
      final out = await sms('STARBUCKS MALL OF THE EMIRATES', '18.00', _now);
      expect(out.isNew, isFalse);
      final all = await rows();
      expect(all, hasLength(1));
      expect(all.single.sources, contains('manual'));
      expect(all.single.sources, contains('sms'));
    });

    test('typed in yesterday, text arrives late: one payment', () async {
      // Typed in at 9 PM yesterday in Dubai, the text read the next
      // afternoon but stamped 10 PM yesterday: the same day, so one payment.
      await typed('Carrefour', 45, date: DateTime.utc(2026, 3, 11, 17));
      final out = await sms(
        'CARREFOUR',
        '45.00',
        DateTime.utc(2026, 3, 11, 18),
      );
      expect(out.isNew, isFalse);
      expect(await rows(), hasLength(1));
    });

    test('a different shop at the same price stays two', () async {
      await typed('Starbucks', 18);
      await sms('CAFE NERO', '18.00', _now);
      expect(await rows(), hasLength(2));
    });

    test(
      'two coffees typed in, one text: never guessed, stays three',
      () async {
        await typed('Starbucks', 18);
        await typed('Starbucks', 18);
        await sms('STARBUCKS', '18.00', _now);
        expect(await rows(), hasLength(3));
      },
    );

    test('a wallet tap folds into an entry added in chat', () async {
      await typed('Noon', 120);
      final out = await tap('Noon', '120.00', _now);
      expect(out.isNew, isFalse);
      expect(await rows(), hasLength(1));
    });
  });

  group('bank text first, typed in later', () {
    test('the text came in, then the same payment typed: one row', () async {
      await sms('STARBUCKS MALL OF THE EMIRATES', '18.00', _now);
      final t = await typed('Starbucks', 18, note: 'with Sam');
      final all = await rows();
      expect(all, hasLength(1));
      expect(t.id, all.single.id);
      expect(
        all.single.sources,
        allOf(contains('"sms"'), contains('"manual"')),
      );
      expect(all.single.notes, 'with Sam');
      expect(all.single.reviewed, isTrue);
    });

    test('another shop typed at the same price is a new payment', () async {
      await sms('STARBUCKS', '18.00', _now);
      await typed('Shawarma House', 18);
      expect(await rows(), hasLength(2));
    });

    test('two texts for the same price and shop: typed one is new', () async {
      await sms('STARBUCKS', '18.00', _now.subtract(const Duration(hours: 2)));
      await sms('STARBUCKS', '18.00', _now);
      await typed('Starbucks', 18);
      expect(await rows(), hasLength(3));
    });

    test('typing the same payment twice does not fold the second', () async {
      await sms('STARBUCKS', '18.00', _now);
      await typed('Starbucks', 18);
      await typed('Starbucks', 18);
      expect(await rows(), hasLength(2));
    });

    test('a text on another day stays separate', () async {
      await sms('STARBUCKS', '18.00', _now.subtract(const Duration(days: 1)));
      await typed('Starbucks', 18);
      expect(await rows(), hasLength(2));
    });
  });

  group('a wallet link with no time opened again (Muse #277)', () {
    final params = {'amount': '50', 'merchant': 'Noon'};

    test('opened again two minutes later keeps the first time', () async {
      final guard = LinkReplayGuard(MemoryKvStore());
      final first = await guard.timeFor(params, _now);
      final again = await guard.timeFor(
        params,
        _now.add(const Duration(minutes: 2)),
      );
      expect(again, first);
    });

    test('after the window it is a new payment', () async {
      final guard = LinkReplayGuard(MemoryKvStore());
      await guard.timeFor(params, _now);
      final later = _now.add(const Duration(minutes: 11));
      expect(await guard.timeFor(params, later), later);
    });

    test('a refund link is not the purchase', () async {
      final guard = LinkReplayGuard(MemoryKvStore());
      await guard.timeFor(params, _now);
      final at = _now.add(const Duration(minutes: 1));
      expect(await guard.timeFor({...params, 'direction': 'credit'}, at), at);
    });

    test('kept across a restart of the app', () async {
      final kv = MemoryKvStore();
      final first = await LinkReplayGuard(kv).timeFor(params, _now);
      final again = await LinkReplayGuard(kv)
          .timeFor(params, _now.add(const Duration(minutes: 3)));
      expect(again, first);
    });
  });
}
