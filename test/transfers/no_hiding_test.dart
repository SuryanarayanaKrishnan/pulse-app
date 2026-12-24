import 'dart:convert';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/account_digits.dart';
import 'package:pulse/core/engine/own_transfers.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/core/engine/transfer_match.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart' show billedAedMinor;
import 'package:pulse/data/local/own_transfers_store.dart';
import 'package:pulse/data/local/transfer_links.dart';

/// Real spending, pay and money to other people must never disappear, and an
/// answer taken back must leave no trace. Each case came from a review of the
/// linking work (#700 to #705). Everything here is made up.
void main() {
  test('a purchase abroad keeps both amounts, and a limit is never one', () {
    ParsedTransaction read(String text) => defaultParserRegistry.parse(
      text,
      sender: 'EmiratesNBD',
      receivedAt: DateTime.utc(2026, 12, 14, 8),
    )!;
    final billed = read(
      'Purchase of USD 61.00 with Credit Card ending 4416 at CLOUDNEST.COM. '
      'Billed amount AED 228.91. Avl Cr. Limit is AED 21,047.52',
    );
    expect((billed.amountMinor, billed.currency), (6100, 'USD'));
    expect(billed.billedAedMinor, 22891);
    const plain =
        'Purchase of USD 61.00 with Credit Card ending 4416 at '
        'CLOUDNEST.COM. Avl Cr. Limit is AED 21,047.52';
    expect(read(plain).billedAedMinor, isNull);
    expect(billedAedMinor(plain, 6100), isNull);
  });

  group('a guess needs a sentence that says money moved', () {
    ParsedTransaction? read(String text, String sender) => defaultParserRegistry
        .parse(text, sender: sender, receivedAt: DateTime.utc(2026, 12, 14, 8));
    for (final (sender, text) in const [
      (
        'FAB',
        'From 01/02/2027 the fee for transfers abroad via branch will change '
            'from AED 40 to AED 60 plus VAT.',
      ),
      (
        'EmiratesNBD',
        'Your Emirates ID on record expires on 31-12-2026. Update it to keep '
            'using transfers above AED 3,000 per day.',
      ),
      (
        'RAKBANK',
        'The daily ATM withdrawal limit on your card linked to account '
            'XXX6402 is now AED 4,000.',
      ),
      (
        'ADCB',
        'We have put a transaction of AED 1,640.00 at PEARL JEWEL on card '
            'ending 8307 on hold for verification.',
      ),
      (
        'ADCB',
        'You recently spent AED 2,199.00 at SOFA HOUSE with your card '
            'XXX2263. Pay it back in 6 monthly instalments of AED 366.50.',
      ),
      (
        'DIB',
        'Direct debit mandate of up to AED 1,200.00 in favour of CITY GYM has '
            'been registered on your account ending 2946.',
      ),
    ]) {
      test(text, () => expect(read(text, sender), isNull));
    }
    for (final (sender, text) in const [
      (
        'RAKBANK',
        'Standing order of AED 3500.00 from acc. XXX992001 in favour of BLUE '
            'CRANE ESTATE was executed on 14/12/2026.',
      ),
      (
        'ADIB',
        'Dear Customer, a deposit of AED 700.00 was made to your ADIB A/C '
            'XXX618 on 14/12/2026. Balance AED 4,608.44',
      ),
    ]) {
      test(text, () => expect(read(text, sender), isNotNull));
    }
  });

  final at = DateTime.utc(2026, 12, 2, 8);

  MoveLine line(
    String id,
    Direction d,
    int minor,
    String text, {
    String ccy = 'AED',
    bool isShop = false,
    bool isPay = false,
  }) => MoveLine(
    id: id,
    accountId: 'acc-$id',
    direction: d,
    amountMinor: minor,
    currency: ccy,
    at: at,
    text: text,
    isShop: isShop,
    isPay: isPay,
  );

  group('not one movement', () {
    test('a bank hotline printed on both messages is no reference', () {
      for (final phone in ['600540000', '18002586161', '8002265']) {
        final m = matchMove(
          line(
            'a',
            Direction.debit,
            50000,
            'AED 500 sent. Not you? Call $phone',
          ),
          line(
            'b',
            Direction.credit,
            50000,
            'AED 500 received from RAHUL VERMA. Call $phone',
          ),
        );
        expect(m.fit, isNot(TransferFit.sure), reason: phone);
      }
      expect(moveReferences('Queries: call 600540000'), isEmpty);
    });

    test('a shared reference never turns salary or a shop into a move', () {
      const ref = 'Ref FT26336ABC12345';
      expect(
        matchMove(
          line('a', Direction.debit, 50000, 'Transfer $ref'),
          line('b', Direction.credit, 50000, 'Transfer $ref', isPay: true),
        ).fit,
        TransferFit.no,
      );
      expect(
        matchMove(
          line('a', Direction.debit, 50000, 'NOON $ref', isShop: true),
          line('b', Direction.credit, 50000, 'Transfer $ref'),
        ).fit,
        TransferFit.no,
      );
    });

    test('the amount one was to get, but from somebody else', () {
      final m = matchMove(
        line(
          'a',
          Direction.debit,
          219000,
          'AED 2,190 sent to LAKSHMI IYER. Beneficiary gets INR 50,000.00',
        ),
        line(
          'b',
          Direction.credit,
          5000000,
          'INR 50,000.00 credited by NEFT from RAMESH TRADERS',
          ccy: 'INR',
        ),
        rate: const MoveRate(22.8, live: true),
      );
      expect(m.fit, TransferFit.no);
    });

    test('to your account abroad, but the money came from a client', () {
      MoveLine at4(String text, int minor) => MoveLine(
        id: 'b',
        accountId: 'fed',
        direction: Direction.credit,
        amountMinor: minor,
        currency: 'INR',
        at: at,
        text: text,
        last4: '6429',
      );
      final out = MoveLine(
        id: 'a',
        accountId: 'rak',
        direction: Direction.debit,
        amountMinor: 300000,
        currency: 'AED',
        at: at,
        text:
            'RAKMoneyTransfer: AED 3,000.00 debited from A/C XXXX6604 to '
            'FEDERAL BANK A/C XX6429, INDIA. TXN 60218837',
        last4: '6604',
      );
      final client = at4(
        'Rs 72,500.00 credited to your A/c XX6429 via NEFT from CRESTLINE '
        'AGRO EXPORTS',
        7250000,
      );
      final mine = at4(
        'Rs 72,930.00 credited to your A/c XX6429 via IMPS from RAKBANK RMT '
        '60218837',
        7293000,
      );
      const rate = MoveRate(24.33, live: true);
      expect(matchMove(out, client, rate: rate).fit, TransferFit.ask);
      expect(matchMove(out, mine, rate: rate).fit, TransferFit.sure);
      final picked = pickOtherSide(out, [
        client,
        mine,
      ], rateFor: (_, _) => rate)!;
      expect(picked.line.amountMinor, 7293000);
    });

    test('money to family, and a client paying the same sum', () {
      final m = matchMove(
        line(
          'a',
          Direction.debit,
          200000,
          'AED 2,000.00 debited for DirectRemit to SUDHA KULKARNI, UNION BANK '
              'a/c XX5820. Beneficiary gets INR 48,600.00.',
        ),
        line(
          'b',
          Direction.credit,
          4860000,
          'Account XX752 credited:Rs. 48,600.00. Info NEFT-BANYAN TREE '
              'STUDIOS. Available Balance is Rs. 66,115.90.',
          ccy: 'INR',
        ),
        rate: const MoveRate(24.3, live: true),
      );
      expect(m.fit, TransferFit.no);
    });

    test('a round amount named with nothing else asks', () {
      final m = matchMove(
        line(
          'a',
          Direction.debit,
          219000,
          'AED 2,190 remitted to India. Beneficiary gets INR 50,000.00',
        ),
        line(
          'b',
          Direction.credit,
          5000000,
          'INR 50,000.00 credited by NEFT',
          ccy: 'INR',
        ),
        rate: const MoveRate(22.8, live: true),
      );
      expect(m.fit, TransferFit.ask);
    });

    test('a route confirmed once does not swallow a named person', () {
      final m = matchMove(
        line(
          'a',
          Direction.debit,
          200000,
          'Transfer of AED 2,000 to RAHUL VERMA',
        ),
        line('b', Direction.credit, 200000, 'AED 2,000 credited. Transfer'),
        knownRoute: true,
      );
      expect(m.fit, isNot(TransferFit.sure));
    });
  });

  group('messages', () {
    ParsedTransaction? read(String sender, String text) =>
        defaultParserRegistry.parse(text, sender: sender, receivedAt: at);

    test('the far end was credited: not income', () {
      expect(
        read(
          'VM-HDFCBK',
          'NEFT N334561234567 for INR 25,000.00 has been credited to '
              'beneficiary RAVI KUMAR A/c XX9012 on 02-12-26',
        ),
        isNull,
      );
      final sent = read(
        'VM-HDFCBK',
        'INR 25,000.00 debited from A/c XX1111 on 02-12-26 and credited to '
            'beneficiary RAVI KUMAR A/c XX9012',
      )!;
      expect((sent.direction, sent.last4), (Direction.debit, '1111'));
    });

    test('"your transfer to RAVI has been credited" is money out', () {
      final p = read(
        'Mashreq',
        'Your transfer of AED 500.00 to RAVI KUMAR has been credited to '
            'account ending 9012.',
      );
      expect(p?.direction, isNot(Direction.credit));
    });

    test('"Card Type: Credit" does not turn a purchase round', () {
      final p = read(
        'ADCB',
        'Purchase alert. Card Type: Credit. Card ending 1234. '
            'Amount: AED 120.00 at NOON.',
      );
      expect(p?.direction, Direction.debit);
    });

    test('a code is still a code when the text says debited', () {
      for (final t in [
        '482913 to approve AED 500.00 debited from a/c XX1234. Do not share '
            'this with anyone.',
        'AED 500.00 will be debited from a/c XX1234. 482913 is your number. '
            'Never share it.',
        'Rs 900 debited from a/c XX1234? Use 4471. Do not share OTP.',
      ]) {
        expect(isOtpMessage(t), isTrue, reason: t);
      }
      expect(
        isOtpMessage(
          'A/c *7034 Credited for Rs:27500.00 on 19-11-2026. Never Share '
          'OTP/PIN/CVV',
        ),
        isFalse,
      );
    });

    test('an advert that says credited books nothing', () {
      expect(
        read(
          'Mashreq',
          'Limited time: AED 1,000 bonus credited to new salary accounts. '
              'T&Cs apply.',
        ),
        isNull,
      );
    });

    test('to your beneficiary or biller is not between own accounts', () {
      for (final to in [
        'your beneficiary RAVI KUMAR account ending 9012',
        'your DEWA account 2012345678',
        'your landlord SAEED account ending 9012',
      ]) {
        expect(
          parseOwnTransferNotice(
            'AED 2,000.00 has been transferred from your account ending 1234 '
            'to $to.',
          ),
          isNull,
          reason: to,
        );
      }
      expect(
        parseOwnTransferNotice(
          'AED 2,000.00 has been transferred from your Mashreq account ending '
          '1234 to your savings account ending 9012.',
        ),
        isNotNull,
      );
    });
  });

  group('cards', () {
    OwnAccountRef card(String id, String last4) => OwnAccountRef(
      id: id,
      type: 'credit_card',
      institution: 'Mashreq',
      name: 'Mashreq $id',
      last4: last4,
    );
    final bank = OwnAccountRef(
      id: 'bank',
      type: 'bank',
      institution: 'ENBD',
      name: 'ENBD',
      last4: '1234',
    );

    test('two cards at one bank: neither is picked by the bank name', () {
      final v = classifyOwnTransfer(
        merchant: 'Payment to Mashreq Credit Card',
        text: 'Payment to Mashreq Credit Card AED 610.00',
        direction: Direction.debit,
        source: bank,
        accounts: [bank, card('one', '1111'), card('two', '2222')],
      )!;
      expect(v.kind, OwnTransferKind.cardBill);
      expect(v.counterpartyId, isNull);
    });

    test('cash from a bank\'s ATM is not a payment to its card', () {
      expect(
        classifyOwnTransfer(
          merchant: 'Mashreq ATM',
          text: 'Cash withdrawal of AED 500 at Mashreq ATM',
          direction: Direction.debit,
          source: bank,
          accounts: [bank, card('one', '1111')],
        ),
        isNull,
      );
    });

    test('a card with digits Pulse does not know is not one of these', () {
      expect(
        paysUnknownCard('Payment to card XX9999', [bank, card('a', '1111')]),
        isTrue,
      );
      expect(
        paysUnknownCard('Payment to card XX1111', [bank, card('a', '1111')]),
        isFalse,
      );
    });

    test('a clinic whose UPI name starts like a card is still spending', () {
      for (final id in ['cardiocare.clinic@ybl', 'giftcards@okaxis']) {
        final v = classifyOwnTransfer(
          merchant: id,
          text: 'INR 2,500 sent to $id',
          direction: Direction.debit,
          source: bank,
          accounts: [bank, card('a', '1111')],
        );
        expect(v, isNull, reason: id);
      }
    });
  });

  group('taking it back', () {
    late PulseDatabase db;
    setUp(() async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      db = PulseDatabase(NativeDatabase.memory());
      for (final (id, ccy) in [('uae', 'AED'), ('nre', 'INR')]) {
        await db
            .into(db.accounts)
            .insert(
              AccountsCompanion.insert(
                id: id,
                type: 'bank',
                name: id,
                currency: Value(ccy),
              ),
            );
      }
    });
    tearDown(() => db.close());

    Future<void> add(
      String id,
      String account,
      int minor,
      String ccy,
      String dir, {
      List<String> tags = const [],
      bool reviewed = false,
      String text = 'Transfer',
    }) => db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            id: id,
            accountId: account,
            amountMinor: minor,
            currency: Value(ccy),
            direction: dir,
            merchantRaw: Value(text),
            postedAt: DateTime.now().toUtc().subtract(const Duration(days: 3)),
            source: 'sms',
            tags: Value(jsonEncode(tags)),
            reviewed: Value(reviewed),
          ),
        );
    Future<TxRow> row(String id) =>
        (db.select(db.transactions)..where((t) => t.id.equals(id))).getSingle();
    Future<List<Object?>> state(String id) async {
      final r = await row(id);
      return [
        (jsonDecode(r.tags) as List).where((t) => '$t' != 'maybe').toSet(),
        r.categoryId,
        r.excludeFromBudget,
        r.reviewed,
      ];
    }

    test('undo puts both lines back exactly, and forgets the route', () async {
      await add(
        'd',
        'uae',
        1000000,
        'AED',
        'debit',
        tags: ['remittance', 'rem_ccy:INR', 'rem_dest:22800000', 'x'],
      );
      await add('k', 'nre', 22850000, 'INR', 'credit', reviewed: true);
      final before = [await state('d'), await state('k')];
      await confirmMaybePair(db, 'd', 'k');
      expect((await row('d')).excludeFromBudget, isTrue);
      await reopenMaybePair(db, 'd', 'k');
      final d = await state('d'), k = await state('k');
      (d[0]! as Set).remove('maybe_link:k');
      (k[0]! as Set).remove('maybe_link:d');
      expect([d, k], before);
      expect(await db.setting('transfers.routes.v1'), '[]');
    });

    test('"that was spending" also takes back what was added', () async {
      await add('d', 'uae', 1000000, 'AED', 'debit');
      await add('k', 'nre', 22850000, 'INR', 'credit');
      await confirmMaybePair(db, 'd', 'k');
      await revertOwnTransfer(db, 'd');
      final tags = jsonDecode((await row('d')).tags) as List;
      expect(tags, ['not_transfer']);
      expect((await row('k')).excludeFromBudget, isFalse);
    });

    test('deleting one side frees the other; undo joins them again', () async {
      await add('d', 'uae', 1000000, 'AED', 'debit');
      await add('k', 'nre', 22850000, 'INR', 'credit');
      await confirmMaybePair(db, 'd', 'k');
      Future<void> deleted(DateTime? when) =>
          (db.update(db.transactions)..where((t) => t.id.equals('k'))).write(
            TransactionsCompanion(deletedAt: Value(when)),
          );
      await deleted(DateTime.now().toUtc());
      await releaseOtherSide(db, 'k');
      expect((await row('d')).excludeFromBudget, isFalse);
      expect(jsonDecode((await row('d')).tags), isEmpty);
      await deleted(null);
      await rejoinOtherSide(db, 'k');
      expect((await row('d')).excludeFromBudget, isTrue);
      expect(jsonDecode((await row('d')).tags), contains('link:k'));
      expect(jsonDecode((await row('k')).tags), contains('link:d'));
    });

    test('a statement row folded into its message keeps the link', () async {
      await add('d', 'uae', 1000000, 'AED', 'debit');
      await add('stmt', 'nre', 22850000, 'INR', 'credit');
      await add('sms', 'nre', 22850000, 'INR', 'credit');
      await confirmMaybePair(db, 'd', 'stmt');
      await moveLink(db, 'stmt', 'sms');
      expect(jsonDecode((await row('d')).tags), contains('link:sms'));
      expect(jsonDecode((await row('sms')).tags), contains('link:d'));
      expect((await row('sms')).excludeFromBudget, isTrue);
    });

    test(
      'history already looked through is asked about, not changed',
      () async {
        const ref = 'IMPS Ref 634512340000';
        await db
            .into(db.accounts)
            .insert(
              AccountsCompanion.insert(
                id: 'sav',
                type: 'bank',
                name: 'sav',
                currency: const Value('INR'),
              ),
            );
        await add(
          'd',
          'nre',
          5000000,
          'INR',
          'debit',
          reviewed: true,
          text: ref,
        );
        await add('k', 'sav', 5000000, 'INR', 'credit', text: ref);
        expect(await relinkTransfers(db), 0);
        expect((await row('d')).excludeFromBudget, isFalse);
        expect(jsonDecode((await row('d')).tags), ['maybe_link:k']);
      },
    );
  });
}
