import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/capture_platform.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';

/// iPhone journey: the "Pulse Bank SMS" Shortcut passes only the message text
/// (the guide says "Leave Sender empty", and iOS cannot pick bank sender ids
/// such as MASHREQ). So on iPhone every bank text reaches the parser with no
/// sender. Every message in the labelled corpus must come out the same with
/// the sender removed: a real spend is still logged, junk is still ignored.
void main() {
  final cases = [
    for (final e in jsonDecode(
      File('test/fixtures/capture/corpus.json').readAsStringSync(),
    ) as List)
      Map<String, Object?>.from(e as Map),
  ];
  final at = DateTime.utc(2026, 12, 2, 6, 0);

  test('no sender (iPhone Shortcut): same outcome as with the bank sender', () {
    final fails = <String>[];
    for (final c in cases) {
      final text = c['text']! as String;
      if (isOtpMessage(text)) continue;
      final exp = c['expect']! as Map;
      final p = defaultParserRegistry.parse(text, receivedAt: at);
      final short = text.length > 80 ? '${text.substring(0, 80)}…' : text;
      if (exp['outcome'] == 'ignore') {
        // A stranger's message (telco, shop) is only filtered by its sender.
        // Without one, iPhone users rely on "Message Contains" and the junk
        // rules; those must still reject it.
        if (p != null) fails.add('JUNK LOGGED [${c['bank']}] $short');
        continue;
      }
      if (p == null) {
        fails.add('MISSED [${c['bank']}] $short');
      } else if (p.amountMinor != exp['amt'] || p.currency != exp['cur']) {
        fails.add(
          'WRONG [${c['bank']}] $short -> ${p.amountMinor} ${p.currency}',
        );
      }
    }
    expect(fails, isEmpty, reason: fails.join('\n'));
  });

  group('Record Bank SMS intent -> inbox -> pipeline -> ledger', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('pulse/shortcut_inbox');
    late List<Map<String, Object?>> inbox;
    final acked = <String>[];

    setUp(() {
      acked.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'peekPending') return inbox;
            if (call.method == 'ackPending') {
              acked.addAll(
                ((call.arguments as Map)['ids'] as List).cast<String>(),
              );
            }
            return null;
          });
    });

    Future<List<TxRow>> run(List<Map<String, Object?>> items) async {
      inbox = items;
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final db = PulseDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final pipeline = IngestPipeline(db, clock: () => at);
      addTearDown(pipeline.dispose);
      final events = await AppleInboxCapturePlatform().peekPending();
      for (final e in events) {
        // CaptureService.drain skips empty runs (see wallet_empty_run_flow).
        if (e.isEmptyRun) {
          acked.add(e.id);
          continue;
        }
        final p = e.toPending(at);
        await pipeline.ingest(
          IngestInput.fromPayload(TxnSource.sms, p.payload),
        );
      }
      return (db.select(
        db.transactions,
      )..where((t) => t.deletedAt.isNull())).get();
    }

    test(
      'a bank text with no sender, as the Shortcut sends it, is saved',
      () async {
        final r = await run([
          {
            'id': 'a',
            'kind': 'sms',
            'body': 'Transaction of AED 45.00 done on your Credit Card ending 1234 at CARREFOUR.',
            'ts': at.millisecondsSinceEpoch ~/ 1000,
          },
        ]);
        expect(r, hasLength(1));
        expect(r.single.amountMinor, 4500);
        expect(r.single.direction, 'debit');
      },
    );

    test(
      'an empty text (Message not mapped) saves nothing and is cleared',
      () async {
        final r = await run([
          {'id': 'e', 'kind': 'sms', 'body': '  ', 'ts': 0},
        ]);
        expect(r, isEmpty);
        expect(acked, contains('e'));
      },
    );

    test('a promo containing AED with no sender is not saved', () async {
      final r = await run([
        {
          'id': 'p',
          'kind': 'sms',
          'body': 'Get AED 100 off your next order at noon! Use code SAVE100. T&C apply.',
          'ts': at.millisecondsSinceEpoch ~/ 1000,
        },
      ]);
      expect(r, isEmpty);
    });
  });
}
