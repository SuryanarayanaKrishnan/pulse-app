import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/apple_shortcut.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/providers.dart';

import '../../flows/flow_harness.dart';

/// #580 end to end on the real provider graph: with INR at home, what is
/// captured with no currency books in rupees; a UAE bank's text still books
/// dirhams; dedupe matches a row's own currency. With AED at home nothing
/// changes. Synthetic data only.
void main() {
  final at = dubai(2026, 12, 20, 10);

  Future<Flow> open(HomeCurrency home) async {
    final kv = MemoryKvStore();
    final f = await Flow.open(
      now: at,
      payday: 25,
      overrides: [kvStoreProvider.overrideWithValue(kv)],
    );
    await f.c.read(homeCurrencyProvider.notifier).set(home);
    return f;
  }

  Future<List<TxRow>> rows(Flow f) =>
      (f.db.select(f.db.transactions)
            ..where((t) => t.deletedAt.isNull())
            ..orderBy([(t) => OrderingTerm.asc(t.postedAt)]))
          .get();

  IngestPipeline pipeline(Flow f) => f.c.read(ingestPipelineProvider)!;

  /// The Wallet Shortcut handing over a payment, through the real queue.
  Future<void> tap(Flow f, Map<String, String> q) async {
    final tx = ShortcutTransaction.tryParse(
      Uri(scheme: 'pulse', host: 'ingest', queryParameters: q),
      now: at,
      fallbackCurrency: f.c.read(homeCurrencyProvider).code,
    )!;
    final queue = f.c.read(ingestQueueProvider);
    await queue.enqueue(tx.toPending(at));
    await queue.flush();
    f.refresh();
  }

  final ts = '${at.millisecondsSinceEpoch ~/ 1000}';

  group('INR at home', () {
    test('the pipeline the app builds knows the home currency', () async {
      final f = await open(HomeCurrency.inr);
      expect(pipeline(f).homeCurrency, 'INR');
    });

    test('quick add books rupees', () async {
      final f = await open(HomeCurrency.inr);
      await f.spend('Chai Point', 500, 'dining');
      final r = (await rows(f)).single;
      expect(r.currency, 'INR');
      expect(r.amountMinor, 50000);
    });

    test('an Apple Pay Shortcut with no currency books INR', () async {
      final f = await open(HomeCurrency.inr);
      await tap(f, {'amount': '500', 'merchant': 'Chai Point', 'ts': ts});
      final r = (await rows(f)).single;
      expect(r.currency, 'INR');
      expect(r.amountMinor, 50000);
      expect(r.source, TxnSource.appleShortcut.wire);
    });

    test('a Shortcut that names AED still books AED', () async {
      final f = await open(HomeCurrency.inr);
      await tap(f, {'amount': 'AED 45', 'merchant': 'Cafe', 'ts': ts});
      expect((await rows(f)).single.currency, 'AED');
    });

    test('a UAE bank text still books AED', () async {
      final f = await open(HomeCurrency.inr);
      await f.repo.addCard(
        catalogId: 'enbd-darna-visa-signature',
        last4: '1234',
        limit: 20000,
      );
      await pipeline(f).ingest(
        IngestInput(
          channel: TxnSource.sms,
          sender: 'EmiratesNBD',
          receivedAt: at,
          rawText:
              'Purchase of AED 64.50 with Credit Card ending 1234 at '
              'SPINNEYS, DUBAI. Avl Cr. Limit is AED 14,935.50',
        ),
      );
      final r = (await rows(f)).single;
      expect(r.currency, 'AED');
      expect(r.amountMinor, 6450);
    });

    test('captured fields from a UAE bank with no currency book AED', () async {
      final f = await open(HomeCurrency.inr);
      await pipeline(f).ingest(
        IngestInput(
          channel: TxnSource.notification,
          institution: 'enbd',
          receivedAt: at,
          externalId: 'n1',
          fields: IngestFields(amountMinor: 2000, merchant: 'Cafe'),
        ),
      );
      expect((await rows(f)).single.currency, 'AED');
    });

    test('the same tap handed over twice is one payment', () async {
      final f = await open(HomeCurrency.inr);
      final q = {'amount': '500', 'merchant': 'Chai Point', 'ts': ts};
      await tap(f, q);
      await tap(f, q);
      final all = await rows(f);
      expect(all, hasLength(1));
      expect(all.single.currency, 'INR');
    });

    test('typed in after the tap: one payment, the tap kept', () async {
      final f = await open(HomeCurrency.inr);
      await tap(f, {'amount': '500', 'merchant': 'Chai Point', 'ts': ts});
      await f.spend('Chai Point', 500, 'dining', at: at);
      final all = await rows(f);
      expect(all, hasLength(1), reason: 'two identical INR captures, one row');
      expect(all.single.currency, 'INR');
      expect(all.single.sources, contains('manual'));
    });

    test(
      'an AED tap and a rupee quick add of the same number stay two',
      () async {
        final f = await open(HomeCurrency.inr);
        await tap(f, {'amount': 'AED 500', 'merchant': 'Chai Point', 'ts': ts});
        await f.spend('Chai Point', 500, 'dining', at: at);
        final all = await rows(f);
        expect(all.map((r) => r.currency).toSet(), {'AED', 'INR'});
      },
    );

    test('editing a rupee payment keeps it in rupees', () async {
      final f = await open(HomeCurrency.inr);
      final t = await f.spend('Chai Point', 500, 'dining');
      await f.repo.editTransaction(t.id, amount: 450);
      final r = (await rows(f)).single;
      expect(r.currency, 'INR');
      expect(r.amountMinor, 45000);
      // Only the name changed: amount and currency untouched.
      await f.repo.editTransaction(t.id, merchant: 'Chai Point Koramangala');
      expect((await rows(f)).single.currency, 'INR');
    });

    test('a currency picked while editing is the one kept', () async {
      final f = await open(HomeCurrency.inr);
      await tap(f, {'amount': 'AED 45', 'merchant': 'Cafe', 'ts': ts});
      final id = (await rows(f)).single.id;
      final repo = f.repo as LocalPulseRepository;
      await repo.editTransaction(id, amount: 40, currency: 'AED');
      final r = (await rows(f)).single;
      expect(r.currency, 'AED');
      expect(r.amountMinor, 4000);
    });
  });

  group('AED at home: as before', () {
    test('quick add, a Shortcut with no currency and dedupe are AED', () async {
      final f = await open(HomeCurrency.aed);
      expect(pipeline(f).homeCurrency, 'AED');
      await tap(f, {'amount': '45', 'merchant': 'Cafe', 'ts': ts});
      await f.spend('Cafe', 45, 'dining', at: at);
      final all = await rows(f);
      expect(all, hasLength(1));
      expect(all.single.currency, 'AED');
      expect(all.single.amountMinor, 4500);
    });

    test('editing the amount of a foreign payment makes it AED', () async {
      final f = await open(HomeCurrency.aed);
      await tap(f, {'amount': 'USD 20', 'merchant': 'Web Shop', 'ts': ts});
      final id = (await rows(f)).single.id;
      expect((await rows(f)).single.currency, 'USD');
      await f.repo.editTransaction(id, amount: 74);
      final r = (await rows(f)).single;
      expect(r.currency, 'AED');
      expect(r.amountMinor, 7400);
    });
  });
}
