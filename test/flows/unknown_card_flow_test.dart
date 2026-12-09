import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';

/// A bank alert for a card or account the person has not added yet. It must
/// show at once (never parked out of sight), but it must not pretend to be a
/// credit card or a bank balance until the person adds the real one: no card
/// dues, no card in Your cards, no account in net worth. When the real card
/// is added at the same bank its payments move onto it; a card with the same
/// digits at another bank does not take them.
void main() {
  final now = DateTime.utc(2026, 12, 2, 8);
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

  Future<IngestOutcome> sms(String text, String sender, String id) =>
      pipeline.ingest(
        IngestInput(
          channel: TxnSource.sms,
          rawText: text,
          sender: sender,
          externalId: id,
          receivedAt: now.subtract(const Duration(hours: 1)),
        ),
      );

  test(
    'an account debit with unknown digits shows, but is no card and no balance',
    () async {
      final before = await repo.safeToSpend();
      final o = await sms(
        'Your A/C XXX5678 has been debited with AED 250.00 at DEWA on 02/12/2026.',
        'ENBD',
        'acct1',
      );
      expect(o.status, IngestStatus.stored);
      expect(await repo.transactions(), hasLength(1));
      expect(await repo.myCards(), isEmpty);
      expect(await repo.bankAccounts(), isEmpty);
      final after = await repo.safeToSpend();
      expect(after.cardDues, before.cardDues);
      final acct = (await db.select(db.accounts).get()).single;
      expect(acct.type, IngestPipeline.unconfirmedType);
      expect(acct.name, 'Account ending 5678');
    },
  );

  test('a card alert with unknown digits moves onto the card once added', () async {
    await sms(
      'Purchase of AED 120.00 with Credit Card ending 1234 at NOON.COM, DUBAI.',
      'ENBD',
      'c1',
    );
    expect(await repo.myCards(), isEmpty);
    final card = await repo.addCard(
      catalogId: 'emirates-nbd-skywards-infinite',
      last4: '1234',
    );
    final rows = await db.select(db.transactions).get();
    expect(rows.single.accountId, card.id);
    final live = await (db.select(
      db.accounts,
    )..where((a) => a.deletedAt.isNull())).get();
    expect(live.where(IngestPipeline.isAutoCard), isEmpty);
  });

  test('same digits at another bank do not take the payments', () async {
    await sms(
      'Purchase of AED 120.00 with Credit Card ending 1234 at NOON.COM, DUBAI.',
      'ENBD',
      'c1',
    );
    final mashreq = await repo.addCard(
      catalogId: 'mashreq-cashback-credit-card',
      last4: '1234',
    );
    final rows = await db.select(db.transactions).get();
    expect(rows.single.accountId, isNot(mashreq.id));
    expect(await repo.transactions(), hasLength(1));
  });
}
