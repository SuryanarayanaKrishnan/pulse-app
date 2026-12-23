import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/deposit_mail.dart';

/// FD advice classes from the tenth unseen batch (#696), written as fresh
/// variants in new wording (not copies of the batch): public sector bank
/// one-line alerts ("FD of Rs... booked in A/c No...", "TDR A/c ...
/// credited with", "STDR A/c No ... opened on", "Deposit A/c ..7247 opened
/// with", "pre-closed"); Islamic term investments (Mudaraba or Wakala
/// "term investment" opened, matured, renewed); a maturity amount labelled
/// "Total credited to your account ending ..." or "Total paid to your
/// account"; "Int rate 7.75% p.a." next to a helpline; a renewal that
/// names the day the old term matured and the new term's end ("matured on
/// X is renewed ... till Y"); a matured deposit that "has not been renewed
/// or paid"; an Indian bank's UAE branch with a dirham deposit; and a
/// request "received" that will be booked once funds are realised (no
/// advice). Also: no-break spaces, an upper case alert and a value hard
/// wrapped after its label's colon. Each class has an overreach guard.
/// Synthetic only: made-up names, numbers and amounts.

DepositAdvice? _read(String from, String subject, String body) =>
    detectDepositAdvice(from: from, subject: subject, body: body);

String? _iso(CalDate? d) => d?.toString();

void main() {
  group('public sector bank one-line alerts', () {
    test('"FD of Rs... booked in A/c No. ... on ..., MD ..."', () {
      final a = _read(
        'Union Bank of India <alerts@ubi-alerts.in>',
        'Deposit Alert',
        'FD of Rs.2,40,000.00 booked in A/c No. XXXX7310 on 05-01-27, '
            'ROI 7.25%, MD 04-JAN-30 - Union Bank of India',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.country, 'IN');
      expect(a.currency, 'INR');
      expect(a.principalMinor, 24000000);
      expect(a.rateBps, 725);
      expect(_iso(a.startOn), '2027-01-05');
      expect(_iso(a.maturesOn), '2030-01-04');
      expect(a.last4, '7310');
    });

    test('"TD ... placed under A/c ..." with "maturity on"', () {
      final a = _read(
        'Canara Bank <alerts@canara-alerts.in>',
        'Alert',
        'Your TD of INR 75,000.00 placed under A/c XX4410 on 03/01/2027 '
            '@ 6.80% p.a., maturity on 03/01/2028. -Canara Bank',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 7500000);
      expect(a.rateBps, 680);
      expect(_iso(a.startOn), '2027-01-03');
      expect(_iso(a.maturesOn), '2028-01-03');
      expect(a.last4, '4410');
    });

    test('"TDR A/c ... credited with INR ... on ..."', () {
      final a = _read(
        'Bank of India Alerts <alerts@boi-alerts.in>',
        'Transaction Alert',
        'BOI: TDR A/c XXXX3381 credited with INR 1,20,000.00 on 02-01-2027, '
            'rate 7.10%, maturity on 02-01-29. -Bank of India',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 12000000);
      expect(a.rateBps, 710);
      expect(_iso(a.startOn), '2027-01-02');
      expect(_iso(a.maturesOn), '2029-01-02');
      expect(a.last4, '3381');
      final b = _read(
        'SBI Alerts <alerts@sbi-alerts.in>',
        'Alert',
        'STDR XX8877 credited with Rs.60,000.00 on 04/01/2027 ROI 6.90% '
            'Maturity 04-01-28 -SBI',
      )!;
      expect(b.kind, DepositAdviceKind.opened);
      expect(b.principalMinor, 6000000);
      expect(_iso(b.startOn), '2027-01-04');
      expect(_iso(b.maturesOn), '2028-01-04');
      expect(b.last4, '8877');
    });

    test('"STDR A/c No ... opened on ..." and "Deposit A/c ..4821 opened '
        'with"', () {
      final a = _read(
        'SBI Alerts <alerts@sbi-alerts.in>',
        'Alert',
        'Dear Customer, your STDR A/c No XXXX5512 opened on 06/01/2027 for '
            'Rs.2,00,000.00 @ 6.75% p.a. Maturity date 06-JAN-29. -SBI',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 20000000);
      expect(a.rateBps, 675);
      expect(_iso(a.startOn), '2027-01-06');
      expect(_iso(a.maturesOn), '2029-01-06');
      expect(a.last4, '5512');
      final b = _read(
        'Indian Bank Alerts <alerts@indianbank-alerts.in>',
        'Transaction Alert',
        'Dear customer, Deposit A/c ..4821 opened with Rs.3,10,000.00 for '
            '444 days @ 7.20%. Maturity 23-03-28 -Indian Bank',
      )!;
      expect(b.kind, DepositAdviceKind.opened);
      expect(b.principalMinor, 31000000);
      expect(b.rateBps, 720);
      expect(_iso(b.maturesOn), '2028-03-23');
      expect(b.last4, '4821');
    });

    test('"Int rate 7.10% p.a." next to a helpline', () {
      final a = _read(
        'IOB Alerts <alerts@iob-alerts.in>',
        'Alert',
        'IOB: Your Deposit a/c XXXX1290 opened on 02/01/2027 for INR '
            '80,000.00. Int rate 7.10% p.a. Matures on 02/01/2029. Call 1800 '
            '000 0000 for help.',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.rateBps, 710);
      expect(_iso(a.startOn), '2027-01-02');
      expect(_iso(a.maturesOn), '2029-01-02');
      expect(a.last4, '1290');
    });

    test('"pre-closed" is a closure', () {
      final a = _read(
        'Indian Bank Alerts <alerts@indianbank-alerts.in>',
        'Deposit closure',
        'Indian Bank: Deposit a/c ..7781 of Rs 45,000 pre-closed on '
            '03/01/27. Net amount Rs 46,120.50 transferred.',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.principalMinor, 4500000);
      expect(a.last4, '7781');
      final b = _read(
        'Punjab National Bank <alerts@pnb-alerts.in>',
        'FD closure',
        'Your FD XXXX2231 of Rs.1,00,000.00 has been pre-closed as requested '
            'on 02-01-2027. Proceeds credited to your SB a/c.',
      )!;
      expect(b.kind, DepositAdviceKind.closed);
      expect(b.principalMinor, 10000000);
      expect(b.last4, '2231');
    });

    test('guard: a booking that waits on funds is no advice', () {
      expect(
        _read(
          'Union Bank of India <alerts@ubi-alerts.in>',
          'Deposit Alert',
          'FD of Rs.50,000.00 will be booked in A/c No. XXXX1111 on 05-01-27 '
              'once the cheque is realised. - Union Bank of India',
        ),
        isNull,
      );
    });

    test('guard: a TDR credited with its interest is no opening', () {
      final a = _read(
        'Bank of India Alerts <alerts@boi-alerts.in>',
        'Transaction Alert',
        'BOI: TDR A/c XXXX3381 credited with interest of INR 2,130.00 on '
            '31-12-2026. -Bank of India',
      );
      expect(a?.kind, isNot(DepositAdviceKind.opened));
    });

    test('guard: a cash deposit, and a deposit a/c that can be opened', () {
      expect(
        _read(
          'Indian Bank Alerts <alerts@indianbank-alerts.in>',
          'Transaction Alert',
          'Cash deposit of Rs.5,000.00 in A/c ..4821 on 02/01/2027. Avl Bal '
              'Rs.25,000.00 -Indian Bank',
        ),
        isNull,
      );
      expect(
        _read(
          'Indian Bank <offers@indianbank-alerts.in>',
          'Grow your savings',
          'A deposit a/c can be opened online in minutes at 7.20% p.a. for '
              '444 days. Open now on the app.',
        ),
        isNull,
      );
    });

    test('guard: "pre-closure is allowed" in an opening stays an opening', () {
      final a = _read(
        'Punjab National Bank <alerts@pnb-alerts.in>',
        'FD opened',
        'Your FD XXXX5520 of Rs.1,50,000.00 has been opened on 04-01-2027 at '
            '7.00% p.a. till 04-01-2028. Pre-closure is allowed after 7 days '
            'with a penalty of 1%.',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(_iso(a.maturesOn), '2028-01-04');
    });

    test('guard: "closed before maturity on" is no maturity date', () {
      final a = _read(
        'Bank of Baroda <alerts@bob-alerts.in>',
        'Premature closure',
        'Bank of Baroda: FD a/c XXXXXX4471 of Rs.81,000.00 closed before '
            'maturity on 03-01-2027. Proceeds credited to your SB a/c.',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.maturesOn, isNull);
    });
  });

  group('Islamic term investments', () {
    test('a "term investment" renewed, with its own number', () {
      final a = _read(
        'Sharjah Islamic Bank <investments@sib-mail.ae>',
        'Term investment renewed',
        'Dear Customer,\n\n'
            'Your term investment 440193827716 has been renewed.\n\n'
            'Renewed investment amount: AED 92,250.00\n'
            'Expected profit rate: 3.40% p.a.\n'
            'Renewal date: 4 Jan 2027\n'
            'Next maturity: 4 Jul 2027\n',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(a.country, 'AE');
      expect(a.currency, 'AED');
      expect(a.principalMinor, 9225000);
      expect(a.rateBps, 340);
      expect(_iso(a.startOn), '2027-01-04');
      expect(_iso(a.maturesOn), '2027-07-04');
      expect(a.last4, '7716');
    });

    test('a Wakala term investment booked, numbered by "Account"', () {
      final a = _read(
        'Dubai Islamic Bank <investments@dib-mail.ae>',
        'Wakala Term Investment confirmation',
        'Dear Customer,\n\n'
            'Your Wakala Term Investment has been booked.\n\n'
            'Account: 778812340021\n'
            'Investment amount: AED 210,000.00\n'
            'Expected profit rate: 3.25% p.a.\n'
            'Investment date: 03/01/2027\n'
            'Maturity date: 03/07/2027\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 21000000);
      expect(a.rateBps, 325);
      expect(_iso(a.startOn), '2027-01-03');
      expect(_iso(a.maturesOn), '2027-07-03');
      expect(a.last4, '0021');
    });

    test(
      'a Mudaraba term investment matured, "Total paid to your account"',
      () {
        final a = _read(
          'ADIB <investments@adib-mail.ae>',
          'Investment matured',
          'Dear Customer,\n\n'
              'Your Mudaraba term investment 300155442981 matured on 2 Jan '
              '2027.\n\n'
              'Investment amount: AED 80,000.00\n'
              'Actual profit: AED 1,240.10\n'
              'Total paid to your account: AED 81,240.10\n',
        )!;
        expect(a.kind, DepositAdviceKind.matured);
        expect(a.principalMinor, 8000000);
        expect(a.maturityAmountMinor, 8124010);
        expect(_iso(a.maturesOn), '2027-01-02');
        expect(a.last4, '2981');
      },
    );

    test('guard: a long term investment plan is no deposit', () {
      expect(
        _read(
          'Example Asset Management <news@example-amc.in>',
          'Plan for the long term',
          'Start your long term investment with a SIP of Rs.5,000 a month. '
              'Your investment of Rs.6,00,000 could grow over 10 years.',
        ),
        isNull,
      );
      expect(
        _read(
          'Example Bank <offers@examplebank.ae>',
          'Rates you will like',
          'Our term investment rates are now up to 4.25% p.a. for 12 months. '
              'Book now on the app.',
        ),
        isNull,
      );
    });
  });

  group('maturity amount "Total credited to your account ending ..."', () {
    test('a matured deposit with principal, interest and the total', () {
      final a = _read(
        'Emirates NBD <deposits@enbd-mail.ae>',
        'Fixed Deposit matured',
        'Dear Customer,\n\n'
            'Your Fixed Deposit XXXXXXXX5512 has matured on 03/01/2027.\n\n'
            'Principal: AED 250,000.00\n'
            'Interest: AED 4,375.00\n'
            'Total credited to your account ending 0815: AED 254,375.00\n',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.principalMinor, 25000000);
      expect(a.maturityAmountMinor, 25437500);
      expect(a.last4, '5512');
    });

    test('"Total credited to your a/c no. XXXX9921"', () {
      final a = _read(
        'RAKBANK <deposits@rakbank-mail.ae>',
        'Fixed Deposit matured',
        'Your Fixed Deposit XXXXXXXX6630 has matured on 02/01/2027.\n'
            'Principal: AED 60,000.00\n'
            'Total credited to your a/c no. XXXX9921: AED 61,512.40\n',
      )!;
      expect(a.maturityAmountMinor, 6151240);
      expect(a.last4, '6630');
    });

    test('guard: interest credited to the account is not the total', () {
      final a = _read(
        'Emirates NBD <deposits@enbd-mail.ae>',
        'Fixed Deposit matured',
        'Your Fixed Deposit XXXXXXXX5512 has matured on 03/01/2027.\n'
            'Principal: AED 250,000.00\n'
            'Interest credited to your account ending 0815: AED 4,375.00\n',
      )!;
      expect(a.maturityAmountMinor, isNot(437500));
      expect(a.principalMinor, 25000000);
    });
  });

  group('renewed: the new term ends "till" a later day', () {
    test('"matured on X is renewed with Rs... till Y"', () {
      final a = _read(
        'Indian Overseas Bank <alerts@iob-alerts.in>',
        'Deposit renewal',
        'Your deposit a/c XXXXXXX2201 matured on 04-01-2027 is renewed with '
            'Rs.2,15,300.00 till 04/01/2028, ROI 6.95%. -IOB',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(a.principalMinor, 21530000);
      expect(_iso(a.maturesOn), '2028-01-04');
      expect(a.last4, '2201');
    });

    test('"matured on X and has been renewed ... up to Y"', () {
      final a = _read(
        'Bank of Maharashtra <alerts@mahabank-alerts.in>',
        'FD renewed',
        'Your FD XXXX1234 matured on 02-01-2027 and has been renewed for '
            'Rs.1,10,000.00 up to 02-01-2029 @ 7.00% p.a. The maturity amount '
            'has not been paid out.',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(_iso(a.maturesOn), '2029-01-02');
    });

    test('guard: a labelled new maturity date stays', () {
      final a = _read(
        'Bank of Maharashtra <alerts@mahabank-alerts.in>',
        'FD renewed',
        'Your FD XXXX1234 matured on 02-01-2027 and has been renewed.\n'
            'Amount: Rs.1,10,000.00\n'
            'Maturity date: 02-07-2028\n'
            'Offer valid till 31-01-2029 on new deposits.',
      )!;
      expect(_iso(a.maturesOn), '2028-07-02');
    });

    test('guard: a notice keeps the day it will mature', () {
      final a = _read(
        'UCO Bank <alerts@uco-alerts.in>',
        'Deposit maturing soon',
        'Your deposit a/c XXXXXXX4411 of Rs.1,00,000.00 will mature on '
            '10-01-2027 and will be auto renewed till 10-01-2028 as per your '
            'standing instruction. No action is needed.',
      )!;
      expect(a.renewalNotice, isTrue);
      expect(_iso(a.maturesOn), '2027-01-10');
    });
  });

  group('"has not been renewed or paid" is matured, not renewed', () {
    test('no maturity instruction on record', () {
      final a = _read(
        'Central Bank of India <deposits@cbi-mail.in>',
        'Matured deposit pending',
        'Dear Customer,\n\n'
            'Your Fixed Deposit XXXXXXXX4402 of Rs. 2,25,000.00 matured on '
            '02-Jan-2027 and has not been renewed or paid, as there was no '
            'maturity instruction on record.\n',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(_iso(a.maturesOn), '2027-01-02');
      expect(a.last4, '4402');
    });

    test('"was not renewed" and "not yet been paid"', () {
      final a = _read(
        'Bank of India <deposits@boi-mail.in>',
        'Your deposit has matured',
        'Your FD XXXX7710 of Rs.90,000.00 has matured on 03-01-2027. It was '
            'not renewed and has not yet been paid out. Please visit the '
            'branch.',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
    });

    test('guard: a renewal that was not paid out stays a renewal', () {
      final a = _read(
        'Bank of India <deposits@boi-mail.in>',
        'FD renewed',
        'Your FD XXXX7710 matured on 03-01-2027 and has been renewed for '
            'Rs.90,000.00 till 03-01-2028. It has not been paid out.',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
    });
  });

  group("an Indian bank's UAE branch with a dirham deposit", () {
    test('State Bank of India, Abu Dhabi branch: AE', () {
      final a = _read(
        'SBI UAE <uae.ops@sbi-uae-mail.ae>',
        'Fixed Deposit opened',
        'We confirm the opening of your Fixed Deposit at State Bank of '
            'India, Abu Dhabi Branch, UAE.\n\n'
            'FD A/c: XXXXXXXX8831\n'
            'Amount: AED 95,000.00\n'
            'ROI: 3.10%\n'
            'Date of deposit: 04/01/2027\n'
            'Maturity date: 04/01/2028\n',
      )!;
      expect(a.country, 'AE');
      expect(a.currency, 'AED');
      expect(a.principalMinor, 9500000);
    });

    test('guard: a rupee or FCNR dollar deposit stays IN', () {
      final a = _read(
        'Bank of Baroda <alerts@bob-alerts.in>',
        'FD opened',
        'Your Fixed Deposit XXXX5521 of Rs.1,20,000.00 has been opened on '
            '04-01-2027 at 7.05% p.a. till 04-01-2028.',
      )!;
      expect(a.country, 'IN');
      final b = _read(
        'Bank of Baroda <alerts@bob-alerts.in>',
        'FCNR deposit opened',
        'Your FCNR(B) deposit XXXX6602 of USD 20,000.00 has been opened on '
            '04-01-2027 at 4.80% p.a. till 04-01-2028.',
      )!;
      expect(b.currency, 'USD');
      expect(b.country, 'IN');
    });
  });

  group('a request received is no booking', () {
    test('"will be booked once the funds are realised"', () {
      expect(
        _read(
          'Equitas SFB <care@equitas-mail.in>',
          'FD request received',
          'Your Fixed Deposit request is received\n\n'
              'Request no: FDR-2027-004411\n'
              'Amount: Rs. 1,50,000\n'
              'Your deposit will be booked once the funds from your linked '
              'account are realised. We will send the deposit advice after '
              'booking.\n',
        ),
        isNull,
      );
    });

    test('"will be opened after the cheque is cleared"', () {
      expect(
        _read(
          'Example Bank <care@examplebank.in>',
          'Deposit request',
          'Your FD request for Rs.2,00,000.00 has been received. The FD will '
              'be opened after the cheque is cleared and the deposit advice '
              'will follow.',
        ),
        isNull,
      );
    });

    test('guard: a request received and then booked is an opening', () {
      final a = _read(
        'Example Bank <care@examplebank.in>',
        'FD booked',
        'Your FD request has been received and your FD XXXX9012 of '
            'Rs.2,00,000.00 has been booked on 04-01-2027 at 7.10% p.a. till '
            '04-01-2028.',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.last4, '9012');
    });
  });

  group('layouts: no-break spaces, upper case, a value wrapped after ":"', () {
    test('an advice written with no-break spaces', () {
      final a = _read(
        'HDFC\u00a0Bank <deposits@hdfc-mail.in>',
        'Your\u00a0FD has matured',
        'Your\u00a0FD\u00a0ending\u00a03371\u00a0has\u00a0matured\u00a0today,'
            '\u00a05\u00a0January\u00a02027.\n'
            'Maturity\u00a0amount\u00a0of\u00a0₹2,08,412.50\u00a0has\u00a0been'
            '\u00a0credited\u00a0to\u00a0your\u00a0savings\u00a0account.',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.maturityAmountMinor, 20841250);
      expect(a.last4, '3371');
    });

    test('an upper case alert: "FD ENDING 3371"', () {
      final a = _read(
        'IDFC FIRST Bank <deposits@idfc-mail.in>',
        'YOUR FD HAS MATURED',
        'YOUR FD ENDING 3371 HAS MATURED TODAY, 5 JANUARY 2027.\n'
            'MATURITY AMOUNT OF ₹2,08,412.50 HAS BEEN CREDITED TO YOUR SAVINGS '
            'ACCOUNT.',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.last4, '3371');
      expect(a.maturityAmountMinor, 20841250);
    });

    test('a maturity date hard wrapped after its label', () {
      final a = _read(
        'State Bank of India <alerts@sbi-alerts.in>',
        'Term deposit auto renewed',
        'Your STDR A/c XXXXXXX6611 has been auto renewed on 04-01-2027 for '
            '730\ndays with principal of Rs.2,48,000.00 @ 6.80% p.a. Maturity '
            'date:\n04-01-2029, maturity value Rs.2,84,100.00.\n',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(_iso(a.maturesOn), '2029-01-04');
    });

    test('guard: a colon line over a sentence is not joined to it', () {
      final a = _read(
        'State Bank of India <alerts@sbi-alerts.in>',
        'Term deposit auto renewed',
        'Your STDR A/c XXXXXXX6611 has been auto renewed on 04-01-2027 for '
            '730 days with principal of Rs.2,48,000.00 @ 6.80% p.a. till '
            '04-01-2029. Note:\nInterest rates changed on 01-01-2027.',
      )!;
      expect(_iso(a.maturesOn), '2029-01-04');
    });
  });
}
