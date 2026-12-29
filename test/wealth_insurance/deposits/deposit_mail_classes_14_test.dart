import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/deposit_banks.dart';
import 'package:pulse/core/engine/deposit_mail.dart';

/// FD advice classes from the fourteenth unseen batch (#745), written as
/// fresh variants in new wording (not copies of the batch): app style "Your
/// FD is live / active" cards with the amount and its rate or term on a
/// short line; fintech app notices about a deposit held with a named
/// partner bank (the bank is the partner); forwarded advices with
/// "Label : value" rows under a "Confirmation of ... booked" line; India
/// Post SMS; UAE alphanumeric sender IDs mapped to their bank, never used
/// raw; "TD A/c *NNNN" numbers with one mask mark; notices that a deposit
/// will mature and be closed (a maturity, never an opening); PDF column
/// advices pasted into an HTML mail; and app digests whose deposit line
/// carries the maturity amount. Each class has an overreach guard.
/// Synthetic only: made-up names, numbers and amounts.

DepositAdvice? _read(String from, String subject, String body) =>
    detectDepositAdvice(from: from, subject: subject, body: body);

/// The fields as "kind|bank|country|currency|principal|rate|start|maturity|
/// maturity amount|last4", null for a field the advice leaves empty.
String _fields(DepositAdvice a) => [
  a.kind.name,
  a.bank,
  a.country,
  a.currency,
  a.principalMinor,
  a.rateBps,
  a.startOn,
  a.maturesOn,
  a.maturityAmountMinor,
  a.last4,
].map((v) => v?.toString() ?? 'null').join('|');

void main() {
  group('app cards: "Your FD is live / active" with the amount on a short '
      'line', () {
    test('amount at a rate, "You will get" and the FD number', () {
      final a = _read(
        'Jana Small Finance Bank <app@janabank.com>',
        'Your FD is active',
        'Your FD is active ✅\n\n'
            '₹75,000 at 7.9% p.a.\n'
            'Matures on 14 Feb 2029\n'
            'You will get ₹ 93,210.55 at maturity\n'
            'FD account: ****4402\n\n'
            'Deposits are insured up to ₹5,00,000 per depositor by DICGC.',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|Jana Small Finance Bank|IN|INR|7500000|790|null|2029-02-14|'
        '9321055|4402',
      );
    });

    test('amount for a term, the rate on its own line', () {
      final a = _read(
        'Unity Small Finance Bank <app@theunitybank.com>',
        'FD created',
        'Your FD is live!\n\n'
            '₹1,00,000 for 18 months\n'
            'Interest 8.1% p.a.\n'
            'Matures on 2 Aug 2028\n'
            'FD account ****6617\n',
      );
      expect(a, isNotNull);
      expect(a!.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 10000000);
      expect(a.rateBps, 810);
      expect(a.maturesOn.toString(), '2028-08-02');
      expect(a.last4, '6617');
    });

    test('guard: a promotion card with an amount at a rate is no advice', () {
      expect(
        _read(
          'Jana Small Finance Bank <offers@janabank.com>',
          'Grow your savings',
          'Open an FD in 2 minutes!\n\n'
              '₹10,000 at 8.5% p.a.\n'
              'Book now in the app.',
        ),
        isNull,
      );
    });

    test('guard: the insured limit is never the amount placed', () {
      final a = _read(
        'Jana Small Finance Bank <app@janabank.com>',
        'Your FD is active',
        'Your FD is active ✅\n\n'
            'Matures on 14 Feb 2029\n'
            'FD account: ****4402\n\n'
            'Deposits are insured up to ₹5,00,000 per depositor by DICGC.',
      );
      expect(a?.principalMinor ?? 0, isNot(50000000));
    });
  });

  group('fintech app notices: the bank is the named partner', () {
    test('"closed early" with the payout that "will be credited"', () {
      final a = _read(
        'Jupiter <hello@jupiter.money>',
        'FD closed',
        'FD closed ✔️\n\n'
            'Your Unity Small Finance Bank FD of ₹35,000 has been closed '
            'early.\n'
            '₹ 36,120.40 will be credited to your savings account today.\n',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'closed|Unity Small Finance Bank|IN|INR|3500000|null|null|null|'
        '3612040|null',
      );
    });

    test('"Your FD of X with BANK has been withdrawn before maturity"', () {
      final a = _read(
        'Stable Money <support@stablemoney.in>',
        'Withdrawal processed',
        'Your FD of ₹40,000 with Shivalik Small Finance Bank has been '
            'withdrawn before maturity. The amount will reach your bank '
            'account in 2 working days.',
      );
      expect(a, isNotNull);
      expect(a!.kind, DepositAdviceKind.closed);
      expect(a.bank, 'Shivalik Small Finance Bank');
      expect(a.principalMinor, 4000000);
    });

    test('guard: "can be withdrawn early" is no closure', () {
      expect(
        _read(
          'Fi Money <hello@fi.money>',
          'Need cash?',
          'Your Federal Bank FD of ₹20,000 can be withdrawn early in a few '
              'taps.',
        ),
        isNull,
      );
    });

    test('guard: no listed bank named, no number: the app is no bank', () {
      expect(
        _read(
          'Acme Money <hi@acme.money>',
          'Withdrawal successful',
          'Your FD of ₹20,000 has been withdrawn early.\n'
              '₹ 21,000.00 will reach your bank account tomorrow.',
        ),
        isNull,
      );
    });
  });

  group('forwarded advices with "Label : value" rows', () {
    test('"Confirmation of Term Deposit opened through Mobile Banking", ISO '
        'dates', () {
      final a = _read(
        'Asha Menon <asha.m@example.com>',
        'Fwd: Deposit details',
        'For our records.\n\n'
            '---------- Forwarded message ---------\n'
            'From: Axis Bank <alerts@axisbank.com>\n'
            'Date: Sep 2, 2026 at 9:15 AM\n'
            'Subject: Deposit details\n'
            'To: asha.home@example.com\n\n'
            'Dear Customer,\n\n'
            'Sub: Confirmation of Term Deposit opened through Mobile Banking\n\n'
            'TD Number          : 917020044318825\n'
            'Deposit Amount     : Rs. 3,50,000.00\n'
            'Opening Date       : 2026-11-04\n'
            'Period             : 15 months\n'
            'Rate of Interest   : 7.10%\n'
            'Maturity Date      : 2028-02-04\n\n'
            'Regards,\nAxis Bank',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|Axis Bank|IN|INR|35000000|710|2026-11-04|2028-02-04|null|8825',
      );
    });

    test('"Confirmation of FD booked" in a forward of a UAE bank', () {
      final a = _read(
        'R. Iyer <r.iyer@example.org>',
        'Fwd: FD',
        '----- Forwarded message -----\n'
            'From: Mashreq <alerts@mashreq.com>\n'
            'Subject: FD\n\n'
            'Confirmation of FD booked online\n\n'
            'Deposit No.   : 019922004471\n'
            'Amount        : AED 60,000.00\n'
            'Start Date    : 2026-12-01\n'
            'Profit Rate   : 3.90%\n'
            'Maturity Date : 2027-12-01\n',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|Mashreq|AE|AED|6000000|390|2026-12-01|2027-12-01|null|4471',
      );
    });

    test('guard: a booking request still waiting on funds is no opening', () {
      expect(
        _read(
          'R. Iyer <r.iyer@example.org>',
          'Fwd: FD request',
          '----- Forwarded message -----\n'
              'From: Mashreq <alerts@mashreq.com>\n'
              'Subject: FD request\n\n'
              'Confirmation of FD request. Your Fixed Deposit will be booked '
              'once the funds are realised.\n\n'
              'Amount        : AED 60,000.00\n',
        ),
        isNull,
      );
    });
  });

  group('India Post SMS: the bank is India Post', () {
    test('a DLT header with the INDPST code', () {
      final a = _read(
        'BZ-INDPST',
        '',
        'POSB: Dear Customer, your 2 year TD A/c 3108774421 of Rs.50,000/- '
            'opened on 01-12-2026 at 7.0%. Maturity on 01-12-2028.',
      );
      expect(a, isNotNull);
      expect(a!.bank, 'India Post');
      expect(a.country, 'IN');
      expect(a.last4, '4421');
    });

    test('a header with a tail, signed India Post', () {
      final a = _read(
        'JM-INDPST-S',
        '',
        'Your 5 year TD A/c 5501239087 (deposit Rs.1,00,000/-) matured on '
            '15-11-2026. Maturity value Rs. 1,44,995.00 credited to your POSB '
            'savings account. India Post',
      );
      expect(a, isNotNull);
      expect(a!.kind, DepositAdviceKind.matured);
      expect(a.bank, 'India Post');
      expect(a.maturityAmountMinor, 14499500);
    });

    test('guard: an NSC or KVP message from India Post is no deposit', () {
      expect(
        _read(
          'VM-INDPST',
          '',
          'POSB: Your NSC certificate 7720019 of Rs.10,000 is issued. India '
              'Post',
        ),
        isNull,
      );
    });
  });

  group('UAE sender IDs name the bank, never raw', () {
    test('"MashreqBank" and "FABAlerts"', () {
      final a = _read(
        'MashreqBank',
        '',
        'Your Fixed Deposit XXX8812 of AED 90,000.00 is booked at 3.95%, '
            'maturing 10/01/2028.',
      )!;
      expect(a.bank, 'Mashreq');
      expect(a.country, 'AE');
      final b = _read(
        'FABAlerts',
        '',
        'Dear Customer, TD A/c *7724 is rolled over with AED40,000.00 at '
            '3.70% p.a. maturing on 05-Mar-27.',
      )!;
      expect(b.bank, 'First Abu Dhabi Bank');
      expect(b.last4, '7724');
      expect(depositBankForSenderId('ENBD')?.name, 'Emirates NBD');
    });

    test('guard: an unknown or longer ID is never used as the bank', () {
      final a = _read(
        'ADCBRewards',
        '',
        'Your Fixed Deposit XXX2211 of AED 50,000.00 is booked at 3.40%, '
            'maturing 01/02/2028.',
      );
      expect(a?.bank ?? '', isNot('ADCBRewards'));
      expect(depositBankForSenderId('ADCBRewards'), isNull);
      expect(depositBankForSenderId('QuickLoans'), isNull);
      expect(depositBankForSenderId('alerts@adcb.com'), isNull);
    });
  });

  group('"TD A/c *NNNN": one mask mark before the last four digits', () {
    test('the deposit, never the savings account credited', () {
      final a = _read(
        'AX-SBIINB',
        '',
        'Dear Customer, TD A/c *3390 is rolled over with Rs. 2,10,000.00 at '
            '6.60% p.a. maturing on 12-01-2028. Interest credited to SB A/c '
            '*9932.',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(a.last4, '3390');
    });

    test('"Deposit *5521 matured"', () {
      final a = _read(
        'HDFC Bank <alerts@hdfcbank.net>',
        'Deposit matured',
        'Your Fixed Deposit *5521 of Rs 80,000.00 has matured on '
            '02-12-2026. Rs 86,410.00 has been credited to your account.',
      )!;
      expect(a.last4, '5521');
      expect(a.kind, DepositAdviceKind.matured);
    });

    test('guard: a starred savings account alone names no deposit number', () {
      final a = _read(
        'AX-SBIINB',
        '',
        'Your FD of Rs. 1,00,000.00 has been booked at 6.80% maturing on '
            '09-09-2028, funded from SB A/c *4410.',
      );
      expect(a?.last4, isNot('4410'));
    });
  });

  group('"will mature ... and be closed" is a maturity notice', () {
    test('closed and paid out to the current account', () {
      final a = _read(
        'Example Bank UAE <alerts@examplebank.ae>',
        'Your deposit matures soon',
        'Your FD XXXX3321 of AED 50,000.00 at 4.00% will mature on 15 Feb '
            '2027. As per your instruction, the deposit will be closed and '
            'the proceeds paid to your current account.',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'matured|Example Bank UAE|AE|AED|5000000|400|null|2027-02-15|null|3321',
      );
    });

    test('"is due to mature ... and will not be renewed"', () {
      final a = _read(
        'Canara Bank <alerts@canarabank.com>',
        'Deposit maturity',
        'Fixed deposit 001234567890 for Rs 3,00,000.00 at 7.00% is due to '
            'mature on 10/03/2027 and will not be renewed.',
      );
      expect(a, isNotNull);
      expect(a!.kind, DepositAdviceKind.matured);
      expect(a.maturesOn.toString(), '2027-03-10');
      expect(a.last4, '7890');
    });

    test('guard: a booking that will close on maturity stays an opening', () {
      final a = _read(
        'Canara Bank <alerts@canarabank.com>',
        'FD booked',
        'Your Fixed Deposit 001234567711 for Rs 2,00,000.00 at 7.10% has been '
            'booked. It will mature on 10/03/2028, then the deposit will be '
            'closed and the proceeds credited to your savings account.',
      );
      expect(a, isNotNull);
      expect(a!.kind, DepositAdviceKind.opened);
    });

    test('guard: "which will be credited" alone stays out', () {
      expect(
        _read(
          'Example Bank <alerts@examplebank.co.in>',
          'FD maturity',
          'Dear Customer, FD XXXX9912 will mature on 15-01-2027 with maturity '
              'value Rs.1,30,000.00, which will be credited to your savings '
              'account.',
        ),
        isNull,
      );
    });
  });

  group('a PDF column advice pasted into an HTML mail', () {
    String html(String inner) =>
        '<html><body><table><tr><td><p>$inner</p></td></tr></table>'
        '</body></html>';

    test('heading row over value row, read by column', () {
      final a = _read(
        'Indian Bank <estatement@indianbank.in>',
        'Deposit Advice',
        html(
          'INDIAN BANK<br>DEPOSIT ADVICE<br>'
          'A/c No. 61234098812          Product: Fixed Deposit<br>'
          'Deposit Amount    Value Date    Rate of Interest    Maturity Date    '
          'Maturity Amount<br>'
          '3,00,000.00       05/10/2026    7.05%               05/10/2027       '
          '3,21,690.10',
        ),
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|Indian Bank|IN|INR|30000000|705|2026-10-05|2027-10-05|'
        '32169010|8812',
      );
    });

    test('guard: an HTML table mail keeps reading its own cells', () {
      final a = _read(
        'Indian Bank <estatement@indianbank.in>',
        'Deposit Advice',
        '<html><body><table>'
            '<tr><td>Deposit No.</td><td>61234098812</td></tr>'
            '<tr><td>Deposit Amount</td><td>Rs. 3,00,000.00</td></tr>'
            '<tr><td>Rate</td><td>7.05%</td></tr>'
            '<tr><td>Maturity Date</td><td>05/10/2027</td></tr>'
            '</table><p>Your fixed deposit has been opened.</p></body></html>',
      );
      expect(a, isNotNull);
      expect(a!.principalMinor, 30000000);
      expect(a.maturesOn.toString(), '2027-10-05');
    });
  });

  group('app digests: the deposit line carries the maturity amount', () {
    test('"moved to your account" among card spends', () {
      final a = _read(
        'Liv <notifications@liv.me>',
        'Your weekly summary',
        'Your Liv week\n\n'
            '• 12 Jan  Card payment of AED 120.00 at a café\n'
            '• 11 Jan  Your Fixed Deposit ••4410 matured on 11 Jan 2027: '
            'AED 82,150.00 moved to your account\n'
            '• 11 Jan  Cashback of AED 6.00 credited\n'
            '• 13 Jan  New: deposit rates up to 4.10% p.a.\n',
      );
      expect(a, isNotNull);
      expect(a!.kind, DepositAdviceKind.matured);
      expect(a.maturityAmountMinor, 8215000);
      expect(a.principalMinor, 0);
      expect(a.last4, '4410');
      expect(a.maturesOn.toString(), '2027-01-11');
    });

    test('guard: no figure on the deposit line, none from the others', () {
      final a = _read(
        'Liv <notifications@liv.me>',
        'Your weekly summary',
        'Your Liv week\n\n'
            '• 12 Jan  Card payment of AED 120.00 at a café\n'
            '• 11 Jan  Your Fixed Deposit ••4410 matured on 11 Jan 2027\n'
            '• 11 Jan  Cashback of AED 6.00 credited\n',
      );
      expect(a?.principalMinor ?? 0, 0);
      expect(a?.maturityAmountMinor, isNull);
    });
  });
}
