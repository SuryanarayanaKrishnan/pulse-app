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
}
