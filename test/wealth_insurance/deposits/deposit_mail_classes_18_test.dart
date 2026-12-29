import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/deposit_mail.dart';

/// FD advice classes from the eighteenth unseen batch (#760), written as
/// fresh variants in new wording (not copies of the batch): the kind as one
/// scored decision over what the words state (a past "matured" or
/// "proceeds credited" is a maturity, "due for maturity" with a standing
/// renewal instruction to change is the bank's advance notice, a past
/// "renewed" is a renewal even with no start date or principal); app
/// notification digests split into their items first, so only the item
/// that names the deposit is read; short labels ("Start 12-Jan-2027",
/// "Start dt"). Each class has an overreach guard. Synthetic only:
/// made-up names, numbers and amounts.

DepositAdvice? _read(String from, String subject, String body) =>
    detectDepositAdvice(from: from, subject: subject, body: body);

/// The fields as "kind|bank|country|currency|principal|rate|start|maturity|
/// maturity amount|last4", null for a field the advice leaves empty.
String _fields(DepositAdvice a) => [
  a.kind.name,
  a.bank,
  a.country,
  a.currency,
  a.principal,
  a.rateBps,
  a.startOn,
  a.maturesOn,
  a.maturityAmountMinor,
  a.last4,
].map((v) => v?.toString() ?? 'null').join('|');

void main() {
  group('the kind as one scored decision over signals', () {
    // (words, the kind they call, the signals that fire).
    final table = <(String, DepositKindCall?, Set<String>)>[
      (
        'Your deposit has matured on 4 Feb 2027.',
        DepositKindCall.matured,
        {'matured_past'},
      ),
      (
        'The maturity proceeds of AED 51,200.00 were credited to your '
            'account.',
        DepositKindCall.matured,
        {'proceeds_credited'},
      ),
      (
        'Maturity proceeds of deposit no. 4410 credited to a/c XX9912.',
        DepositKindCall.matured,
        {'proceeds_credited'},
      ),
      (
        'Maturity proceeds will be credited to your account on 3 Mar.',
        null,
        {},
      ),
      (
        'The deposit would have matured on 5 May 2027 had it run its term.',
        null,
        {},
      ),
      (
        'Your TD 4410 is auto renewed for 1 year.',
        DepositKindCall.renewed,
        {'renewed_past'},
      ),
      ('Your deposit will be renewed automatically on maturity.', null, {}),
      (
        'Deposit 2231 due for maturity on 9 Feb 2027. To modify your renewal '
            'instruction call us.',
        DepositKindCall.renewalNotice,
        {'due_future', 'instruction'},
      ),
      ('Deposit 2231 due for maturity on 9 Feb 2027.', null, {'due_future'}),
      (
        'Your deposit is due for maturity. Kindly submit your maturity '
            'instructions.',
        null,
        {'due_future'},
      ),
      (
        'Your deposit matured on 1 Feb 2027 and has been renewed for 12 '
            'months.',
        DepositKindCall.renewed,
        {'matured_past', 'renewed_past'},
      ),
      (
        'Your FD was closed before maturity at your request.',
        DepositKindCall.closed,
        {'closed_early'},
      ),
      (
        'Your FD has been booked successfully.',
        DepositKindCall.opened,
        {'opened_past'},
      ),
      // A conditional sentence decides nothing.
      ('If the deposit is closed before maturity a penalty applies.', null, {}),
    ];
    for (final (words, call, fired) in table) {
      test(words, () {
        final v = depositKindVote(words);
        expect(v.call, call);
        expect(v.fired, fired);
      });
    }
  });

  group('maturity advices: proceeds credited', () {
    test('matured with no deposit number: payout, date and bank', () {
      final a = _read(
        'Kotak Mahindra Bank <fdalerts@kotak.com>',
        'Term deposit paid out',
        'Dear customer,\n'
            'Your term deposit reached maturity on 14-Jan-2027; the proceeds '
            'have been credited to your linked account XXXX5521.\n'
            'Maturity date : 14/01/2027\n'
            'Payout amount : Rs. 4,12,880.00\n',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'matured|Kotak Mahindra Bank|IN|INR|null|null|null|2027-01-14|'
        '41288000|null',
      );
      // The account paid into is never the deposit's number.
      expect(a.matchKey, isNull);
    });

    test('guard: the same mail said before the day stays out', () {
      final a = _read(
        'Kotak Mahindra Bank <fdalerts@kotak.com>',
        'Term deposit maturity',
        'Dear customer,\n'
            'Your term deposit will reach maturity on 14-Jan-2027; the '
            'proceeds will be credited to your linked account XXXX5521.\n'
            'Maturity date : 14/01/2027\n'
            'Payout amount : Rs. 4,12,880.00\n',
      );
      expect(a, isNull);
    });

    test('a text message: proceeds first, then the deposit\'s own fields', () {
      final a = _read(
        'VM-HDFCBK',
        '',
        'Maturity proceeds Rs 2,10,400.50 of deposit no 5012338841 credited '
            'to a/c XX9912 on 03-Feb-2027. Deposit amt Rs 2,00,000.00. Start '
            'dt 03-Feb-2026. ROI 5.20%. HDFC Bank',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'matured|HDFC Bank|IN|INR|20000000|520|2026-02-03|2027-02-03|'
        '21040050|8841',
      );
    });

    test('guard: an interest payout credited is no maturity', () {
      final a = _read(
        'VM-HDFCBK',
        '',
        'Interest of Rs 1,250.00 on FD 5012338841 credited to a/c XX9912 on '
            '03-Feb-2027. HDFC Bank',
      );
      expect(a, isNull);
    });

    test('guard: interest proceeds credited are no maturity', () {
      final a = _read(
        'HDFC Bank <alerts@hdfcbank.net>',
        'Deposit update',
        'The monthly interest proceeds of your term deposit 501233884411 '
            'have been credited to a/c XX9912 on 05-01-2027. Amount Rs '
            '1,250.00.',
      );
      expect(a, isNull);
      expect(
        depositKindVote('The interest proceeds of your FD were credited.').fired
            .contains('proceeds_credited'),
        isFalse,
      );
    });

    test('an Islamic deposit matured with no money printed: number and '
        'dates only', () {
      final a = _read(
        'Dubai Islamic Bank <alerts@dib.ae>',
        'Deposit matured',
        'Your Mudaraba Term Deposit matured on 10 March 2027 and the '
            'proceeds were credited to your account ending 4410.\n'
            'Deposit number 330019920018\n'
            'Profit rate 3.9%\n'
            'Value date 10.03.2026\n'
            'Maturity date 10 March 2027\n',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'matured|Dubai Islamic Bank|AE|AED|null|390|2026-03-10|2027-03-10|'
        'null|0018',
      );
      expect(a.canAddHolding, isFalse);
    });

    test('guard: matured with no money and no number stays out', () {
      final a = _read(
        'Dubai Islamic Bank <alerts@dib.ae>',
        'Deposit matured',
        'Your Mudaraba Term Deposit matured on 10 March 2027 and the '
            'proceeds were credited to your account.\n',
      );
      expect(a, isNull);
    });
  });

  group('advance notices: due for maturity with a renewal instruction', () {
    test('the amount after "due for maturity on" is the deposit\'s', () {
      final a = _read(
        'Axis Bank <alerts@axisbank.com>',
        '',
        'Dear Customer, your FD XX6610 is due for maturity on 18 Feb 2027. '
            'Amount Rs 3,40,000.00. ROI 7.05% p.a. To modify the renewal '
            'instruction, log in to internet banking. Axis Bank',
      );
      expect(a, isNotNull);
      expect(a!.renewalNotice, isTrue);
      expect(a.canAddHolding, isFalse);
      expect(
        _fields(a),
        'renewed|Axis Bank|IN|INR|34000000|705|null|2027-02-18|null|6610',
      );
    });

    test('with its maturity value under its own label', () {
      final a = _read(
        'Axis Bank <alerts@axisbank.com>',
        '',
        'Dear Customer, your FD XX6610 is due for maturity on 18 Feb 2027. '
            'Amount Rs 3,40,000.00. Maturity value Rs 3,64,118.40. To change '
            'renewal instruction visit any branch. Axis Bank',
      );
      expect(a, isNotNull);
      expect(a!.renewalNotice, isTrue);
      expect(a.principal, 34000000);
      expect(a.maturityAmountMinor, 36411840);
    });

    test('guard: a reminder that asks for an instruction stays out', () {
      final a = _read(
        'Axis Bank <alerts@axisbank.com>',
        '',
        'Dear Customer, your FD XX6610 is due for maturity on 18 Feb 2027. '
            'Amount Rs 3,40,000.00. Please submit your renewal instruction '
            'at the earliest. Axis Bank',
      );
      expect(a, isNull);
    });

    test('guard: "Maturity dt X. Amt Y" still binds Y as the maturity '
        'amount', () {
      final a = _read(
        'JD-AXISBK',
        '',
        'TD A/c 9172004418833 renewed for Rs 1,20,000 on 11.03.2027. Mat dt '
            '11.03.2028. Amt Rs. 1,28,580.00. -Axis Bank',
      );
      expect(a, isNotNull);
      expect(a!.principal, 12000000);
      expect(a.maturityAmountMinor, 12858000);
    });
  });

  group('renewals with no start date or principal', () {
    test('rolled over: rate, new maturity and maturity value', () {
      final a = _read(
        'Mashreq <alerts@mashreq.com>',
        'Deposit rolled over',
        'Your Fixed Deposit has been rolled over.\n'
            'Deposit No.: 019922114455\n'
            'Revised profit rate: 4.25%\n'
            'Tenure: 6 months\n'
            'Next maturity date: 02/08/2027\n'
            'Maturity value: AED 104,250.00\n',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'renewed|Mashreq|AE|AED|null|425|null|2027-08-02|10425000|4455',
      );
      expect(a.canAddHolding, isFalse);
    });

    test('guard: "will be rolled over" is no renewal advice', () {
      final a = _read(
        'Mashreq <alerts@mashreq.com>',
        'Reminder: deposit maturing soon',
        'Your Fixed Deposit is maturing soon. If we do not hear from you it '
            'will be rolled over.\n'
            'Deposit No.: 019922114455\n'
            'Maturity value: AED 104,250.00\n',
      );
      expect(a == null || a.renewalNotice, isTrue);
    });
  });

  group('app notification digests: the deposit\'s own item only', () {
    test('another item\'s amount and card number are never the deposit\'s', () {
      final a = _read(
        'Bank of Baroda <digest@bobapp.example>',
        'Your notifications',
        'You have 3 new notifications\n'
            '[09:14] Paytm: You paid ₹420 to a merchant\n'
            '[09:02] Bank of Baroda: FD A/c XX7731 opened for Rs.2,75,000.00 '
            '@6.85% p.a. on 07/01/2027, maturity 07/01/2028. -Bank of Baroda\n'
            '[08:40] CRED: Payment due on card ending 9921\n',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|Bank of Baroda|IN|INR|27500000|685|2027-01-07|2028-01-07|'
        'null|7731',
      );
    });

    test('an app\'s item signed by the bank that holds the deposit', () {
      final a = _read(
        'Jupiter <digest@jupiterapp.example>',
        'Daily digest',
        'Jupiter notification summary for 05 Jan 2027\n'
            '• Swiggy: Your order is on the way (10:20)\n'
            '• Jupiter: Your fixed deposit ending 2208 matured on 05 Jan '
            '2027; maturity proceeds of ₹1,06,300.00 credited to your '
            'account. Federal Bank (10:01)\n'
            'Manage notification settings in the app.\n',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'matured|Federal Bank|IN|INR|null|null|null|2027-01-05|10630000|2208',
      );
    });

    test('guard: a digest with no deposit item stays out', () {
      final a = _read(
        'Federal Bank <digest@fedapp.example>',
        'Your notifications',
        'You have 2 new notifications\n'
            '[16:28] CRED: Your bill payment reminder for card ending 4417\n'
            '[16:11] Google Pay: You received ₹250 from a friend\n',
      );
      expect(a, isNull);
    });

    test('guard: a bullet list of fields is no digest', () {
      final a = _read(
        'Ujjivan Small Finance Bank (WhatsApp Business)',
        '',
        'Your FD has been created.\n'
            '• Deposit Account: 74115440012\n'
            '• Principal: Rs 50,000\n'
            '• ROI: 8.25% p.a.\n'
            '• Maturity Date: 02-Aug-2027\n',
      );
      expect(a, isNotNull);
      expect(a!.principal, 5000000);
      expect(a.last4, '0012');
    });
  });

  group('short labels', () {
    test('"Start 12-Jan-2027" in a text message is the start', () {
      final a = _read(
        'EmiratesNBD',
        '',
        'Your term deposit A/c XX1182 is renewed. Amt: AED 80,000.00 Start '
            '12-Jan-2027 Maturity dt 12-Jan-2028. Emirates NBD',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'renewed|Emirates NBD|AE|AED|8000000|null|2027-01-12|2028-01-12|'
        'null|1182',
      );
    });

    test('"Start dt 05.12.2026" too', () {
      final a = _read(
        'JD-KOTAKB',
        '',
        'FD A/c XX3390 renewed for Rs 75,000 @ 7.1%. Start dt 05.12.2026. '
            'Maturity dt 05.12.2027. -Kotak',
      );
      expect(a, isNotNull);
      expect(a!.startOn.toString(), '2026-12-05');
      expect(a.maturesOn.toString(), '2027-12-05');
    });

    test('guard: "Start" in a product\'s name is no start date', () {
      final a = _read(
        'JD-KOTAKB',
        '',
        'Your Smart Start FD A/c XX5512 is renewed. Amt: Rs 60,000 Maturity '
            'dt 10-Mar-2028. -Kotak',
      );
      expect(a, isNotNull);
      expect(a!.startOn, isNull);
    });
  });
}
