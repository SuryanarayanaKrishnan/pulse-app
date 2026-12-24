import 'dart:convert';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/own_transfers.dart';
import 'package:pulse/core/engine/statement_parser.dart';
import 'package:pulse/core/engine/types.dart' show TxnSource;
import 'package:pulse/data/local/card_dues_store.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/own_transfers_store.dart';
import 'package:pulse/data/local/transfer_links.dart';

/// Messages in, one movement out. Every name, number and amount is made up.
void main() {
  final now = DateTime.utc(2026, 11, 10, 8);
  late PulseDatabase db;
  late IngestPipeline pipeline;

  Future<void> account(
    String id,
    String type,
    String bank,
    String last4, {
    String ccy = 'AED',
  }) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          id: id,
          type: type,
          name: '$bank $id',
          institution: Value(bank),
          last4: Value(last4),
          currency: Value(ccy),
        ),
      );

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = PulseDatabase(NativeDatabase.memory());
    pipeline = IngestPipeline(db, clock: () => now);
    await account('uae', 'bank', 'Mashreq', '1234');
    await account('nre', 'bank', 'HDFC Bank', '4321', ccy: 'INR');
    await account('sav', 'bank', 'SBI', '8765', ccy: 'INR');
    await db
        .into(db.priceCache)
        .insert(
          PriceCacheCompanion.insert(
            symbol: 'FX_INR_AED',
            price: 1 / 23.1,
            fetchedAt: now,
          ),
        );
  });
  tearDown(() async {
    await pipeline.dispose();
    await db.close();
  });

  Future<IngestOutcome> say(String sender, String text, {int hours = 0}) =>
      pipeline.ingest(
        IngestInput(
          channel: TxnSource.sms,
          sender: sender,
          rawText: text,
          receivedAt: now.add(Duration(hours: hours)),
        ),
      );
  Future<List<TxRow>> live() =>
      (db.select(db.transactions)..where((t) => t.deletedAt.isNull())).get();
  List<String> tags(TxRow t) => [
    for (final x in jsonDecode(t.tags) as List) '$x',
  ];
  bool linked(TxRow a, TxRow b) =>
      tags(a).contains('$linkTagPrefix${b.id}') &&
      tags(b).contains('$linkTagPrefix${a.id}');
  bool counts(TxRow t) => !t.excludeFromBudget && !isOwnTransfer(t);

  const uaeOut =
      'AED 10,000.00 has been transferred from your account XXXX1234 to HDFC '
      'BANK India on 10-11-2026. Beneficiary will receive INR 2,31,000.00.';
  const nreIn =
      'Update! INR 2,31,000.00 deposited in HDFC Bank A/c XX4321 on 10-NOV-26 '
      'for NEFT Cr-CITIN26314000123-INWARD REMITTANCE. Avl bal INR 4,00,000.00';
  const nreOut =
      'UPDATE: INR 1,50,000.00 debited from HDFC Bank A/c XX4321 on 11-NOV-26. '
      'Info: IMPS-634512345678-A KUMAR-SBIN. Avl bal: INR 2,50,000.00';
  const savIn =
      'Dear Customer, your A/c XXXXX128765 is credited by Rs.1,50,000.00 on '
      '11-11-26 by A KUMAR (IMPS Ref no 634512345678)-SBI';

  test('UAE to NRE to a local account: no spending and no income', () async {
    await say('MASHREQ', uaeOut);
    await say('VM-HDFCBK', nreIn, hours: 5);
    await say('VM-HDFCBK', nreOut, hours: 25);
    await say('JD-SBIINB', savIn, hours: 25);
    final rows = await live();
    expect(rows, hasLength(4));
    TxRow on(String a, String d) =>
        rows.singleWhere((t) => t.accountId == a && t.direction == d);
    expect(linked(on('uae', 'debit'), on('nre', 'credit')), isTrue);
    expect(linked(on('nre', 'debit'), on('sav', 'credit')), isTrue);
    expect(rows.where(counts), isEmpty);
    // The tracker of money sent home knows what really arrived.
    expect(
      tags(on('uae', 'debit')),
      containsAll(['remittance', 'rem_ccy:INR', 'rem_dest:23100000']),
    );
  });

  test('the same, with every message in reverse order', () async {
    await say('JD-SBIINB', savIn, hours: 25);
    await say('VM-HDFCBK', nreOut, hours: 25);
    await say('VM-HDFCBK', nreIn, hours: 5);
    await say('MASHREQ', uaeOut);
    expect((await live()).where(counts), isEmpty);
  });

  test(
    'money from the NRE account to someone else is still spending',
    () async {
      await say('MASHREQ', uaeOut);
      await say('VM-HDFCBK', nreIn, hours: 5);
      await say(
        'VM-HDFCBK',
        'Sent Rs.5000.00 From HDFC Bank A/C *4321 To RAHUL VERMA On 11/11/26 '
            'Ref 634599990000',
        hours: 26,
      );
      final spent = (await live()).where(counts).toList();
      expect(spent.single.amountMinor, 500000);
    },
  );

  group('only likely', () {
    Future<(TxRow, TxRow)> pair() async {
      await say(
        'MASHREQ',
        'AED 10,000.00 has been debited from account XXXX1234 for overseas '
            'transfer.',
      );
      await say(
        'VM-HDFCBK',
        'INR 2,29,500.00 deposited in HDFC Bank A/c XX4321 on 10-NOV-26 for '
            'NEFT INWARD REMITTANCE.',
        hours: 5,
      );
      final rows = await live();
      return (
        rows.singleWhere((t) => t.direction == 'debit'),
        rows.singleWhere((t) => t.direction == 'credit'),
      );
    }

    test('asks, and nothing changes until it is answered', () async {
      final (d, k) = await pair();
      expect(tags(d), contains('$maybeLinkTagPrefix${k.id}'));
      expect(tags(k), contains('$maybeLinkTagPrefix${d.id}'));
      expect(counts(d) && counts(k), isTrue);
    });

    test('same money: linked, and the next one needs no question', () async {
      final (d, k) = await pair();
      await confirmMaybePair(db, d.id, k.id);
      expect((await live()).where(counts), isEmpty);
      await say(
        'MASHREQ',
        'AED 4,000.00 has been debited from account XXXX1234 for overseas '
            'transfer.',
        hours: 48,
      );
      await say(
        'VM-HDFCBK',
        'INR 92,000.00 deposited in HDFC Bank A/c XX4321 on 12-NOV-26 for '
            'NEFT INWARD REMITTANCE.',
        hours: 50,
      );
      expect((await live()).where(counts), isEmpty);
    });

    test('not the same: both count, and it is never asked again', () async {
      final (d, k) = await pair();
      await refuseMaybePair(db, d.id, k.id);
      await relinkTransfers(db, force: true);
      for (final t in await live()) {
        expect(counts(t), isTrue);
        expect(tags(t).any((s) => s.startsWith(maybeLinkTagPrefix)), isFalse);
      }
    });

    test('undo opens the question again', () async {
      final (d, k) = await pair();
      await confirmMaybePair(db, d.id, k.id);
      await reopenMaybePair(db, d.id, k.id);
      final rows = await live();
      expect(rows.every(counts), isTrue);
      expect(
        tags(rows.firstWhere((t) => t.id == d.id)),
        contains('$maybeLinkTagPrefix${k.id}'),
      );
    });
  });

  test('"that was spending" is final: looking again leaves it alone', () async {
    await say('MASHREQ', uaeOut);
    await say('VM-HDFCBK', nreIn, hours: 5);
    final d = (await live()).firstWhere((t) => t.direction == 'debit');
    await revertOwnTransfer(db, d.id);
    await relinkTransfers(db, force: true);
    expect((await live()).every(counts), isTrue);
  });

  test('payments from before the update are linked once', () async {
    Future<void> old(
      String id,
      String acct,
      int minor,
      String ccy,
      String dir,
      String text,
    ) => db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            id: id,
            accountId: acct,
            amountMinor: minor,
            currency: Value(ccy),
            direction: dir,
            merchantRaw: Value(text),
            postedAt: DateTime.now().toUtc().subtract(const Duration(days: 20)),
            source: 'sms',
          ),
        );
    await old('d', 'nre', 5000000, 'INR', 'debit', 'IMPS 634512340000 A KUMAR');
    await old('k', 'sav', 5000000, 'INR', 'credit', 'IMPS 634512340000');
    expect(await relinkTransfers(db), 1);
    final before = (await live()).map((t) => t.tags).toList();
    expect(await relinkTransfers(db, force: true), 0);
    expect((await live()).map((t) => t.tags).toList(), before);
  });

  test('10,000 old payments are looked through in under 5 seconds', () async {
    final from = DateTime.now().toUtc().subtract(const Duration(days: 80));
    await db.batch((b) {
      for (var i = 0; i < 10000; i++) {
        final out = i.isEven;
        b.insert(
          db.transactions,
          TransactionsCompanion.insert(
            id: 't$i',
            accountId: ['uae', 'nre', 'sav'][i % 3],
            amountMinor: 1000 + i * 7,
            currency: Value(i % 3 == 0 ? 'AED' : 'INR'),
            direction: out ? 'debit' : 'credit',
            merchantRaw: Value(out ? 'SHOP $i' : 'NEFT IN $i'),
            postedAt: from.add(Duration(minutes: i * 11)),
            source: 'sms',
          ),
        );
      }
    });
    final clock = Stopwatch()..start();
    await relinkTransfers(db, force: true);
    // ignore: avoid_print
    print('relink of 10,000: ${clock.elapsedMilliseconds} ms');
    expect(clock.elapsed, lessThan(const Duration(seconds: 5)));
  });

  group('one message, both accounts', () {
    const text =
        'INR 25,000.00 has been transferred from your account ending 4321 to '
        'your account ending 8765 successfully.';
    test('books both sides, out of spending', () async {
      await say('VM-HDFCBK', text);
      final rows = await live();
      expect(rows, hasLength(2));
      expect(linked(rows[0], rows[1]), isTrue);
      expect(rows.where(counts), isEmpty);
    });
    test('neither account known: left out, no accounts made', () async {
      final before = (await db.select(db.accounts).get()).length;
      await say(
        'VM-HDFCBK',
        text.replaceAll('4321', '1111').replaceAll('8765', '2222'),
      );
      expect(await live(), isEmpty);
      expect((await db.select(db.accounts).get()).length, before);
    });
  });

  group('card bills', () {
    setUp(() async {
      await account('card', 'credit_card', 'Mashreq', '5571');
      await recordStatementDue(
        db,
        ParsedStatement(StatementKind.creditCard)
          ..last4 = '5571'
          ..statementDate = const CalDate(2026, 11, 1)
          ..dueDate = const CalDate(2026, 11, 25)
          ..closingMinor = 245000
          ..minDueMinor = 12250,
        'Mashreq',
      );
    });
    Future<int> paid() => paidIntoCard(db, 'card', DateTime(2026, 11));
    const debit =
        'AED 2,450.00 debited from account XXXX1234 on 10-NOV-2026 for '
        'payment of Mashreq Credit Card ending 5571.';

    test('no receipt from the card: the bill still counts as paid', () async {
      await say('MASHREQ', debit);
      expect(await paid(), 245000);
      expect((await live()).where(counts), isEmpty);
    });

    test('a receipt later does not count it twice', () async {
      await say('MASHREQ', debit);
      await say(
        'MASHREQ',
        'We have received your payment of AED 2,450.00 towards your Mashreq '
            'Credit Card ending 5571. Thank you.',
        hours: 20,
      );
      expect(await paid(), 245000);
      expect((await live()).where(counts), isEmpty);
    });
  });

  test('a placeholder for an Indian account is in rupees', () async {
    await say(
      'AD-ICICIB',
      'ICICI Bank Acct XX9911 debited for Rs 500.00 on 10-Nov-26; RAHUL VERMA '
          'credited. UPI:634512345999.',
    );
    final a = await (db.select(
      db.accounts,
    )..where((x) => x.last4.equals('9911'))).getSingle();
    expect(a.currency, 'INR');
  });

  test('an Indian statement with no currency label is in rupees', () {
    final s = parseStatement('''
HDFC BANK Ltd.
IFSC : HDFC0000123
Account No : 50100012344321
Date Narration Withdrawal Amt. Deposit Amt. Closing Balance
OPENING BALANCE 1,00,000.00
02/11/26 NEFT CR AL ANSARI EXCHANGE 2,28,500.00 3,28,500.00
03/11/26 IMPS A KUMAR SBIN 1,50,000.00 1,78,500.00
''')!;
    expect(s.currency, 'INR');
    expect(s.lines.map((l) => (l.amountMinor, l.direction.name)), [
      (22850000, 'credit'),
      (15000000, 'debit'),
    ]);
  });
}
