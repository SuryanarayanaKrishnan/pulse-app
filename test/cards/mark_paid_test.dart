import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/local/card_dues_store.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';

/// A card bill marked paid by hand and the bank's own text or email for it
/// stay one payment, whichever comes first.
void main() {
  late PulseDatabase db;
  late IngestPipeline pipeline;
  late LocalPulseRepository repo;
  late String cardId;
  final now = DateTime.utc(2026, 3, 12, 8);

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = PulseDatabase(NativeDatabase.memory());
    final catalog = CatalogService(
      db: db,
      bundled: () async =>
          File('test/fixtures/catalog/cards_small.json').readAsStringSync(),
    );
    await catalog.loadBundled();
    pipeline = IngestPipeline(db, clock: () => now);
    repo = LocalPulseRepository(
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
    cardId = (await (db.select(
      db.accounts,
    )..where((a) => a.type.equals('credit_card'))).getSingle()).id;
  });

  tearDown(() async {
    pipeline.dispose();
    await db.close();
  });

  Future<List<TxRow>> cardCredits() =>
      (db.select(db.transactions)..where(
            (t) =>
                t.accountId.equals(cardId) &
                t.deletedAt.isNull() &
                t.direction.equals('credit'),
          ))
          .get();

  List<String> sourcesOf(TxRow t) => [
    for (final s in jsonDecode(t.sources) as List) '$s',
  ];

  Future<IngestOutcome> bankSays(
    String amount,
    DateTime at, {
    TxnSource channel = TxnSource.sms,
  }) => pipeline.ingest(
    IngestInput(
      channel: channel,
      sender: 'ENBD',
      institution: 'Emirates NBD',
      externalId: channel == TxnSource.email ? 'gmail:${at.millisecond}' : null,
      rawText:
          'Dear Customer, a payment of AED $amount has been credited to your '
          'Credit Card ending 1234. Thank you.',
      receivedAt: at,
    ),
  );

  test('marked by hand first, then the bank text: one payment', () async {
    final r = await repo.markCardPaid(accountId: cardId, amount: 5000);
    expect(r.alreadyLogged, isFalse);
    final out = await bankSays('5,000.00', now.add(const Duration(days: 1)));
    expect(out.status, IngestStatus.merged);
    expect(out.transactionId, r.transaction.id);
    final rows = await cardCredits();
    expect(rows, hasLength(1));
    expect(sourcesOf(rows.single), ['manual', 'sms']);
    // Still the bill the person logged, not a re-guessed shop.
    expect(rows.single.merchantNormalized, 'Card payment');
  });

  test('marked by hand first, then the bank email: one payment', () async {
    await repo.markCardPaid(
      accountId: cardId,
      amount: 1250.5,
      date: now.subtract(const Duration(days: 2)),
    );
    final out = await bankSays('1,250.50', now, channel: TxnSource.email);
    expect(out.status, IngestStatus.merged);
    final rows = await cardCredits();
    expect(rows, hasLength(1));
    expect(sourcesOf(rows.single), containsAll(['manual', 'email']));
  });

  test('bank text first, then marked by hand: nothing new is added', () async {
    final out = await bankSays(
      '5,000.00',
      now.subtract(const Duration(days: 1)),
    );
    expect(out.status, IngestStatus.stored);
    final r = await repo.markCardPaid(accountId: cardId, amount: 5000);
    expect(r.alreadyLogged, isTrue);
    expect(r.transaction.id, out.transactionId);
    expect(await cardCredits(), hasLength(1));
  });

  test('tapping Mark as paid twice adds one payment', () async {
    final a = await repo.markCardPaid(accountId: cardId, amount: 800);
    final b = await repo.markCardPaid(accountId: cardId, amount: 800);
    expect(b.alreadyLogged, isTrue);
    expect(b.transaction.id, a.transaction.id);
    expect(await cardCredits(), hasLength(1));
  });

  test('a different amount, or far apart, is a second payment', () async {
    await repo.markCardPaid(accountId: cardId, amount: 800);
    final other = await repo.markCardPaid(accountId: cardId, amount: 900);
    expect(other.alreadyLogged, isFalse);
    final out = await bankSays('800.00', now.add(const Duration(days: 9)));
    expect(out.status, IngestStatus.stored);
    expect(await cardCredits(), hasLength(3));
  });

  test(
    'a payment logged by hand is a card bill, not spend or income',
    () async {
      final r = await repo.markCardPaid(accountId: cardId, amount: 300);
      final row = (await cardCredits()).single;
      expect(row.excludeFromBudget, isTrue);
      expect(jsonDecode(row.tags), containsAll(['own_transfer', 'card_bill']));
      expect(r.transaction.category.id, isNotEmpty);
      // The due card counts it as paid.
      expect(
        await paidIntoCard(db, cardId, now.subtract(const Duration(days: 3))),
        30000,
      );
    },
  );

  test('only a card can be marked paid, and only with an amount', () async {
    expect(
      () => repo.markCardPaid(accountId: 'nope', amount: 10),
      throwsA(anything),
    );
    expect(
      () => repo.markCardPaid(accountId: cardId, amount: 0),
      throwsA(anything),
    );
  });
}
