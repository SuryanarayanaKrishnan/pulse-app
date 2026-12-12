import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';

/// Batch 8: a bank resending one text or email under a new message id must
/// stay one payment when the only stamp is a balance or limit, or a time
/// written like "9:29PM". Wordings are invented in the style of UAE bank
/// messages; no real message, name or number is used.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late PulseDatabase db;
  late IngestPipeline pipe;
  var seq = 0;
  final t0 = DateTime.utc(2026, 12, 5, 8);

  setUp(() {
    db = PulseDatabase(NativeDatabase.memory());
    pipe = IngestPipeline(db, clock: () => DateTime.utc(2026, 12, 20));
  });
  tearDown(() async {
    pipe.dispose();
    await db.close();
  });

  Future<void> send(
    String sender,
    String text,
    Duration after, {
    TxnSource channel = TxnSource.sms,
  }) => pipe.ingest(
    IngestInput(
      channel: channel,
      rawText: text,
      sender: sender,
      receivedAt: t0.add(after),
      externalId: '${channel.wire}-${seq++}',
    ),
  );

  Future<List<TxRow>> live() =>
      (db.select(db.transactions)..where((t) => t.deletedAt.isNull())).get();

  final resends = <String, (String, String, TxnSource)>{
    'ADCB, time written 9:29PM': (
      'ADCB',
      'Your debit card XXX6406 linked to acc. XXX1607 was used for AED144.34 '
          'on Dec 5 2026 9:29PM at DEPARTMENT STORE,AE. Avl.Bal AED 3628.41.',
      TxnSource.sms,
    ),
    'RAKBANK, available balance only': (
      'RAKBANK',
      'Hello. You have spent AED 45.33 at IKEA on your Credit Card '
          '512345******6912 on 05/12. Available Balance: AED 1297.41.',
      TxnSource.sms,
    ),
    'Emirates NBD, available limit only': (
      'EMIRATESNBD',
      'Purchase of AED 390.37 with Credit Card ending 4663 at SPINNEYS, '
          'JUMEIRAH. Avl Cr. Limit is AED 5,775.83',
      TxnSource.sms,
    ),
    'Emirates NBD refund email, available limit only': (
      'notifications@emiratesnbd.example',
      'Dear Customer, Amount of AED 76.29 from CAREEM has been credited to '
          'your card ending 2362. Available Limit is AED 24069.74',
      TxnSource.email,
    ),
  };

  for (final MapEntry(key: name, value: (sender, text, channel))
      in resends.entries) {
    group(name, () {
      for (final gap in const [
        Duration(minutes: 1),
        Duration(minutes: 5),
        Duration(minutes: 30),
      ]) {
        test(
          'resent ${gap.inMinutes} min later under a new id is one',
          () async {
            await send(sender, text, Duration.zero, channel: channel);
            await send(sender, text, gap, channel: channel);
            final rows = await live();
            expect(rows, hasLength(1));
          },
        );
      }
    });
  }

  test('a second real purchase changes the balance, so it stays', () async {
    await send(
      'RAKBANK',
      'Hello. You have spent AED 45.33 at IKEA on your Credit Card '
          '512345******6912 on 05/12. Available Balance: AED 1297.41.',
      Duration.zero,
    );
    await send(
      'RAKBANK',
      'Hello. You have spent AED 45.33 at IKEA on your Credit Card '
          '512345******6912 on 05/12. Available Balance: AED 1252.08.',
      const Duration(minutes: 1),
    );
    expect(await live(), hasLength(2));
  });

  test('a plain text with no stamp, two ids a minute apart, stays two', () async {
    const text =
        'Purchase of AED 12.00 with Credit Card ending 1234 at CAFE NERO, DUBAI.';
    await send('EMIRATESNBD', text, Duration.zero);
    await send('EMIRATESNBD', text, const Duration(minutes: 1));
    expect(await live(), hasLength(2));
  });

  test('the same balance hours later may be stale: kept as two', () async {
    const text =
        'Purchase of AED 390.37 with Credit Card ending 4663 at SPINNEYS, '
        'JUMEIRAH. Avl Cr. Limit is AED 5,775.83';
    await send('EMIRATESNBD', text, Duration.zero);
    await send('EMIRATESNBD', text, const Duration(hours: 3));
    expect(await live(), hasLength(2));
  });

  test('a time stamp resent hours later is still one', () async {
    const text =
        'Your debit card XXX6406 linked to acc. XXX1607 was used for AED144.34 '
        'on Dec 5 2026 9:29PM at DEPARTMENT STORE,AE. Avl.Bal AED 3628.41.';
    await send('ADCB', text, Duration.zero);
    await send('ADCB', text, const Duration(hours: 3));
    expect(await live(), hasLength(1));
  });
}
