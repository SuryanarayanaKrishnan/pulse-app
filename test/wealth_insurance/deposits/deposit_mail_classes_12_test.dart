import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/deposit_mail.dart';

/// FD advice classes from the twelfth unseen batch (#740), written as fresh
/// variants in new wording (not copies of the batch): a matured deposit
/// that "has completed its term" in a details table; a one-line SMS "FD of
/// Rs X created in a/c ... on DATE"; an FCNR(B) booking in dollars or
/// pounds; a maturity amount labelled "You will get", "Maturity Value" or
/// said in prose ("will mature on DATE for Rs X"); dotted leader lines
/// ("Rate of Interest (% p.a.) ..... 7.10%"); "Value Date" as the start;
/// "placing a deposit ... on DATE" as the start; a matured SMS whose only
/// date is the day the proceeds were credited; and a matured deposit left
/// unclaimed, which is matured and never renewed. Each class has an
/// overreach guard. Synthetic only: made-up names, numbers and amounts.

DepositAdvice? _read(String from, String subject, String body) =>
    detectDepositAdvice(from: from, subject: subject, body: body);

String? _iso(CalDate? d) => d?.toString();

void main() {
  group('matured: "has completed its term" tables', () {
    test('a plain text table after "completed its full term"', () {
      final a = _read(
        'Axis Bank <alerts@axisbank.com>',
        'Your Fixed Deposit has closed on maturity',
        'Dear Customer,\n\n'
            'Your Fixed Deposit has completed its full term. Details:\n\n'
            'Deposit Number: XXXXXXX8841\n'
            'Deposit Amount: Rs. 1,50,000.00\n'
            'Rate of Interest: 7.05% p.a.\n'
            'Date of Deposit: 03-01-2026\n'
            'Maturity Date: 03-01-2027\n'
            'Maturity Amount: Rs. 1,60,857.40\n'
            'Credited to: Savings A/c XXXX2210\n',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.bank, 'Axis Bank');
      expect(a.principalMinor, 15000000);
      expect(a.rateBps, 705);
      expect(_iso(a.startOn), '2026-01-03');
      expect(_iso(a.maturesOn), '2027-01-03');
      expect(a.maturityAmountMinor, 16085740);
      expect(a.last4, '8841');
    });

    test('an HTML table after "the tenure of your deposit is completed"', () {
      final a = _read(
        'ICICI Bank <noreply@icicibank.com>',
        'Deposit maturity details',
        '<html><body><p>Dear Customer,</p>'
            '<p>The term of your fixed deposit has been completed.</p>'
            '<table><tr><td>Deposit No.</td><td>XXXXXXXX3306</td></tr>'
            '<tr><td>Principal</td><td>INR 80,000.00</td></tr>'
            '<tr><td>Maturity date</td><td>05 Jan 2027</td></tr>'
            '<tr><td>Amount credited</td><td>INR 85,712.25</td></tr>'
            '</table></body></html>',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.principalMinor, 8000000);
      expect(_iso(a.maturesOn), '2027-01-05');
      expect(a.maturityAmountMinor, 8571225);
      expect(a.last4, '3306');
    });

    test('guard: "on completion of the tenure" in a booking stays opened', () {
      final a = _read(
        'Axis Bank <alerts@axisbank.com>',
        'Fixed Deposit booked',
        'Dear Customer, your Fixed Deposit XXXX5512 has been booked for '
            'Rs. 90,000.00 at 7.10% p.a. Interest will be paid on completion '
            'of the tenure. Maturity date: 06-01-2028.\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(_iso(a.maturesOn), '2028-01-06');
    });
  });

  group('SMS: "FD of Rs X created in a/c ... on DATE"', () {
    test('Bank of India style with "@" rate and "maturity"', () {
      final a = _read(
        'BZ-BOIIND',
        '',
        'Bank of India: FD of INR 75,000.00 created in A/c XX1234 on '
            '03-01-2027 @ 7.00%, matures on 03-01-2028.\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.bank, 'Bank of India');
      expect(a.principalMinor, 7500000);
      expect(a.rateBps, 700);
      expect(_iso(a.startOn), '2027-01-03');
      expect(_iso(a.maturesOn), '2028-01-03');
      expect(a.last4, '1234');
    });

    test('a TD "created in your a/c ..5521 on DATE"', () {
      final a = _read(
        'AD-IOBCHN',
        '',
        'Indian Overseas Bank: TD for Rs.1,20,000 created in your a/c '
            '..5521 on 05-01-2027 at 6.90%; matures on 05-07-2027.\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 12000000);
      expect(_iso(a.startOn), '2027-01-05');
      expect(_iso(a.maturesOn), '2027-07-05');
      expect(a.last4, '5521');
    });

    test('guard: "an FD can be created in your account" is no advice', () {
      expect(
        _read(
          'VM-YESBNK',
          '',
          'Yes Bank: An FD of Rs 10,000 can be created in your account in 2 '
              'minutes. Earn up to 7.75%. Open the app today.\n',
        ),
        isNull,
      );
    });
  });

  group('FCNR(B) bookings in dollars and pounds', () {
    test('"Principal \$50,000.00" is US dollars', () {
      final a = _read(
        'HDFC Bank <alerts@hdfcbank.net>',
        'FCNR deposit opened',
        'Dear Customer,\n\nYour FCNR (B) deposit has been opened.\n\n'
            'Deposit No: XXXXXX9021\n'
            'Principal: \$50,000.00\n'
            'Rate: 5.10% p.a.\n'
            'Start date: 04-01-2027\n'
            'Maturity date: 04-01-2028\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.currency, 'USD');
      expect(a.country, 'IN');
      expect(a.principalMinor, 5000000);
      expect(a.rateBps, 510);
      expect(_iso(a.startOn), '2027-01-04');
      expect(_iso(a.maturesOn), '2028-01-04');
    });

    test('"Principal £20,000.00" is pounds', () {
      final a = _read(
        'ICICI Bank <noreply@icicibank.com>',
        'FCNR deposit booked',
        'Dear Customer, your FCNR(B) term deposit XXXX6620 has been booked. '
            'Principal: £20,000.00. Rate: 4.60% p.a. Maturity date: '
            '07-01-2029.\n',
      )!;
      expect(a.currency, 'GBP');
      expect(a.principalMinor, 2000000);
      expect(_iso(a.maturesOn), '2029-01-07');
    });

    test('guard: "Currency: GBP" over a bare amount stays pounds', () {
      final a = _read(
        'SBI <alerts@sbi.co.in>',
        'FCNR deposit booked',
        'Your FCNR (B) term deposit has been booked.\n\n'
            'Deposit A/c No: XXXXXXX4471\n'
            'Currency: GBP\n'
            'Principal: 30,000.00\n'
            'Maturity date: 08-01-2028\n',
      )!;
      expect(a.currency, 'GBP');
      expect(a.principalMinor, 3000000);
    });
  });

  group('maturity amount synonyms', () {
    test('"You\'ll receive at maturity" in a marketplace booking', () {
      final a = _read(
        'Stable Money <hello@stablemoney.in>',
        'Your FD is booked',
        'Hi Ravi,\n\nYour FD with Shivalik Small Finance Bank is booked!\n\n'
            'FD amount: INR 40,000\n'
            'Interest rate: 8.25% p.a.\n'
            'Booked on: 02 Jan 2027\n'
            'Matures on: 02 Jan 2028\n'
            "You'll receive at maturity: INR 43,400.00\n"
            'FD account no.: XXXXXX7711\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 4000000);
      expect(a.maturityAmountMinor, 4340000);
      expect(_iso(a.startOn), '2027-01-02');
    });

    test('"will mature on DATE for Rs X" in a letter', () {
      final a = _read(
        'Cosmos Bank <noreply@cosmosbank.com>',
        'Confirmation of Term Deposit',
        'Dear Member,\n\nWe confirm the opening of your term deposit of '
            'Rs. 2,00,000/- for 1 year at 7.40% per annum. The deposit (A/c '
            'No. 004512339871) will mature on 12/01/2028 for Rs. '
            '2,14,800.00/-.\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 20000000);
      expect(a.maturityAmountMinor, 21480000);
      expect(_iso(a.maturesOn), '2028-01-12');
      expect(a.last4, '9871');
    });

    test('guard: "will mature on DATE with interest of Rs X" is no amount', () {
      final a = _read(
        'Cosmos Bank <noreply@cosmosbank.com>',
        'Confirmation of Term Deposit',
        'Dear Member,\n\nWe confirm the opening of your term deposit of '
            'Rs. 2,00,000/- for 1 year at 7.40% per annum. The deposit (A/c '
            'No. 004512339871) will mature on 12/01/2028 with interest of Rs. '
            '14,800.00.\n',
      )!;
      expect(a.principalMinor, 20000000);
      expect(a.maturityAmountMinor, isNull);
    });
  });

  group('dotted leader lines', () {
    test('rate, "Value Date" and "Maturity Value" after dots', () {
      final a = _read(
        'Bank of Baroda <alerts@bankofbaroda.com>',
        'Term Deposit Advice',
        'Dear Customer,\n\nYour Term Deposit has been opened successfully.\n\n'
            'TD Account No ............. XXXXXX3390\n'
            'Deposit Amount ............ Rs. 1,00,000.00\n'
            'Rate of Interest (% p.a.) ... 7.15\n'
            'Value Date ................ 09-01-2027\n'
            'Maturity Date ............. 09-01-2029\n'
            'Maturity Value ............ Rs. 1,15,289.00\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 10000000);
      expect(a.rateBps, 715);
      expect(_iso(a.startOn), '2027-01-09');
      expect(_iso(a.maturesOn), '2029-01-09');
      expect(a.maturityAmountMinor, 11528900);
      expect(a.last4, '3390');
    });

    test('guard: interest paid after dots is not the maturity value', () {
      final a = _read(
        'Bank of Baroda <alerts@bankofbaroda.com>',
        'Term Deposit Advice',
        'Your Term Deposit has been opened successfully.\n\n'
            'TD Account No ......... XXXXXX3390\n'
            'Deposit Amount ........ Rs. 1,00,000.00\n'
            'Interest Paid ......... Rs. 1,200.00\n'
            'Maturity Date ......... 09-01-2029\n',
      )!;
      expect(a.principalMinor, 10000000);
      expect(a.maturityAmountMinor, isNull);
    });
  });

  group('dotted leader guards', () {
    test('an ellipsis in a sentence is no label line', () {
      final a = _read(
        'Axis Bank <alerts@axisbank.com>',
        'Fixed Deposit booked',
        'Thank you for banking with us... Your Fixed Deposit XXXX6614 has '
            'been booked for Rs. 70,000.00 on 08-01-2027 at 7.00% p.a. and '
            'will mature on 08-01-2028.\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 7000000);
      expect(_iso(a.startOn), '2027-01-08');
      expect(_iso(a.maturesOn), '2028-01-08');
      expect(a.last4, '6614');
    });

    test('a masked "deposit ...7781" is no dotted leader', () {
      final a = _read(
        'Emirates NBD <alerts@emiratesnbd.com>',
        'Deposit matured',
        'Fixed deposit ...7781 for AED 45,000.00 matured on 03/01/2027; '
            'proceeds AED 45,900.00 credited to your account XXXX4410.',
      )!;
      expect(a.principalMinor, 4500000);
      expect(a.maturityAmountMinor, 4590000);
      expect(a.last4, '7781');
    });
  });

  group('start from "placing a deposit ... on DATE"', () {
    test('"thank you for placing a fixed deposit of ... on DATE"', () {
      final a = _read(
        'Janata Sahakari Bank <noreply@janatabank.com>',
        'Fixed Deposit confirmation',
        'Dear Member,\n\nThank you for placing a fixed deposit of Rs. '
            '60,000/- at our Pune branch on 4 January 2027 for 2 years at '
            '7.25% p.a. Deposit No. 7712009934. It will mature on 4 January '
            '2029.\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(_iso(a.startOn), '2027-01-04');
      expect(_iso(a.maturesOn), '2029-01-04');
    });

    test('guard: a request "will be booked ... once funds are realised"', () {
      expect(
        _read(
          'Janata Sahakari Bank <noreply@janatabank.com>',
          'Fixed Deposit request',
          'Thank you for placing a fixed deposit request of Rs. 60,000/-. The '
              'deposit will be booked on 06/01/2027 once the funds are '
              'realised.\n',
        ),
        isNull,
      );
    });
  });

  group('matured SMS: the credited day is the maturity date', () {
    test('"has matured ... credited to SB a/c ... on DATE"', () {
      final a = _read(
        'JM-BOIIND',
        '',
        'Dear Customer, FD a/c XX4410 has matured. Rs 53,200.00 credited to '
            'SB a/c XX9921 on 02-01-2027. -Bank of India\n',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(_iso(a.maturesOn), '2027-01-02');
      expect(a.maturityAmountMinor, 5320000);
      expect(a.last4, '4410');
    });

    test('guard: a labelled maturity date wins over the credited day', () {
      final a = _read(
        'Axis Bank <alerts@axisbank.com>',
        'FD maturity',
        'Your FD XX7731 has matured. Maturity date: 30-12-2026. Maturity '
            'amount Rs 41,500.00 credited to your account on 02-01-2027.\n',
      )!;
      expect(_iso(a.maturesOn), '2026-12-30');
    });
  });

  group('unclaimed matured deposits are matured, not renewed', () {
    test('"matured ... but has not yet been claimed"', () {
      final a = _read(
        'Union Bank of India <alerts@unionbankofindia.co.in>',
        'Unclaimed matured deposit',
        'Dear Customer, your fixed deposit XXXX7781 of Rs 40,000 matured on '
            '10/09/2025 but has not yet been claimed. Please renew or close '
            'it at your branch.\n',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(_iso(a.maturesOn), '2025-09-10');
    });

    test('"has neither been renewed nor withdrawn"', () {
      final a = _read(
        'Canara Bank <alerts@canarabank.com>',
        'Matured deposit',
        'Dear Customer, your term deposit XXXXXXXX2290 of Rs.1,00,000.00 '
            'matured on 15-08-2025 and has neither been renewed nor '
            'withdrawn.\n',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.principalMinor, 10000000);
      expect(_iso(a.maturesOn), '2025-08-15');
    });

    test('guard: "matured on ... and has been renewed" is a renewal', () {
      final a = _read(
        'Canara Bank <alerts@canarabank.com>',
        'Deposit renewed',
        'Dear Customer, your term deposit XXXXXXXX2290 of Rs.1,00,000.00 '
            'matured on 15-12-2026 and has been renewed till 15-12-2027.\n',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(_iso(a.maturesOn), '2027-12-15');
    });
  });
}
