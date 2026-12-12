import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';

/// #221: a refund from noon on an Emirates NBD card was booked as Salary.
/// Synthetic wordings of an ENBD card refund from noon, on the person's own
/// ENBD card. A shop's credit is a refund of that spending, a card credit
/// nothing could place is Other Income, and none of them is Salary or a
/// card bill payment.
void main() {
  final now = DateTime.utc(2026, 12, 8, 7);
  late PulseDatabase db;
  late IngestPipeline pipe;
  late LocalPulseRepository repo;
  var n = 0;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = PulseDatabase(NativeDatabase.memory());
    final catalog = CatalogService(
      db: db,
      bundled: () async =>
          File('test/fixtures/catalog/cards_small.json').readAsStringSync(),
    );
    await catalog.loadBundled();
    pipe = IngestPipeline(db, clock: () => now);
    repo = LocalPulseRepository(
      db: db,
      catalog: catalog,
      pipeline: pipe,
      clock: () => now,
    );
    await repo.addCard(
      catalogId: 'emirates-nbd-skywards-infinite',
      last4: '1234',
      limit: 20000,
    );
  });
  tearDown(() async {
    pipe.dispose();
    await db.close();
  });

  Future<TxRow> say(String body) async {
    final out = await pipe.ingest(
      IngestInput(
        channel: TxnSource.sms,
        externalId: 'noon-${n++}',
        rawText: body,
        sender: 'EmiratesNBD',
        receivedAt: now,
      ),
    );
    expect(out.status, IngestStatus.stored, reason: '${out.reason}');
    final rows = await db.select(db.transactions).get();
    expect(rows, hasLength(1));
    return rows.single;
  }

  group('a refund from noon is a refund, never pay', () {
    final shop = <String, String>{
      'refund credited from NOON': 'Refund of AED 1,250.00 from NOON.COM has been credited to your Credit Card ending 1234 on 08/12/2026. Available limit AED 18,400.00.',
      'credit at NOON posted to the noon card': 'A credit of AED 1,250.00 at NOON DUBAI has been posted to your Emirates NBD noon Credit Card ending 1234. Available credit limit is AED 18,400.00.',
      'reversal at noon': 'Your transaction of AED 1,250.00 at NOON E COMMERCE SOLUTIONS has been reversed on your ENBD noon Credit Card XXXX1234.',
      'credited from noon.com, no refund word': 'AED 1,250.00 has been credited to your Card ending 1234 from noon.com on 08-DEC-26. Avl Cr. Limit: AED 18,400.00',
      'ENBD refund email wording': 'Amount of AED 1,250.00 from NOON has been credited to your card ending 1234.',
    };
    for (final e in shop.entries) {
      test(e.key, () async {
        final t = await say(e.value);
        expect(t.direction, 'credit');
        expect(t.amountMinor, 125000);
        expect(t.merchantRaw?.toUpperCase(), contains('NOON'));
        expect(jsonDecode(t.tags) as List, contains(refundTag));
        expect(t.categoryId, isNot(anyOf('salary', 'cc_payment', null)));
        expect(await db.select(db.salaryRecords).get(), isEmpty);
        final shown = (await repo.transactions()).single;
        expect(shown.isIncome, isTrue);
        expect(shown.category.id, isNot('salary'));
      });
    }
  });

  test(
    'a credit on the noon card that names no shop is Other Income',
    () async {
      final t = await say(
        'Dear Customer, AED 1,250.00 has been credited to your Emirates NBD noon Credit Card ending 1234 on 08/12/2026. Available limit AED 18,400.00.',
      );
      expect(t.direction, 'credit');
      expect(t.categoryId, 'other_income');
      expect(await db.select(db.salaryRecords).get(), isEmpty);
      final shown = (await repo.transactions()).single;
      expect(shown.category.id, 'other_income');
      expect(shown.category.label, 'Other Income');
    },
  );

  test('a real salary credit is still Salary', () async {
    final t = await say(
      'Salary of AED 18,500.00 from ACME TRADING LLC has been credited to your account ending 5678 on 01/12/2026.',
    );
    expect(t.categoryId, 'salary');
  });

  test('"available credit limit" is a balance, not a limit notice', () async {
    final t = await say(
      'A credit of AED 75.00 at NOON DUBAI has been posted to your Credit Card ending 1234. Available credit limit is AED 18,475.00.',
    );
    expect(t.amountMinor, 7500);
  });
}
