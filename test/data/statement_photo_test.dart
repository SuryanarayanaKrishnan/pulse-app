import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart' show pdfrxInitialize;
import 'package:pulse/core/engine/ocr_statement.dart';
import 'package:pulse/core/engine/statement_import.dart';
import 'package:pulse/core/engine/types.dart' show TxnSource;
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/statement_ocr.dart';
import 'package:pulse/data/local/statement_service.dart';
import 'package:pulse/data/statement_password_store.dart';

/// A statement photo or a scanned PDF goes through the phone's own text
/// recognition (faked here with lines real OCR read off the synthetic test
/// set) and then the same reconciliation a text PDF does.

/// OCR lines of the synthetic HSBC statement `hsbc_0` (card ending 3970,
/// 21 lines, closing balance 12,606.28).
List<OcrPage> _hsbcPages(String which) {
  final all = jsonDecode(
    File('test/fixtures/accuracy/ocr/hsbc.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final lines = (all['hsbc_0']! as Map)[which]! as List;
  return [
    OcrPage([
      for (final l in lines)
        OcrLine.fromJson(Map<String, Object?>.from(l as Map)),
    ]),
  ];
}

final _png = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3, //
]);

Future<StatementImportException> _refused(
  Future<Object?> Function() run,
) async {
  try {
    await run();
  } on StatementImportException catch (e) {
    return e;
  }
  fail('expected the file to be refused');
}

void main() {
  late PulseDatabase db;
  late IngestPipeline pipeline;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    pipeline = IngestPipeline(db, clock: () => DateTime.utc(2026, 1, 30));
    addTearDown(pipeline.dispose);
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            id: 'card',
            type: 'credit_card',
            name: 'HSBC card',
            institution: const Value('HSBC'),
            last4: const Value('3970'),
          ),
        );
  });

  LocalStatementService service(StatementPageReader reader) =>
      LocalStatementService(
        db: db,
        passwords: MemoryStatementPasswordStore(),
        extractor: const PdfrxTextExtractor(initialize: pdfrxInitialize),
        pipeline: pipeline,
        pageReader: reader,
      );

  test('a statement photo becomes the same lines a PDF gives', () async {
    final reader = FakeStatementPageReader(_hsbcPages('scan'));
    final svc = service(reader);
    await svc.upload(bytes: _png, filename: 'IMG_0412.jpg');
    expect(reader.reads, 1);
    final lines = await db.select(db.statementLines).get();
    expect(lines, hasLength(21));
    final s = (await svc.statements()).single;
    expect(s.institution, 'hsbc');
  });

  test('a photo line joins what an SMS already captured', () async {
    await pipeline.ingest(
      IngestInput(
        channel: TxnSource.sms,
        externalId: 'sms-spinneys',
        receivedAt: DateTime.utc(2026, 1, 19, 16),
        fields: IngestFields(
          amountMinor: 40371,
          merchant: 'SPINNEYS JUMEIRAH',
          last4: '3970',
          direction: 'debit',
          postedAt: DateTime.utc(2026, 1, 19, 16),
        ),
      ),
    );
    await service(FakeStatementPageReader(_hsbcPages('scan')))
        .upload(bytes: _png, filename: 'IMG_0412.jpg');
    final rows = await (db.select(
      db.transactions,
    )..where((t) => t.deletedAt.isNull())).get();
    expect(rows, hasLength(21), reason: 'one SPINNEYS row, not two');
    final sp = rows.where((r) => r.amountMinor == 40371).single;
    expect(sp.source, 'sms');
    expect(jsonDecode(sp.sources), containsAll(['sms', 'statement']));
  });

  test('a scanned PDF is read through the recogniser', () async {
    final reader = FakeStatementPageReader(_hsbcPages('scan'));
    await service(reader).upload(
      bytes: File('test/fixtures/statement_import/scanned.pdf')
          .readAsBytesSync(),
      filename: 'scan.pdf',
    );
    expect(reader.reads, 1);
    expect(await db.select(db.statementLines).get(), hasLength(21));
  });

  test('a photo with no statement table is refused with a next step', () async {
    final e = await _refused(
      () => service(
        FakeStatementPageReader(const [
          OcrPage([
            OcrLine('Happy birthday!', left: 0, top: 0, right: 200, bottom: 20),
          ]),
        ]),
      ).upload(bytes: _png, filename: 'cake.png'),
    );
    expect(e.problem, StatementProblem.scannedPdf);
    expect(e.message, contains('picture'));
    expect(await db.select(db.statements).get(), isEmpty);
  });

  test('with no recogniser (web), a photo is refused as before', () async {
    final e = await _refused(
      () =>
          service(const NoStatementPageReader())
              .upload(bytes: _png, filename: 'shot.png'),
    );
    expect(e.problem, StatementProblem.wrongFormat);
  });
}
