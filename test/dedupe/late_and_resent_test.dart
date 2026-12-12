import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/dedupe.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';

/// Muse issue #260: a statement that posts a purchase four days late, and a
/// bank text sent twice an hour apart, must each stay one payment.
DateTime at(int d, [int h = 9]) => DateTime.utc(2026, 3, d, h);

TxnLike capture(int day, {String merchant = 'Carrefour', int amount = 4500}) =>
    TxnLike(
      postedAt: at(day),
      amountMinor: amount,
      currency: 'AED',
      direction: Direction.debit,
      merchantNormalized: merchant,
      merchantRaw: merchant,
    );

StatementLine line(
  int day, {
  String desc = 'CARREFOUR CITY CENTRE DUBAI AE',
  int amount = 4500,
}) => StatementLine(
  postedOn: CalDate(2026, 3, day),
  description: desc,
  amountMinor: amount,
  currency: 'AED',
  direction: Direction.debit,
);

StoredTxn statementRow(
  String id,
  int day, {
  String merchant = 'CARREFOUR CITY CENTRE DUBAI AE',
}) => StoredTxn(
  id: id,
  accountId: 'a',
  amountMinor: 4500,
  currency: 'AED',
  direction: Direction.debit,
  postedAt: at(day),
  source: TxnSource.statement,
  merchantRaw: merchant,
);

StoredTxn? lateSms(List<StoredTxn> rows, {String merchant = 'Carrefour'}) =>
    findStatementTransaction(
      rows,
      accountId: 'a',
      amountMinor: 4500,
      currency: 'AED',
      direction: Direction.debit,
      merchant: merchant,
      postedAt: at(12),
    );

void main() {
  group('a statement that posts late', () {
    test('Muse case: bought on the 12th, posted on the 16th, one match', () {
      final m = matchLines([line(16)], [capture(12)]);
      expect(m.single.txnIndex, 0);
    });

    test('a week late still matches; eight days does not', () {
      expect(matchLines([line(19)], [capture(12)]), hasLength(1));
      expect(matchLines([line(20)], [capture(12)]), isEmpty);
    });

    test('a different merchant at the same price stays separate', () {
      expect(
        matchLines(
          [line(16, desc: 'LULU HYPERMARKET AL BARSHA')],
          [capture(12)],
        ),
        isEmpty,
      );
    });

    test('two same-priced buys before a late line are never guessed', () {
      expect(matchLines([line(17)], [capture(11), capture(12)]), isEmpty);
    });

    test('two late lines and one capture are never guessed', () {
      expect(matchLines([line(16), line(17)], [capture(12)]), isEmpty);
    });

    test('a weak merchant match is not enough past three days', () {
      expect(
        matchLines([line(16, desc: 'POS PURCHASE 4471')], [capture(12)]),
        isEmpty,
      );
    });

    test('within three days the old rules are unchanged', () {
      expect(
        matchLines([line(14)], [capture(12)]).single.score,
        greaterThanOrEqualTo(60),
      );
    });

    test('a late text finds its one statement row four days away', () {
      expect(lateSms([statementRow('s1', 16)])?.id, 's1');
    });

    test('a late text with two candidate statement rows picks neither', () {
      expect(lateSms([statementRow('s1', 16), statementRow('s2', 17)]), isNull);
    });

    test(
      'a statement row posted days before the text is not a late posting',
      () {
        expect(lateSms([statementRow('s1', 8)]), isNull);
      },
    );

    test('a late text from another merchant picks nothing', () {
      expect(lateSms([statementRow('s1', 16)], merchant: 'Lulu'), isNull);
    });
  });

  group('resend window', () {
    test('plain wording: only two minutes', () {
      expect(
        redeliveryWindowFor('purchase of aed 12.00 at cafe nero'),
        const Duration(minutes: 2),
      );
    });

    test('a clock time or a reference number: half a day', () {
      for (final t in [
        'aed 45.00 spent at carrefour on 12/03/2026 14:32',
        'aed 45.00 at carrefour. ref no 8812734',
      ]) {
        expect(redeliveryWindowFor(t), const Duration(hours: 12), reason: t);
      }
    });

    test('a balance or limit left after it: an hour (batch 8)', () {
      for (final t in [
        'purchase of aed 45.00 at carrefour. avl cr. limit: aed 9,955.00',
        'you have spent aed 45.33 at ikea. available balance: aed 1297.41.',
        'purchase of 1,934.16 aed at enoc. limit: 21,307.50 aed.',
      ]) {
        expect(redeliveryWindowFor(t), const Duration(hours: 1), reason: t);
      }
    });

    test('a time with no space before PM (batch 8)', () {
      expect(
        redeliveryWindowFor('used for aed144.34 on nov 17 2026 12:26pm at x'),
        const Duration(hours: 12),
      );
    });

    test('a balance word with no figure is still plain', () {
      expect(
        redeliveryWindowFor(
          'purchase of aed 12.00 at cafe. check your balance',
        ),
        const Duration(minutes: 2),
      );
    });
  });

  group('through the pipeline', () {
    late PulseDatabase db;
    late IngestPipeline pipeline;
    setUp(() {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      db = PulseDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      pipeline = IngestPipeline(db, clock: () => at(12, 12));
      addTearDown(pipeline.dispose);
    });

    Future<IngestOutcome> sms(String text, DateTime when) => pipeline.ingest(
      IngestInput(
        channel: TxnSource.sms,
        sender: 'ENBD',
        rawText: text,
        receivedAt: when,
      ),
    );

    test('Muse case: the same text with a time stamp resent an hour later is one payment', () async {
      const text =
          'Purchase of AED 45.00 with Credit Card ending 1234 at CARREFOUR, DUBAI '
          'on 12-Mar-26 13:05. Avl Cr. Limit is AED 9,955.00';
      final first = await sms(text, at(12, 9));
      final again = await sms(text, at(12, 10));
      expect(first.isNew, isTrue);
      expect(again.isNew, isFalse);
      expect(await db.select(db.transactions).get(), hasLength(1));
    });

    test('two real coffees with a plain wording an hour apart stay two', () async {
      const text =
          'Purchase of AED 12.00 with Credit Card ending 1234 at CAFE NERO, DUBAI.';
      await sms(text, at(12, 9));
      await sms(text, at(12, 10));
      expect(await db.select(db.transactions).get(), hasLength(2));
    });

    test('a second purchase changes the balance, so it is kept', () async {
      await sms(
        'Purchase of AED 45.00 with Credit Card ending 1234 at CARREFOUR, DUBAI. Avl Cr. Limit is AED 9,955.00',
        at(12, 9),
      );
      await sms(
        'Purchase of AED 45.00 with Credit Card ending 1234 at CARREFOUR, DUBAI. Avl Cr. Limit is AED 9,910.00',
        at(12, 10),
      );
      expect(await db.select(db.transactions).get(), hasLength(2));
    });
  });
}
