import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart' show pdfrxInitialize;
import 'package:pulse/core/engine/types.dart' show TxnSource;
import 'package:pulse/data/local/card_assign.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/statement_service.dart';
import 'package:pulse/data/statement_password_store.dart';

/// The card is optional: a statement Pulse cannot place still lands, and the
/// person sets the card per payment, for many at once, or for the statement.
void main() {
  late PulseDatabase db;
  late IngestPipeline pipeline;
  late LocalStatementService svc;

  Uint8List csv(List<String> rows, {String account = 'XXXX5678'}) =>
      utf8.encode(
        'Sample Bank - Account statement\nAccount Number,$account\n\n'
        'Date,Description,Debit,Credit,Balance\n${rows.join('\n')}\n',
      );
  const rows = [
    '03/03/2026,Carrefour Marina,120.50,,5879.50',
    '05/03/2026,Careem Ride,35.00,,5844.50',
    '09/03/2026,Netflix,55.00,,5789.50',
  ];

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    pipeline = IngestPipeline(db, clock: () => DateTime.utc(2026, 3, 20));
    addTearDown(pipeline.dispose);
    svc = LocalStatementService(
      db: db,
      passwords: MemoryStatementPasswordStore(),
      extractor: const PdfrxTextExtractor(initialize: pdfrxInitialize),
      pipeline: pipeline,
    );
    // A real card with no digits yet: the one the person will pick.
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            id: 'mine',
            type: 'credit_card',
            name: 'My card',
          ),
        );
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            id: 'other',
            type: 'credit_card',
            name: 'Other card',
            last4: const Value('9999'),
          ),
        );
  });

  Future<List<TxRow>> live() =>
      (db.select(db.transactions)..where((t) => t.deletedAt.isNull())).get();
  Future<AccountRow> account(String id) =>
      (db.select(db.accounts)..where((a) => a.id.equals(id))).getSingle();

  test('an unplaced statement lands on a placeholder and says so', () async {
    final up = await svc.upload(bytes: csv(rows), filename: 'march.csv');
    expect(up.lines?.created, 3);
    expect(up.lines?.onPlaceholder, isTrue);
    final txs = await live();
    final holder = await account(txs.first.accountId);
    expect(holder.type, 'unconfirmed');
    expect(holder.last4, '5678');
    expect((await svc.statements()).single.cardNotSet, isTrue);
  });

  test('setting the statement card moves its payments and digits', () async {
    final up = await svc.upload(bytes: csv(rows), filename: 'march.csv');
    final holderId = (await live()).first.accountId;
    final n = await setStatementAccount(
      db,
      pipeline,
      statementId: up.id,
      accountId: 'mine',
    );
    expect(n, 3);
    expect((await live()).every((t) => t.accountId == 'mine'), isTrue);
    expect((await account('mine')).last4, '5678');
    expect((await account(holderId)).deletedAt, isNotNull);
    expect((await svc.statements()).single.cardNotSet, isFalse);

    // The next alert with those digits goes straight to the card.
    await pipeline.ingest(
      IngestInput(
        channel: TxnSource.sms,
        externalId: 'sms-later',
        receivedAt: DateTime.utc(2026, 3, 19, 10),
        fields: IngestFields(
          amountMinor: 4200,
          merchant: 'EXAMPLE CAFE',
          last4: '5678',
          direction: 'debit',
          postedAt: DateTime.utc(2026, 3, 19, 10),
        ),
      ),
    );
    final cafe = (await live()).firstWhere(
      (t) => (t.merchantRaw ?? '').contains('EXAMPLE CAFE'),
    );
    expect(cafe.accountId, 'mine');
  });

  test(
    'a card that already has digits takes only the chosen payments',
    () async {
      await svc.upload(bytes: csv(rows), filename: 'march.csv');
      final txs = await live();
      final pick = txs.firstWhere(
        (t) => (t.merchantRaw ?? '').contains('Netflix'),
      );
      final n = await movePaymentsToAccount(
        db,
        pipeline,
        txIds: [pick.id],
        accountId: 'other',
      );
      expect(n, 1);
      final after = await live();
      expect(after.where((t) => t.accountId == 'other'), hasLength(1));
      expect(after.where((t) => t.accountId != 'other'), hasLength(2));
      expect((await account('other')).last4, '9999');
    },
  );

  test('bulk: many payments moved at once, placeholder cleared', () async {
    await svc.upload(bytes: csv(rows), filename: 'march.csv');
    final txs = await live();
    final holderId = txs.first.accountId;
    final n = await movePaymentsToAccount(
      db,
      pipeline,
      txIds: [for (final t in txs) t.id],
      accountId: 'other',
    );
    expect(n, 3);
    expect((await live()).every((t) => t.accountId == 'other'), isTrue);
    expect((await account(holderId)).deletedAt, isNotNull);
  });

  test('reading the same statement again adds nothing', () async {
    final up = await svc.upload(bytes: csv(rows), filename: 'march.csv');
    await setStatementAccount(
      db,
      pipeline,
      statementId: up.id,
      accountId: 'mine',
    );
    final again = await svc.upload(bytes: csv(rows), filename: 'march.csv');
    expect(again.duplicate, isTrue);
    expect(await live(), hasLength(3));
  });

  test(
    'a two-account PDF (Mashreq NEO layout) adds every payment once',
    () async {
      final bytes = File('test/fixtures/statements/mashreq_neo_synthetic.pdf')
          .readAsBytesSync();
      final up = await svc.upload(bytes: bytes, filename: 'neo.pdf');
      expect(up.lines?.created, 13);
      expect(up.lines?.onPlaceholder, isTrue);
      final sts = await svc.statements();
      expect(sts, hasLength(2));
      expect(sts.map((s) => s.accountLabel).toSet(), {
        'Mashreq ····1111',
        'Mashreq ····2222',
      });
      expect(await live(), hasLength(13));
      final again = await svc.upload(bytes: bytes, filename: 'neo.pdf');
      expect(again.duplicate, isTrue);
      expect(await live(), hasLength(13));
    },
  );
}
