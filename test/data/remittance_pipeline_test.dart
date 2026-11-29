import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/types.dart' show TxnSource;
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/local/remittance_store.dart';

void main() {
  final now = DateTime.utc(2026, 11, 28, 8);
  late PulseDatabase db;
  late IngestPipeline pipeline;
  var n = 0;

  Future<void> rate(double aedPerInr, {DateTime? at, String? source}) => db
      .into(db.priceCache)
      .insertOnConflictUpdate(
        PriceCacheCompanion.insert(
          symbol: 'FX_INR_AED',
          price: aedPerInr,
          source: Value(source ?? 'open.er-api.com'),
          status: const Value('live'),
          fetchedAt: at ?? now,
        ),
      );

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalog = CatalogService(
      db: db,
      bundled: () async => File('assets/catalog/cards.json').readAsStringSync(),
    );
    await catalog.loadBundled();
    pipeline = IngestPipeline(db, clock: () => now);
    addTearDown(pipeline.dispose);
    final repo = LocalPulseRepository(
      db: db,
      catalog: catalog,
      pipeline: pipeline,
      clock: () => now,
    );
    await repo.addCard(catalogId: 'sib-cashback', last4: '1111', limit: 20000);
  });

  Future<IngestOutcome> sent(
    int minor,
    String merchant, {
    String? text,
    Duration after = Duration.zero,
  }) => pipeline.ingest(
    IngestInput(
      channel: TxnSource.sms,
      externalId: 'r${n++}',
      receivedAt: now.add(after),
      rawText: text,
      fields: IngestFields(
        amountMinor: minor,
        merchant: merchant,
        last4: '1111',
        direction: 'debit',
        postedAt: now.add(after),
      ),
    ),
  );

  List<String> tagsOf(TxRow t) => [
    for (final x in jsonDecode(t.tags) as List) '$x',
  ];

  test(
    'a captured Al Ansari transfer is tagged with what the SMS said',
    () async {
      await rate(0.0425);
      await sent(
        121500,
        'AL ANSARI EXCHANGE',
        text:
            'AED 1,215.00 sent. Beneficiary gets INR 27,500.00. Fee AED 15.00',
      );
      final list = await loadRemittances(db);
      expect(list, hasLength(1));
      final e = list.single;
      expect(e.providerId, 'al_ansari');
      expect(e.currency, 'INR');
      expect(e.destMinor, 2750000);
      expect(e.feeMinor, 1500);
      expect(e.midAedPerUnit, 0.0425);
      expect(e.cost!.totalMinor, 4625);
      // Budget treatment is unchanged: still an ordinary debit.
      final row = (await db.select(db.transactions).get()).single;
      expect(row.excludeFromBudget, isFalse);
    },
  );

  test('no fresh live rate means no mid-market comparison is saved', () async {
    // Demo values and old caches never count.
    await rate(0.0425, source: 'bundled demo value');
    await sent(100000, 'WISE', text: 'Sent INR 22,000');
    expect((await loadRemittances(db)).single.midAedPerUnit, isNull);

    await rate(0.0425, at: now.subtract(const Duration(days: 9)));
    await sent(
      100000,
      'WISE',
      text: 'Sent INR 22,000',
      after: const Duration(minutes: 5),
    );
    final all = await loadRemittances(db);
    expect(all.every((e) => e.midAedPerUnit == null), isTrue);
  });

  test('a card purchase is not a remittance', () async {
    await sent(4500, 'CARREFOUR');
    expect(await loadRemittances(db), isEmpty);
  });

  test(
    'typing what arrived adds the comparison; unflag removes the tags',
    () async {
      await rate(0.0425);
      await sent(100000, 'WISE');
      var e = (await loadRemittances(db)).single;
      expect(e.currency, isNull);
      await setRemittanceDetails(
        db,
        e.id,
        currency: 'inr',
        destMinor: 2300000,
        feeMinor: 500,
        now: now,
      );
      e = (await loadRemittances(db)).single;
      expect(e.currency, 'INR');
      expect(e.cost, isNotNull);
      await unflagRemittance(db, e.id);
      expect(await loadRemittances(db), isEmpty);
      final row = (await db.select(db.transactions).get()).single;
      expect(tagsOf(row).where((t) => t.startsWith('rem')), isEmpty);
    },
  );

  test('marking a payment as sent home by hand files it under Other', () async {
    await sent(30000, 'SOME CORNER SHOP');
    final id = (await db.select(db.transactions).get()).single.id;
    expect(await loadRemittances(db), isEmpty);
    expect(await flagRemittance(db, id, now: now), isTrue);
    final e = (await loadRemittances(db)).single;
    expect(e.providerId, 'other');
    expect(e.provider.name, 'Other');
    expect(e.destMinor, isNull);
    // Flagging twice changes nothing; undo takes it out again.
    expect(await flagRemittance(db, id, now: now), isTrue);
    expect(await loadRemittances(db), hasLength(1));
    await unflagRemittance(db, id);
    expect(await loadRemittances(db), isEmpty);
  });

  test('a manual flag still reads a known service from the line', () async {
    await rate(0.0425);
    await sent(100000, 'WISE', text: 'Sent INR 22,000');
    final id = (await db.select(db.transactions).get()).single.id;
    await unflagRemittance(db, id);
    await flagRemittance(db, id, text: 'Sent INR 22,000', now: now);
    final e = (await loadRemittances(db)).single;
    expect(e.providerId, 'wise');
    expect(e.destMinor, 2200000);
  });

  test('income and own transfers cannot be marked', () async {
    await pipeline.ingest(
      IngestInput(
        channel: TxnSource.sms,
        externalId: 'in1',
        receivedAt: now,
        fields: IngestFields(
          amountMinor: 500000,
          merchant: 'SALARY',
          last4: '1111',
          direction: 'credit',
          postedAt: now,
        ),
      ),
    );
    final id = (await db.select(db.transactions).get()).single.id;
    expect(await flagRemittance(db, id), isFalse);
  });
}
