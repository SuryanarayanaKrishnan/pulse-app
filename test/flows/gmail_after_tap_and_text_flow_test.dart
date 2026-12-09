import 'dart:convert';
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
import 'package:pulse/data/local/gmail_fill.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/local/statement_service.dart';
import 'package:pulse/data/statement_password_store.dart';
import 'package:pdfrx/pdfrx.dart' show pdfrxInitialize;
import 'package:pulse/data/statements.dart';

import 'gmail_fill_flow_test.dart' show FakeGmail;

/// Release QA, 2026-12-09: a new person picks their Emirates NBD card in
/// setup (no last four digits yet). An Apple Pay tap at noon is logged, the
/// bank text for it merges in. Then Gmail is connected and reads the bank's
/// email for the same payment: it must confirm the payment, not add it again,
/// also after a statement filled in the card's digits (the text had gone to a
/// "Card ending 1234" placeholder).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('pulse/shortcut_inbox');
  final inbox = <Map<String, Object?>>[];
  // Gmail is searched from today back, so the payment is from today.
  final now = DateTime.now().toUtc().subtract(const Duration(minutes: 30));

  setUp(() {
    inbox.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'peekPending':
              return [...inbox];
            case 'ackPending':
              final ids = ((call.arguments as Map)['ids'] as List)
                  .cast<String>();
              inbox.removeWhere((e) => ids.contains(e['id']));
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
  });

  String b64(String s) => base64Url.encode(utf8.encode(s)).replaceAll('=', '');

  test('Gmail confirms a tapped-and-texted payment, never adds it twice', () async {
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
    // Setup's card picker: the card, no last four yet.
    await repo.addCard(catalogId: 'emirates-nbd-skywards-infinite', last4: '');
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
    final ts = now.millisecondsSinceEpoch ~/ 1000;
    inbox
      ..add({
        'id': 'w1',
        'amount': 'AED 120.00',
        'merchant': 'NOON.COM',
        'card': 'Emirates NBD',
        'ts': ts,
      })
      ..add({
        'id': 's1',
        'kind': 'sms',
        'body': 'Purchase of AED 120.00 with Credit Card ending 1234 at NOON.COM, DUBAI. Avl Cr. Limit is AED 15,000.00',
        'ts': ts + 30,
      });
    await service.drain();
    expect(await repo.transactions(), hasLength(1), reason: 'tap + text');
    // Then a card statement for an earlier month (release QA order).
    await LocalStatementService(
      db: db,
      passwords: MemoryStatementPasswordStore(),
      extractor: const PdfrxTextExtractor(initialize: pdfrxInitialize),
    ).upload(
      bytes: File('test/fixtures/statements/synthetic_card_open.pdf')
          .readAsBytesSync(),
      filename: 's.pdf',
    );

    final at = now.add(const Duration(minutes: 10));
    final gmail = FakeGmail()
      ..add({
        'id': 'g1',
        'internalDate': '${at.millisecondsSinceEpoch}',
        'payload': {
          'mimeType': 'text/plain',
          'headers': [
            {'name': 'From', 'value': 'Emirates NBD <alerts@emiratesnbd.com>'},
            {'name': 'Subject', 'value': 'Transaction alert'},
          ],
          'body': {
            'data': b64(
              'Dear Customer, Purchase of AED 120.00 with Credit Card ending 1234 at NOON.COM, DUBAI. ',
            ),
          },
        },
      });
    final steps =
        await GmailFillService(
              db: db,
              pipeline: pipeline,
              access: (_) async => GmailAccess(
                token: 't',
                email: 'me@example.com',
                expiresAt: now.add(const Duration(hours: 1)),
              ),
              readerFor: (_) => gmail,
            )
            .run(
              const EmailConnection(
                id: 'c',
                email: 'me@example.com',
                status: 'active',
              ),
            )
            .toList();
    expect(steps.last.read, 1, reason: 'the email was never read');
    final txs = await repo.transactions();
    expect(
      txs.where((t) => t.amount == 120),
      hasLength(1),
      reason:
          'email added it again: ${steps.last.added} added, '
          '${steps.last.matched} matched; '
          '${txs.map((t) => '${t.merchant} ${t.cardId} ${t.date}').join(' | ')}',
    );
  });
}
