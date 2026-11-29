import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show OrderingTerm, Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart' show pdfrxInitialize;
import 'package:pulse/core/engine/types.dart' show TxnSource;
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/statement_service.dart';
import 'package:pulse/data/statement_password_store.dart';

/// "98% matched, 2 missing, 1 extra" and the one-tap fixes behind it, from a
/// statement read against real captured rows.
void main() {
  late PulseDatabase db;
  late IngestPipeline pipeline;
  late LocalStatementService svc;

  Uint8List csv(List<String> rows) => utf8.encode(
    'Sample Bank - Account statement\nAccount Number,XXXX1234\n\n'
    'Date,Description,Debit,Credit,Balance\n${rows.join('\n')}\n',
  );
  const salary = '01/03/2026,Salary ACME LLC,,5000.00,6000.00';
  const carrefour = '03/03/2026,Carrefour Marina,120.50,,5879.50';
  const careem = '05/03/2026,Careem Ride,35.00,,5844.50';
  const netflix = '20/03/2026,Netflix,55.00,,5789.50';

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    pipeline = IngestPipeline(db, clock: () => DateTime.utc(2026, 4, 1));
    addTearDown(pipeline.dispose);
    svc = LocalStatementService(
      db: db,
      passwords: MemoryStatementPasswordStore(),
      extractor: const PdfrxTextExtractor(initialize: pdfrxInitialize),
      pipeline: pipeline,
    );
    for (final (id, type, last4) in [
      ('bank', 'bank', '1234'),
      ('other', 'credit_card', '9999'),
    ]) {
      await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              id: id,
              type: type,
              name: 'Account $id',
              institution: const Value('Sample Bank'),
              last4: Value(last4),
            ),
          );
    }
  });

  Future<IngestOutcome> sms(
    int minor,
    String merchant,
    DateTime at, {
    String last4 = '1234',
  }) => pipeline.ingest(
    IngestInput(
      channel: TxnSource.sms,
      externalId: 'sms-$minor-${at.millisecondsSinceEpoch}-$last4',
      receivedAt: at,
      fields: IngestFields(
        amountMinor: minor,
        merchant: merchant,
        last4: last4,
        direction: 'debit',
        postedAt: at,
      ),
    ),
  );

  Future<List<TxRow>> live() =>
      (db.select(db.transactions)
            ..where((t) => t.deletedAt.isNull())
            ..orderBy([(t) => OrderingTerm.asc(t.postedAt)]))
          .get();

  test(
    'captured lines match, a missed one is added, a ghost is extra',
    () async {
      await sms(12050, 'CARREFOUR MARINA', DateTime.utc(2026, 3, 3, 14));
      await sms(3500, 'CAREEM', DateTime.utc(2026, 3, 5, 18));
      await sms(5500, 'NETFLIX', DateTime.utc(2026, 3, 20, 9));
      // On the account in the period, but the bank never listed it.
      await sms(77700, 'GHOST SHOP', DateTime.utc(2026, 3, 12, 11));
      // Another account's payment must never count against this statement.
      await sms(1000, 'ELSEWHERE', DateTime.utc(2026, 3, 8, 11), last4: '9999');
      final up = await svc.upload(
        bytes: csv([salary, carrefour, careem, netflix]),
        filename: 'march.csv',
      );
      final rec = await svc.reconciliation(up.id);
      expect(rec.linked, 3);
      expect(rec.added.map((l) => l.description), ['Salary ACME LLC']);
      expect(rec.missing, 1);
      expect(rec.matchedPercent, 75);
      expect(rec.capturedOnly.map((l) => l.description), ['Ghost Shop']);
      expect(rec.extra, 1);
      expect(rec.clean, isFalse);
    },
  );

  test(
    'payments in the last days of the period are not called extra',
    () async {
      await sms(5500, 'NETFLIX', DateTime.utc(2026, 3, 20, 9));
      await sms(9000, 'SHELL', DateTime.utc(2026, 3, 19, 20));
      final up = await svc.upload(
        bytes: csv([carrefour, netflix]),
        filename: 'march.csv',
      );
      final rec = await svc.reconciliation(up.id);
      expect(rec.capturedOnly, isEmpty);
      expect(rec.late.map((l) => l.description), ['Shell']);
    },
  );

  test('Keep stops a captured payment showing as extra', () async {
    await sms(5500, 'NETFLIX', DateTime.utc(2026, 3, 20, 9));
    await sms(77700, 'GHOST SHOP', DateTime.utc(2026, 3, 12, 11));
    final up = await svc.upload(
      bytes: csv([carrefour, netflix]),
      filename: 'march.csv',
    );
    final ghost = (await svc.reconciliation(up.id)).capturedOnly.single;
    await svc.keepCaptured(ghost.transactionId!);
    await svc.keepCaptured(ghost.transactionId!);
    final rec = await svc.reconciliation(up.id);
    expect(rec.capturedOnly, isEmpty);
    expect((await live()).any((t) => t.merchantRaw == 'GHOST SHOP'), isTrue);
  });

  test('Remove (a deleted row) leaves the report clean', () async {
    await sms(5500, 'NETFLIX', DateTime.utc(2026, 3, 20, 9));
    await sms(77700, 'GHOST SHOP', DateTime.utc(2026, 3, 12, 11));
    final up = await svc.upload(
      bytes: csv([carrefour, netflix]),
      filename: 'march.csv',
    );
    final ghost = (await svc.reconciliation(up.id)).capturedOnly.single;
    await (db.update(db.transactions)
          ..where((t) => t.id.equals(ghost.transactionId!)))
        .write(TransactionsCompanion(deletedAt: Value(DateTime.now())));
    final rec = await svc.reconciliation(up.id);
    expect(rec.capturedOnly, isEmpty);
    expect(rec.extra, 0);
  });

  test(
    'a slightly different amount is offered as one purchase, and merges',
    () async {
      await sms(10000, 'AMAZON', DateTime.utc(2026, 3, 4, 10));
      await sms(5500, 'NETFLIX', DateTime.utc(2026, 3, 20, 9));
      final up = await svc.upload(
        bytes: csv([salary, '05/03/2026,AMAZON.AE,103.00,,5000.00', netflix]),
        filename: 'march.csv',
      );
      var rec = await svc.reconciliation(up.id);
      expect(rec.added.map((l) => l.description), [
        'Salary ACME LLC',
        'AMAZON.AE',
      ]);
      expect(rec.capturedOnly.map((l) => l.description), ['Amazon.ae']);
      final m = rec.merges.single;
      await svc.mergeDuplicate(
        capturedId: m.captured.transactionId!,
        statementRowId: m.statementLine.transactionId!,
      );
      rec = await svc.reconciliation(up.id);
      expect(rec.merges, isEmpty);
      expect(rec.added.map((l) => l.description), ['Salary ACME LLC']);
      expect(rec.capturedOnly, isEmpty);
      expect(rec.linked, 2);
      expect(rec.matchedPercent, 67);

      final amazon = (await live()).where((t) => t.amountMinor == 10300).single;
      expect(amazon.source, 'sms');
      expect(amazon.statementLocked, isTrue);
      expect(jsonDecode(amazon.sources), containsAll(['sms', 'statement']));
      expect(await live(), hasLength(3));

      // Reading the statement again must not bring the duplicate back.
      await svc.reprocess(up.id);
      rec = await svc.reconciliation(up.id);
      expect(await live(), hasLength(3));
      expect(rec.added, hasLength(1));
      expect(rec.linked, 2);
    },
  );

  test('a row the user deleted is not chased as missing', () async {
    await sms(5500, 'NETFLIX', DateTime.utc(2026, 3, 20, 9));
    final up = await svc.upload(
      bytes: csv([carrefour, netflix]),
      filename: 'march.csv',
    );
    final carre = (await live()).firstWhere((t) => t.amountMinor == 12050);
    await (db.update(db.transactions)..where((t) => t.id.equals(carre.id)))
        .write(TransactionsCompanion(deletedAt: Value(DateTime.now())));
    final rec = await svc.reconciliation(up.id);
    expect(rec.missing, 0);
    expect(rec.added, isEmpty);
  });

  test('undo of Keep and of Same purchase puts everything back', () async {
    await sms(10000, 'AMAZON', DateTime.utc(2026, 3, 4, 10));
    await sms(77700, 'GHOST SHOP', DateTime.utc(2026, 3, 12, 11));
    final up = await svc.upload(
      bytes: csv([salary, '05/03/2026,AMAZON.AE,103.00,,5000.00', netflix]),
      filename: 'march.csv',
    );
    var rec = await svc.reconciliation(up.id);
    final ghost = rec.capturedOnly.firstWhere(
      (l) => l.description == 'Ghost Shop',
    );
    await svc.keepCaptured(ghost.transactionId!);
    expect(
      (await svc.reconciliation(up.id)).capturedOnly.map((l) => l.description),
      ['Amazon.ae'],
    );
    await svc.keepCaptured(ghost.transactionId!, keep: false);
    rec = await svc.reconciliation(up.id);
    expect(
      rec.capturedOnly.map((l) => l.description),
      containsAll(['Ghost Shop', 'Amazon.ae']),
    );

    final m = rec.merges.single;
    await svc.mergeDuplicate(
      capturedId: m.captured.transactionId!,
      statementRowId: m.statementLine.transactionId!,
    );
    await svc.undoMerge(
      capturedId: m.captured.transactionId!,
      statementRowId: m.statementLine.transactionId!,
      previousAmountMinor: 10000,
    );
    rec = await svc.reconciliation(up.id);
    expect(rec.merges, hasLength(1));
    expect(rec.added.map((l) => l.description), contains('AMAZON.AE'));
    final amazon = (await live()).firstWhere((t) => t.merchantRaw == 'AMAZON');
    expect(amazon.amountMinor, 10000);
    expect(amazon.statementLocked, isFalse);
    expect(jsonDecode(amazon.sources), ['sms']);
    // And the statement still does not duplicate on a re-read.
    await svc.reprocess(up.id);
    expect(await live(), hasLength(5));
  });
}
