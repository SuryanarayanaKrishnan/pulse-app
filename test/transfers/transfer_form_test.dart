import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/core/engine/transfer_form.dart';
import 'package:pulse/core/engine/types.dart';

/// Every name, number and amount here is made up (#706).
void main() {
  final at = DateTime.utc(2026, 12, 10, 9);
  ParsedTransaction? read(String t, [String from = 'alerts@mashreq.com']) =>
      defaultParserRegistry.parse(t, sender: from, receivedAt: at);

  group('a transfer confirmation laid out as a form', () {
    test('money to India: the dirhams that left, not the rate', () {
      final p = read(
        'Remit request via Mobile. Your request to India was successful. '
        'Transfer type Fast Remit Country India Reference number RQ10122699 '
        'From ACCOUNT ********4410 To Beneficiary Ravi Menon | *******7733 '
        'Rate 1 AED = 24.10000 INR Transfer Amount INR 24,100.00 '
        'Debit Amount AED 1,000.00 Bank fees Free Status Success',
      )!;
      expect(
        (p.amountMinor, p.currency, p.direction, p.last4, p.merchantRaw),
        (100000, 'AED', Direction.debit, '4410', 'Ravi Menon'),
      );
    });

    test('a fee range from 0 to 1 is not the amount', () {
      final p = read(
        'Local transfer. Your transfer request was processed successfully '
        'Transfer type Local AED From Account ********4410 Transaction date '
        '2026-12-09 15:35:44 To account Harbour Trading LLC '
        '*******************8801 Rate 1 AED = 1.00000 AED Transfer amount AED '
        '640.00 Amount to be debited AED 640.00 Bank fees Range from 0 AED to '
        '1 AED Status Success',
      )!;
      expect((p.amountMinor, p.last4), (64000, '4410'));
      expect(p.merchantRaw, 'Harbour Trading LLC');
      expect(p.postedAt!.toUtc().day, 9);
    });

    test('a card bill, with a bare figure for the amount', () {
      final p = read(
        'Your Credit Card Payment was successful! Your credit card payment was '
        'initiated and ended with success. From ****4410 To Other Credit Card '
        '****6627 Amount 1,250.00 If you did not initiate this request, change '
        'your password.',
      )!;
      expect(
        (p.amountMinor, p.currency, p.direction, p.last4, p.merchantRaw),
        (125000, 'AED', Direction.debit, '4410', 'Card payment'),
      );
    });

    test('failed, pending or scheduled is not read as a form', () {
      for (final s in ['Failed', 'Pending approval', 'Scheduled', 'Rejected']) {
        expect(
          parseTransferForm(
            'Transfer type Local From Account ****4410 To account RAVI MENON '
            '****8801 Transfer amount AED 640.00 Status $s',
          ),
          isNull,
          reason: s,
        );
      }
    });
  });

  test('the card a payment went to is never the account it left', () {
    final p = read(
      'Your credit card payment has been initiated. Your credit card payment '
      'to the following beneficiary has been initiated successfully.\u200b '
      'Reference number : MP01 Amount : AED 1,310.25 Beneficiary nickname : '
      'Blue card Card number : ****6627 Bank name : RIVER BANK You can check '
      'your payment status in the app.',
    )!;
    expect(
      (p.amountMinor, p.direction, p.last4, p.merchantRaw),
      (131025, Direction.debit, null, 'RIVER BANK'),
    );
  });

  test('a debit printed with a minus sign', () {
    final p = read(
      'Your AC No:XXXXXXXX4410 is debited with AED -715.00 for Instant '
      'Payments. Login to Online Banking for details',
    )!;
    expect((p.amountMinor, p.direction), (71500, Direction.debit));
  });

  test('a figure the bank left out is never filled from the balance', () {
    expect(
      read(
        'Card Transaction Card ending with: 6627 Amount: USD At: Book Shop '
            'Date: 09-12-2026 Available Balance: AED 4,100.00',
        'donotreply@bankfab.com',
      ),
      isNull,
    );
  });

  test('a refund in dollars never takes the limit, in Arabic either', () {
    final p = read(
      'Amount of USD 9.50 from GAME STORE has been credited to your card ending '
          '6627. Available Limit is AED 8,200.00 تم إعادة مبلغ 9.50 USD من GAME '
          'STORE. الحد المتوفر هو 8,200.00 AED.',
      'alert@emiratesnbd.com',
    )!;
    expect(
      (p.amountMinor, p.currency, p.direction),
      (950, 'USD', Direction.credit),
    );
  });

  test('an advert with prices is not a payment', () {
    for (final t in [
      'Get a gift card when you send money home. Complete an international '
          'remittance to get a scratch card worth up to AED 300 with each '
          'transaction. AED 1,000 to 2,000 Get AED 10 to 50',
      'Send money to 30 countries. Free transfers to India continue. Real-time '
          'transfers to more countries with a fee of up to AED 21.00',
    ]) {
      expect(read(t), isNull, reason: t);
    }
  });
}
