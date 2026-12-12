import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';

/// Batch 7: one card bill, or one purchase, arriving more than once must end
/// as one line. Wordings are invented in the style of UAE bank texts; no real
/// message, name or number is used.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late PulseDatabase db;
  late IngestPipeline pipe;
  var seq = 0;

  setUp(() {
    db = PulseDatabase(NativeDatabase.memory());
    pipe = IngestPipeline(db, clock: () => DateTime.utc(2026, 12, 20));
  });
  tearDown(() async {
    pipe.dispose();
    await db.close();
  });

  Future<void> sms(String sender, String text, DateTime at) => pipe.ingest(
    IngestInput(
      channel: TxnSource.sms,
      rawText: text,
      sender: sender,
      receivedAt: at,
      externalId: 'sms-${seq++}',
    ),
  );

  Future<List<TxRow>> live() =>
      (db.select(db.transactions)..where((t) => t.deletedAt.isNull())).get();

  String show(List<TxRow> rows) => rows
      .map(
        (t) =>
            '${t.source} ${t.direction} ${t.amountMinor} ${t.merchantRaw} '
            'acct=${t.accountId} excl=${t.excludeFromBudget} tags=${t.tags}',
      )
      .join('\n');

  group('Emirates Islamic card bill, receipt names no card digits', () {
    for (final gap in [0, 1, 3, 4]) {
      test('payment then receipt $gap days later is one payment', () async {
        final at = DateTime.utc(2026, 12, 3, 9, 15);
        await sms(
          'EI SMS',
          'AED 2,450.00 has been debited from your account XXXX5521 towards '
              'your Emirates Islamic Credit Card payment on 03/12/2026.',
          at,
        );
        await sms(
          'EI SMS',
          'Dear Customer, we have received your payment of AED 2,450.00 '
              'towards your Emirates Islamic Credit Card. Thank you for '
              'banking with us.',
          at.add(Duration(days: gap, hours: 2)),
        );
        final rows = await live();
        expect(rows, hasLength(1), reason: show(rows));
        expect(rows.single.excludeFromBudget, isTrue, reason: show(rows));
      });
    }

    test('receipt first, then the payment', () async {
      final at = DateTime.utc(2026, 12, 7, 11);
      await sms(
        'EI SMS',
        'Payment of AED 610.00 received towards your Credit Card. Thank you.',
        at,
      );
      await sms(
        'EI SMS',
        'AED 610.00 has been debited from your account XXXX5521 towards your '
            'Emirates Islamic Credit Card payment on 06/12/2026.',
        at.add(const Duration(hours: 1)),
      );
      final rows = await live();
      expect(rows, hasLength(1), reason: show(rows));
      expect(rows.single.excludeFromBudget, isTrue);
    });
  });

  group('older Emirates Islamic payment wording', () {
    test('labelled payment plus receipt fold into one', () async {
      final at = DateTime.utc(2026, 12, 5, 8, 40);
      await sms(
        'EI SMS',
        'Payment towards Credit Card\nFrom Account: XXXX5521\n'
            'Amount: AED 1,200.00\nDate: 05/12/2026',
        at,
      );
      await sms(
        'EI SMS',
        'Dear Customer, we have received your payment of AED 1,200.00 '
            'towards your Emirates Islamic Credit Card. Thank you.',
        at.add(const Duration(days: 2)),
      );
      final rows = await live();
      expect(rows, hasLength(1), reason: show(rows));
      expect(rows.single.excludeFromBudget, isTrue);
      expect(rows.single.merchantRaw, 'Card payment', reason: 'not "Credit"');
    });
  });

  group('two card bills paid the same day', () {
    test('each receipt folds into the payment with its amount', () async {
      final at = DateTime.utc(2026, 12, 9, 10);
      await sms(
        'EI SMS',
        'AED 800.00 has been debited from your account XXXX5521 towards your '
            'Emirates Islamic Credit Card payment on 09/12/2026.',
        at,
      );
      await sms(
        'EI SMS',
        'AED 300.00 has been debited from your account XXXX5521 towards your '
            'Emirates Islamic Credit Card payment on 09/12/2026.',
        at.add(const Duration(minutes: 5)),
      );
      await sms(
        'EI SMS',
        'Dear Customer, we have received your payment of AED 300.00 towards '
            'your Emirates Islamic Credit Card. Thank you.',
        at.add(const Duration(days: 1)),
      );
      await sms(
        'EI SMS',
        'Dear Customer, we have received your payment of AED 800.00 towards '
            'your Emirates Islamic Credit Card. Thank you.',
        at.add(const Duration(days: 1, minutes: 3)),
      );
      final rows = await live();
      expect(rows, hasLength(2), reason: show(rows));
      expect(
        rows.every((t) => t.excludeFromBudget),
        isTrue,
        reason: show(rows),
      );
      expect(rows.map((t) => t.amountMinor).toSet(), {80000, 30000});
    });
  });

  group('one purchase text delivered twice', () {
    const timed =
        'Thank you for using your Mashreq Card ending 4821 for AED 87.50 at '
        'SPINNEYS JLT on 06-DEC-2026 19:42. Available limit is AED 12,330.10.';
    const dated =
        'AED 64.25 has been spent on your Mashreq Credit Card ending 4821 at '
        'ZOOM MARKET on 06-Dec-2026. Available limit is AED 9,811.40.';

    test('with a time, a minute apart with different message ids', () async {
      final at = DateTime.utc(2026, 12, 6, 15, 42);
      await sms('MASHREQ', timed, at);
      await sms('MASHREQ', timed, at.add(const Duration(minutes: 1)));
      final rows = await live();
      expect(rows, hasLength(1), reason: show(rows));
    });

    test(
      'with no time but the same limit, resent a minute later is one',
      () async {
        // Batch 8: the limit left after it changes with the next purchase.
        final at = DateTime.utc(2026, 12, 6, 15, 42);
        await sms('MASHREQ', dated, at);
        await sms('MASHREQ', dated, at.add(const Duration(minutes: 1)));
        expect(await live(), hasLength(1));
      },
    );

    test('with a time, resent hours later is still one', () async {
      final at = DateTime.utc(2026, 12, 6, 15, 42);
      await sms('MASHREQ', timed, at);
      await sms('MASHREQ', timed, at.add(const Duration(hours: 9)));
      expect(await live(), hasLength(1));
    });

    test('two plain identical texts far apart are two purchases', () async {
      const plain =
          'AED 12.00 spent on your Mashreq Card ending 4821 at METRO KIOSK.';
      final at = DateTime.utc(2026, 12, 6, 8);
      await sms('MASHREQ', plain, at);
      await sms('MASHREQ', plain, at.add(const Duration(hours: 3)));
      expect(await live(), hasLength(2));
    });

    test(
      'same shop and amount, different balance, are two purchases',
      () async {
        final at = DateTime.utc(2026, 12, 6, 15, 42);
        await sms(
          'MASHREQ',
          'AED 18.00 has been spent on your Mashreq Credit Card ending 4821 at '
              'COFFEE CORNER on 06-Dec-2026. Available limit is AED 5,018.00.',
          at,
        );
        await sms(
          'MASHREQ',
          'AED 18.00 has been spent on your Mashreq Credit Card ending 4821 at '
              'COFFEE CORNER on 06-Dec-2026. Available limit is AED 5,000.00.',
          at.add(const Duration(minutes: 4)),
        );
        expect(await live(), hasLength(2));
      },
    );
  });
}
