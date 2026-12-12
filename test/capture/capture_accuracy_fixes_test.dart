import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/apple_shortcut.dart';
import 'package:pulse/core/engine/dedupe.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';

/// The causes the capture accuracy run found (synthetic texts only): FAB
/// one-field-a-line alerts lost the shop, a Wio cash withdrawal was not read,
/// a Wallet Shortcut's "Apple Pay" heading became the shop, a station number
/// ("ENOC 1043") was read as the amount, and a tap plus its bank text stayed
/// two payments.
final _at = DateTime.utc(2026, 11, 5, 9);

ParsedTransaction? sms(String text, String sender) =>
    defaultParserRegistry.parse(text, sender: sender, receivedAt: _at);

ShortcutTransaction? wallet(String text) =>
    ShortcutTransaction.fromWalletText(text, now: _at);

void main() {
  group('FAB alerts with one field a line', () {
    test('a purchase keeps the shop', () {
      final p = sms(
        'Credit Card Purchase\nCard No XXXX9407\nAED 942.15\n'
            'SPINNEYS JUMEIRAH AE\n02/11/26 15:36\nAvailable Balance AED 1,000.00',
        'FAB',
      )!;
      expect(p.amountMinor, 94215);
      expect(p.merchantRaw, 'SPINNEYS JUMEIRAH AE');
      expect(p.last4, '9407');
    });

    test('a foreign purchase keeps its currency and shop', () {
      final p = sms(
        'Credit Card Purchase\nCard No XXXX1469\nEUR 121.67\n'
            'SPOTIFY STOCKHOLM\n03/12/26 09:00\nAvailable Balance AED 50.00',
        'FAB',
      )!;
      expect((p.amountMinor, p.currency), (12167, 'EUR'));
      expect(p.merchantRaw, 'SPOTIFY STOCKHOLM');
    });

    test('a debit card wording and a shop name with a slash', () {
      final p = sms(
        'Debit Card Purchase\nCard No XXXX2210\nAED 64.00\n'
            'APPLE.COM/BILL\n04/12/26 08:10',
        'FAB',
      )!;
      expect(p.merchantRaw, 'APPLE.COM/BILL');
      expect(p.last4, '2210');
    });
  });

  group('cash withdrawals', () {
    test('Wio: amount, card and the ATM', () {
      final p = sms(
        'Cash withdrawal of AED 500 at ENBD ATM using your Wio Personal '
            'card ending with 0309.',
        'Wio',
      )!;
      expect(p.amountMinor, 50000);
      expect(p.last4, '0309');
      expect(p.merchantRaw, 'ENBD ATM');
      expect(p.direction, Direction.debit);
    });

    test('a long card name between the amount and the digits', () {
      final p = sms(
        'ATM withdrawal of AED 1,000.00 from your Wio Personal Debit card '
            'ending with 4411 at MASHREQ ATM.',
        'Wio',
      )!;
      expect(p.amountMinor, 100000);
      expect(p.last4, '4411');
    });
  });

  group('Wallet Shortcut text', () {
    test('the "Apple Pay" heading is not the shop', () {
      final w = wallet(
        'Apple Pay\nLULU HYPERMARKET\nAED 543.10\nVisa •••• 8710',
      )!;
      expect(w.merchant, 'LULU HYPERMARKET');
      expect(w.amountMinor, 54310);
      expect(w.last4, '8710');
    });

    test('a station number is part of the name, not the amount', () {
      final w = wallet('ENOC 1043 AED 670.96')!;
      expect(w.amountMinor, 67096);
      expect(w.merchant, 'ENOC 1043');
    });

    test('a station number on its own line under the heading', () {
      final w = wallet('Apple Pay\nENOC 1043\nAED 154.72\nVisa •••• 3721')!;
      expect(w.amountMinor, 15472);
      expect(w.merchant, 'ENOC 1043');
    });

    test('amount first still reads, with the number after the currency', () {
      final w = wallet('45.50 AED at ADNOC 221')!;
      expect(w.amountMinor, 4550);
      expect(w.merchant, 'ADNOC 221');
    });

    test('with no shop at all it stays "Apple Pay"', () {
      final w = wallet('Apple Pay\nAED 20.00\nVisa •••• 1111')!;
      expect(w.merchant, 'Apple Pay');
      expect(w.amountMinor, 2000);
    });
  });

  group('a tap and the bank text for it', () {
    test('a tap with no shop name neither matches nor rules out a shop', () {
      expect(captureMerchantScore('Apple Pay', 'LULU HYPERMARKET'), isNull);
      expect(captureMerchantScore('LULU', 'Apple Pay'), isNull);
      // Statement matching is unchanged.
      expect(merchantScore('Apple Pay', 'APPLE.COM/BILL'), isNotNull);
    });

    late PulseDatabase db;
    late IngestPipeline pipe;
    setUp(() {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      db = PulseDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      pipe = IngestPipeline(db, clock: () => _at);
      addTearDown(pipe.dispose);
    });

    Future<void> tap(String text) async {
      final w = wallet(text)!;
      await pipe.ingest(
        IngestInput(
          channel: TxnSource.appleShortcut,
          receivedAt: _at,
          externalId: 'tap$text',
          fields: IngestFields(
            amountMinor: w.amountMinor,
            currency: w.currency,
            merchant: w.merchant,
            last4: w.last4,
            postedAt: _at,
          ),
        ),
      );
    }

    Future<void> text(String body) => pipe.ingest(
      IngestInput(
        channel: TxnSource.sms,
        sender: 'EMIRATESNBD',
        rawText: body,
        receivedAt: _at.add(const Duration(minutes: 1)),
      ),
    );

    Future<int> count() async =>
        (await db.select(db.transactions).get()).length;

    test('heading, shop and card: one payment', () async {
      await tap('Apple Pay\nLulu Hypermarket\nAED 674.32\nVisa •••• 6020');
      await text(
        'Purchase of AED 674.32 with Credit Card ending 6020 at '
        'LULU HYPERMARKET, AL BARSHA. Avl Cr. Limit is AED 19,896.78',
      );
      expect(await count(), 1);
    });

    test('a tap with no shop name and its text: one payment', () async {
      await tap('Apple Pay\nAED 62.09\nVisa •••• 6020');
      await text(
        'Purchase of AED 62.09 with Credit Card ending 6020 at ENOC 1043, '
        'DUBAI. Avl Cr. Limit is AED 9,000.00',
      );
      expect(await count(), 1);
    });

    test('a tap and a text for another shop stay two', () async {
      await tap('Apple Pay\nStarbucks\nAED 18.00\nVisa •••• 6020');
      await text(
        'Purchase of AED 18.00 with Credit Card ending 6020 at CAFE NERO, '
        'DUBAI. Avl Cr. Limit is AED 9,000.00',
      );
      expect(await count(), 2);
    });
  });

  group('labelled lines in any order', () {
    test('an ATM withdrawal: amount, card and the ATM', () {
      final p = sms(
        'ATM Cash Withdrawal\nCard Ending: 7179\nAt: ENBD ATM DUBAI MALL\n'
            'Amount: AED 500.00\nDate: 27/11/2026, 18:48\n'
            'Available Balance: AED 1,436.17',
        'EI SMS',
      )!;
      expect((p.amountMinor, p.last4), (50000, '7179'));
      expect(p.merchantRaw, 'ENBD ATM DUBAI MALL');
      expect(p.direction, Direction.debit);
    });

    test('amount before the card, a location label', () {
      final p = sms(
        'Cash Withdrawal\nAmount: AED 1,000.00\nCard: XXXX4421\n'
            'Location: ADCB ATM, Deira\nDate: 01/12/2026 09:12',
        'EI SMS',
      )!;
      expect((p.amountMinor, p.last4), (100000, '4421'));
      expect(p.merchantRaw, startsWith('ADCB ATM'));
    });

    test('a merchant label and a masked card number', () {
      final p = sms(
        'Debit Card Transaction\nCard No.: ****3321\n'
            'Merchant: CARREFOUR CITY CENTRE\nAmount: AED 210.50\nDate: 03/12/2026',
        'EI SMS',
      )!;
      expect(p.merchantRaw, 'CARREFOUR CITY CENTRE');
      expect(p.last4, '3321');
    });
  });

  group('FAB purchase with an account line', () {
    test('the card digits are the card, not the account', () {
      final p = sms(
        'Debit Card Purchase\nAccount XXXX5678\nCard XXXX1234\nAED 99.99\n'
            'AMAZON AE DUBAI AE\n12/03/26 11:20\nAvailable Balance AED 6,000.00',
        'FAB',
      )!;
      expect(p.last4, '1234');
      expect(p.merchantRaw, 'AMAZON AE DUBAI AE');
    });

    test('labelled numbers and a Debit line', () {
      final p = sms(
        'Debit Card Purchase\nDebit\nAccount No XXXX5678\nCard No XXXX4321\n'
            'AED 15.00\nTALABAT DUBAI\n12/03/26 11:20',
        'FAB',
      )!;
      expect((p.amountMinor, p.last4), (1500, '4321'));
      expect(p.merchantRaw, 'TALABAT DUBAI');
    });
  });

  group('payment plan adverts in any wording never book', () {
    for (final text in [
      'Enjoy 0% Easy Payment Plan on your recent purchase of AED 2,499.00 at '
          'SHARAF DG. Call 600 52 5500 to book. T&Cs apply.',
      'Your purchase of AED 3,200 at EMAX qualifies for a 0% Easy Payment '
          'Plan for 6 months. Reply EPP to opt in.',
      'Turn your AED 1,850.00 spend at IKEA into 12 interest-free monthly '
          'payments with Flexi Pay. Visit the app today.',
    ]) {
      test(text.substring(0, 30), () => expect(sms(text, 'FAB'), isNull));
    }

    test('a real purchase with a plan footer still books', () {
      final p = sms(
        'Purchase of AED 450.00 with Credit Card ending 1234 at SHARAF DG, '
            'DUBAI. Convert to a 0% payment plan in the app.',
        'ENBD',
      )!;
      expect(p.amountMinor, 45000);
    });

    test("a plan's own payment that went out still books", () {
      expect(
        sms(
          'Your EMI of AED 200.00 for plan 1234 has been debited from card '
              'ending 1234.',
          'ENBD',
        )?.amountMinor,
        20000,
      );
    });
  });

  group('wallet shop names with an ampersand', () {
    for (final (text, shop) in [
      ('H&M AED 149.00', 'H&M'),
      ('Apple Pay\nB&Q\nAED 35.00', 'B&Q'),
      ('Paid AED 149.00 at H&amp;M using card ending 1234', 'H&M'),
      ('M&S AED 20.00', 'M&S'),
    ]) {
      test(shop, () => expect(wallet(text)!.merchant, shop));
    }
  });
}
