import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';

/// Real end-to-end capture flows against the on-device pipeline and an
/// in-memory ledger: a message goes in, the ledger rows come out.
void main() {
  late PulseDatabase db;
  late IngestPipeline pipeline;
  late LocalPulseRepository repo;
  final base = DateTime.utc(2026, 12, 2, 6, 0);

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
    pipeline = IngestPipeline(db, clock: () => base);
    addTearDown(pipeline.dispose);
    repo = LocalPulseRepository(
      db: db,
      catalog: catalog,
      pipeline: pipeline,
      clock: () => base,
    );
    await repo.addCard(
      catalogId: 'emirates-nbd-skywards-infinite',
      last4: '1234',
      limit: 20000,
    );
  });

  Future<IngestOutcome> sms(
    String text,
    DateTime at, {
    String sender = 'ENBD',
  }) => pipeline.ingest(
    IngestInput(
      channel: TxnSource.sms,
      rawText: text,
      sender: sender,
      receivedAt: at,
    ),
  );
  Future<List<TxRow>> rows() =>
      (db.select(db.transactions)..where((t) => t.deletedAt.isNull())).get();

  const noon =
      'Purchase of AED 120.00 with Credit Card ending 1234 at NOON.COM, DUBAI. Avl Cr. Limit is AED 15,000.00';

  test(
    'saved-card online purchase (noon) is logged once with its merchant',
    () async {
      final o = await sms(noon, base);
      expect(o.status, IngestStatus.stored);
      final r = await rows();
      expect(r, hasLength(1));
      expect(r.single.amountMinor, 12000);
      expect(r.single.direction, 'debit');
      expect((r.single.merchantRaw ?? '').toLowerCase(), contains('noon'));
    },
  );

  test(
    'SMS, then the Apple Pay Shortcut, then a notification: one row',
    () async {
      await sms(noon, base);
      final tap = await pipeline.ingest(
        IngestInput(
          channel: TxnSource.appleShortcut,
          receivedAt: base.add(const Duration(minutes: 1)),
          institution: 'enbd',
          fields: const IngestFields(
            amountMinor: 12000,
            currency: 'AED',
            direction: 'debit',
            merchant: 'Noon',
            last4: '1234',
          ),
        ),
      );
      expect(tap.status, IngestStatus.merged);
      final note = await pipeline.ingest(
        IngestInput(
          channel: TxnSource.notification,
          rawText: noon,
          sender: 'ENBD',
          receivedAt: base.add(const Duration(minutes: 2)),
        ),
      );
      expect(note.status, IngestStatus.merged);
      final r = await rows();
      expect(r, hasLength(1));
      expect((jsonDecode(r.single.sources) as List).toSet(), {
        'sms',
        'apple_shortcut',
        'notification',
      });
    },
  );

  test('Shortcut first, SMS later: one row', () async {
    await pipeline.ingest(
      IngestInput(
        channel: TxnSource.appleShortcut,
        receivedAt: base,
        institution: 'enbd',
        fields: const IngestFields(
          amountMinor: 12000,
          currency: 'AED',
          direction: 'debit',
          merchant: 'Noon',
          last4: '1234',
        ),
      ),
    );
    final o = await sms(noon, base.add(const Duration(minutes: 3)));
    expect(o.status, IngestStatus.merged);
    expect(await rows(), hasLength(1));
  });

  test('the phone delivering one SMS twice is one row', () async {
    await sms(noon, base);
    final again = await sms(noon, base.add(const Duration(seconds: 20)));
    expect(again.status, IngestStatus.duplicate);
    expect(await rows(), hasLength(1));
  });

  test('two real identical coffees ten minutes apart stay two rows', () async {
    // The second coffee lowers the limit; an identical text with the same
    // limit within the hour is the bank resending the first (batch 8).
    await sms(
      'Purchase of AED 12.00 with Credit Card ending 1234 at STARBUCKS, DUBAI. Avl Cr. Limit is AED 15,000.00',
      base,
    );
    await sms(
      'Purchase of AED 12.00 with Credit Card ending 1234 at STARBUCKS, DUBAI. Avl Cr. Limit is AED 14,988.00',
      base.add(const Duration(minutes: 10)),
    );
    expect(await rows(), hasLength(2));
  });

  test('a plain coffee text with no stamp ten minutes apart stays two', () async {
    const t =
        'Purchase of AED 12.00 with Credit Card ending 1234 at STARBUCKS, DUBAI.';
    await sms(t, base);
    await sms(t, base.add(const Duration(minutes: 10)));
    expect(await rows(), hasLength(2));
  });

  test('junk never reaches the ledger', () async {
    for (final j in [
      (
        'Etisalat',
        'Your Etisalat balance is AED 4.50. Recharge AED 50 and get 100% bonus data.',
      ),
      (
        'ENBD',
        'Get AED 100 off at Noon when you pay with your Emirates NBD card. T&Cs apply.',
      ),
      (
        'ENBD',
        'Your OTP for the purchase of AED 120.00 at NOON.COM is 482910. Do not share.',
      ),
      (
        'ENBD',
        'Your transaction of AED 120.00 on Credit Card ending 1234 at NOON.COM was declined.',
      ),
      (
        'ENBD',
        'Your Emirates NBD Credit Card statement is ready. Minimum payment AED 100.00 due by 20 Dec.',
      ),
      ('Talabat', 'Payment of AED 60.00 received for order #99213.'),
    ]) {
      final o = await sms(j.$2, base, sender: j.$1);
      expect(o.status, isNot(IngestStatus.stored), reason: j.$2);
    }
    expect(await rows(), isEmpty);
  });

  test('a refund is stored as a credit, not as spend', () async {
    await sms(noon, base);
    await sms(
      'Refund of AED 120.00 to card ending 1234 from NOON.COM',
      base.add(const Duration(days: 2)),
    );
    final r = await rows()
      ..sort((a, b) => a.postedAt.compareTo(b.postedAt));
    expect(r.map((e) => e.direction), ['debit', 'credit']);
  });

  test(
    'a refund is tagged so the budget can net it against the spend',
    () async {
      await sms(noon, base);
      await sms(
        'Refund of AED 120.00 to card ending 1234 from NOON.COM',
        base.add(const Duration(days: 1)),
      );
      final credit = (await rows()).firstWhere((t) => t.direction == 'credit');
      expect(jsonDecode(credit.tags) as List, contains('refund'));
    },
  );

  test('a refund nets against the spend in the budget', () async {
    await sms(noon, base);
    expect((await repo.budgetOverview()).spent, 120);
    await sms(
      'Refund of AED 120.00 to card ending 1234 from NOON.COM',
      base.add(const Duration(minutes: 5)),
    );
    expect((await repo.budgetOverview()).spent, 0);
  });
}
