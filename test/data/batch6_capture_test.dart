import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/ai/sms_fallback.dart';
import 'package:pulse/core/engine/own_transfers.dart';
import 'package:pulse/core/engine/sms_parser.dart'
    show ParsedTransaction, ParserRegistry;
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/core/engine/unread_message.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';

/// What the 12 Dec re-measure missed, on a fresh install each time: card bill
/// debits with no card digits, either order; Standard Chartered receipts;
/// wallet top-ups from a card; wallet apps' plain wordings and receipt
/// emails; and the "Couldn't read" list for anything no reader is sure of,
/// with the on-device AI in between and its guards. All messages synthetic.
void main() {
  final now = DateTime.utc(2026, 11, 28, 8);
  late PulseDatabase db;
  late IngestPipeline pipe;
  var n = 0;

  Future<IngestPipeline> fresh({
    Future<ParsedTransaction?> Function(IngestInput)? ai,
    ParserRegistry? registry,
  }) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    pipe = IngestPipeline(
      db,
      clock: () => now,
      aiFallback: ai,
      registry: registry,
    );
    addTearDown(pipe.dispose);
    return pipe;
  }

  Future<IngestOutcome> say(
    String sender,
    String body, {
    int hours = 0,
    TxnSource channel = TxnSource.sms,
  }) => pipe.ingest(
    IngestInput(
      channel: channel,
      externalId: 'b6-${n++}',
      rawText: body,
      sender: sender,
      receivedAt: now.add(Duration(hours: hours)),
    ),
  );

  Future<List<TxRow>> live() =>
      (db.select(db.transactions)..where((t) => t.deletedAt.isNull())).get();
  List<String> tags(TxRow r) => [for (final t in jsonDecode(r.tags)) '$t'];
  Future<String> accountName(TxRow r) async => (await (db.select(
    db.accounts,
  )..where((a) => a.id.equals(r.accountId))).getSingle()).name;

  /// One payment into the card, out of spending.
  Future<void> oneCardBill(int minor) async {
    final rows = await live();
    expect(rows, hasLength(1), reason: rows.map((r) => r.merchantRaw).join());
    final r = rows.single;
    expect(r.direction, 'credit');
    expect(r.amountMinor, minor);
    expect(r.excludeFromBudget, isTrue);
    expect(tags(r), containsAll([ownTransferTag, cardBillTag]));
  }

  group('card bill debits with no card digits', () {
    const eiDebit =
        'Dear Customer, AED 1,500.00 has been debited from your account '
        '0123XXXX456 towards payment of credit card.';
    const eiReceipt =
        'Payment of AED 1,500.00 has been received towards your Credit Card '
        'ending 7890. Thank you.';

    test('Emirates Islamic: debit, then the receipt the next day', () async {
      await fresh();
      await say('EI SMS', eiDebit);
      await say('EI SMS', eiReceipt, hours: 20);
      await oneCardBill(150000);
    });

    test('receipt first, bank debit a day later', () async {
      await fresh();
      await say('EI SMS', eiReceipt);
      await say('EI SMS', eiDebit, hours: 24);
      await oneCardBill(150000);
    });

    test('the debit alone is a transfer, never spending', () async {
      await fresh();
      await say('EI SMS', eiDebit);
      final r = (await live()).single;
      expect(r.direction, 'debit');
      expect(r.excludeFromBudget, isTrue);
      expect(tags(r), contains(cardBillTag));
    });

    for (final (name, sender, debit, receipt) in [
      (
        '"deducted from your account as payment to your Card"',
        'EmiratesNBD',
        'AED 900.00 has been deducted from your account XXX456 as payment '
            'to your Card.',
        'We confirm receipt of your payment of AED 900.00 towards your '
            'Credit Card ending 1234.',
      ),
      (
        '"transferred from your account to your credit card"',
        'ADCBAlert',
        'AED 700.00 has been transferred from your account XXX456 to your '
            'credit card.',
        'Thank you. We have received your payment of AED 700.00 for ADCB '
            'Credit Card XXX4321.',
      ),
    ]) {
      test('$name folds with the receipt', () async {
        await fresh();
        await say(sender, debit);
        await say(sender, receipt, hours: 3);
        await oneCardBill(
          int.parse(RegExp(r'(\d+)\.00').firstMatch(debit)![1]!) * 100,
        );
      });
    }
  });

  group('Standard Chartered "card payment received"', () {
    for (final body in [
      'Card payment received. AED 2,000.00 has been credited to your '
          'Standard Chartered credit card ending 4567.',
      'Dear Client, we have received your card payment of AED 2,000.00 for '
          'your credit card ending 4567. Thank you.',
      'Card payment received. Thank you for your payment of AED 2,000.00 to '
          'your Standard Chartered Credit Card.',
    ]) {
      test(body.substring(0, 40), () async {
        await fresh();
        await say('StanChart', body);
        await oneCardBill(200000);
      });
    }
  });

  group('wallets', () {
    test('a card top-up is a transfer; the wallet spends count once', () async {
      await fresh();
      await say(
        'EmiratesNBD',
        'Purchase of AED 200.00 with Credit Card ending 1234 at CAREEM PAY '
            'TOP UP, DUBAI. Avl Cr. Limit is AED 15,000.00',
      );
      await say(
        'CareemPay',
        'Your Careem Pay wallet has been topped up with AED 200.00.',
      );
      await say(
        'CareemPay',
        'AED 45.00 paid to Talabat from your Careem Pay wallet.',
        hours: 3,
      );
      final spending = [
        for (final r in await live())
          if (!r.excludeFromBudget && r.direction == 'debit') r,
      ];
      expect(spending.map((r) => r.amountMinor), [4500]);
      expect(spending.single.merchantRaw, 'Talabat');
    });

    test('a card top-up with no wallet message is still a transfer', () async {
      await fresh();
      await say(
        'EmiratesNBD',
        'Purchase of AED 200.00 with Credit Card ending 1234 at CAREEM PAY '
            'TOP UP, DUBAI. Avl Cr. Limit is AED 15,000.00',
      );
      final r = (await live()).single;
      expect(r.excludeFromBudget, isTrue);
      expect(tags(r), contains(ownTransferTag));
    });

    test('plain wallet wordings from a wallet sender', () async {
      await fresh();
      await say('Payit', 'AED 30.00 paid to Spinneys.');
      await say('Payit', 'You received AED 100.00 from Omar.', hours: 1);
      await say('Payit', 'Wallet topped up with AED 250.00.', hours: 2);
      final rows = await live();
      expect(rows, hasLength(3));
      final byAmount = {for (final r in rows) r.amountMinor: r};
      expect(byAmount[3000]!.direction, 'debit');
      expect(byAmount[3000]!.merchantRaw, 'Spinneys');
      expect(byAmount[10000]!.direction, 'credit');
      expect(byAmount[25000]!.excludeFromBudget, isTrue);
      for (final r in rows) {
        expect(await accountName(r), 'Payit wallet');
      }
    });

    test('Careem Pay receipt emails', () async {
      await fresh();
      await say(
        'no-reply@careem.com',
        'Careem Pay receipt\nYou paid AED 32.50 to Starbucks Dubai Mall\n'
            'Paid with Careem Pay balance\nTransaction ID 123456',
        channel: TxnSource.email,
      );
      await say(
        'pay@careem.com',
        'Thanks for using Careem Pay. Payment of AED 18.00 to Costa Coffee '
            'was successful.',
        hours: 1,
        channel: TxnSource.email,
      );
      final rows = await live();
      expect(
        {for (final r in rows) r.merchantRaw: r.amountMinor},
        {'Starbucks Dubai Mall': 3250, 'Costa Coffee': 1800},
      );
    });
  });

  group('"Couldn\'t read, tap to review"', () {
    const odd =
        'Your a/c XXX123 shows a movement of AED 77.00 at KIOSK on 12/12.';

    test('a bank-looking message nobody reads waits, never dropped', () async {
      await fresh();
      final o = await say('ZetaBank', odd);
      expect(o.reason, 'couldnt_read');
      expect(await live(), isEmpty);
      final waiting = await pipe.unreadMessages();
      expect(waiting, hasLength(1));
      expect(waiting.single.guess!.amountMinor, 7700);
      expect(waiting.single.guess!.currency, 'AED');
      expect(waiting.single.guess!.last4, isNull);
      // The same message again does not wait twice.
      await pipe.ingest(
        IngestInput(
          channel: TxnSource.sms,
          externalId: 'same',
          rawText: odd,
          sender: 'ZetaBank',
          receivedAt: now,
        ),
      );
      await pipe.ingest(
        IngestInput(
          channel: TxnSource.sms,
          externalId: 'same',
          rawText: odd,
          sender: 'ZetaBank',
          receivedAt: now,
        ),
      );
      expect(await pipe.unreadMessages(), hasLength(2));
    });

    test('one tap adds it, marked for the statement check', () async {
      await fresh();
      await say('ZetaBank', odd);
      final u = (await pipe.unreadMessages()).single;
      final o = await pipe.addUnread(
        u.id,
        amountMinor: u.guess!.amountMinor,
        currency: u.guess!.currency,
        direction: u.guess!.direction,
      );
      expect(o.isNew, isTrue);
      final r = (await live()).single;
      expect(r.amountMinor, 7700);
      expect(r.direction, 'debit');
      expect(tags(r), contains(addedFromUnreadTag));
      expect(await pipe.unreadMessages(), isEmpty);
    });

    test('"Not a payment" sets it aside', () async {
      await fresh();
      await say('ZetaBank', odd);
      await pipe.dismissUnread((await pipe.unreadMessages()).single.id);
      expect(await pipe.unreadMessages(), isEmpty);
      expect(await live(), isEmpty);
    });

    test('adverts, codes, reminders and failed payments never wait', () async {
      await fresh();
      for (final (s, body) in [
        (
          'ZetaBank',
          'Spend AED 500 with your card ending 1234 and win AED 50,000!',
        ),
        (
          'ZetaBank',
          'Your OTP for AED 77.00 at KIOSK on card XXX123 is 482913.',
        ),
        ('ZetaBank', 'Your card XXX123 payment of AED 900.00 is due on 15/12.'),
        (
          'ZetaBank',
          'Your transaction of AED 77.00 on card XXX123 was declined.',
        ),
        ('Spinneys', 'Weekend deal: AED 20 off when you spend AED 200!'),
      ]) {
        await say(s, body);
      }
      expect(await pipe.unreadMessages(), isEmpty);
      expect(await live(), isEmpty);
    });

    test('a later statement settles it', () async {
      await fresh();
      await say('ZetaBank', odd);
      final acct = await db.select(db.accounts).get();
      expect(acct, isEmpty);
      // A statement row of the same amount two days later.
      final id = 'stmt-row';
      await db.customStatement(
        "INSERT INTO accounts (id, type, name) VALUES ('a1', 'bank', 'Zeta')",
      );
      await db.customStatement(
        'INSERT INTO transactions (id, account_id, amount_minor, currency, '
        "direction, posted_at, source, sources) VALUES ('$id', 'a1', 7700, "
        "'AED', 'debit', ${now.add(const Duration(days: 2)).millisecondsSinceEpoch ~/ 1000}, "
        "'statement', '[\"statement\"]')",
      );
      expect(await pipe.reconcileUnreadWithStatement(), 1);
      expect(await pipe.unreadMessages(), isEmpty);
    });
  });

  group('on-device AI between the rules and the list', () {
    // From a bank the app knows (the AI is only asked about banks and
    // wallets), with no templates at all: a wording nothing else reads.
    const odd =
        'Movement on a/c XXX123: AED 77.00, KIOSK MARINA, 12/12, debited.';
    const bank = 'ADCBAlert';

    AiSmsFallback ai(List<String> answers) => AiSmsFallback(
      model: FakeLocalModel(answers),
      store: LearnedTemplateStore(MemoryKvStore()),
    );

    Future<ParsedTransaction?> Function(IngestInput) wire(AiSmsFallback f) =>
        (input) => f.parse(
          input.rawText ?? '',
          sender: input.sender,
          institution: input.institution,
          receivedAt: input.receivedAt,
        );

    test('a good answer books, tagged as read by the AI', () async {
      final f = ai([
        '{"is_transaction":true,"amount":"77.00","currency":"AED",'
            '"direction":"debit","merchant":"KIOSK MARINA","last4":null}',
      ]);
      await fresh(ai: wire(f), registry: ParserRegistry());
      await say(bank, odd);
      final r = (await live()).single;
      expect(r.amountMinor, 7700);
      expect(r.merchantRaw, 'KIOSK MARINA');
      expect(tags(r), contains(aiReadTag));
      expect(await pipe.unreadMessages(), isEmpty);
    });

    for (final (name, answer) in [
      (
        'an invented amount',
        '{"is_transaction":true,"amount":"770.00","currency":"AED",'
            '"direction":"debit","merchant":"KIOSK MARINA","last4":null}',
      ),
      (
        'a currency not in the text',
        '{"is_transaction":true,"amount":"77.00","currency":"USD",'
            '"direction":"debit","merchant":null,"last4":null}',
      ),
      (
        'the wrong direction',
        '{"is_transaction":true,"amount":"77.00","currency":"AED",'
            '"direction":"credit","merchant":null,"last4":null}',
      ),
      ('a broken reply', 'Sure! It is a payment of 77 dirhams.'),
    ]) {
      test('$name is thrown out and waits in the list', () async {
        final f = ai([answer]);
        await fresh(ai: wire(f), registry: ParserRegistry());
        await say(bank, odd);
        expect(await live(), isEmpty);
        expect(await pipe.unreadMessages(), hasLength(1));
        expect(f.modelCalls, 1);
      });
    }

    test('an advert the AI calls a payment never books', () async {
      final f = ai([
        '{"is_transaction":true,"amount":"50000","currency":"AED",'
            '"direction":"credit","merchant":null,"last4":"1234"}',
      ]);
      await fresh(ai: wire(f), registry: ParserRegistry());
      await say(
        bank,
        'Spend AED 500 with your card ending 1234 and win AED 50,000!',
      );
      expect(await live(), isEmpty);
      expect(f.modelCalls, 0, reason: 'adverts never reach the model');
    });

    test('the guard itself: direction must agree with the words', () {
      expect(directionFromWords('AED 77 debited from a/c'), Direction.debit);
      expect(directionFromWords('AED 77 credited to a/c'), Direction.credit);
      expect(directionFromWords('AED 77 at KIOSK'), isNull);
      expect(
        validateReading(
          const ModelReading(
            isTransaction: true,
            amount: '77.00',
            currency: 'AED',
            direction: 'credit',
          ),
          odd,
        ),
        isNull,
      );
    });
  });
}
