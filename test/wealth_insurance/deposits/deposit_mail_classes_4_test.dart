import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/deposit_mail.dart';

/// FD advice classes from the fourth unseen batch (#643), written as fresh
/// variants in new wording (not copies of the batch): plain-text column
/// tables, run-together and weekday dates, "UAE Dirham" amounts, "=" and
/// ":-" separators, "matures DATE" with no "on", auto renewal notices,
/// prose start dates, "Renewed amount" as the principal, deposit numbers
/// with a slash and quoted replies. Each class has an overreach guard.
/// Synthetic only: made-up names, numbers and amounts.

DepositAdvice? _read(String from, String subject, String body) =>
    detectDepositAdvice(from: from, subject: subject, body: body);

void main() {
  group('plain-text column tables', () {
    test('wide-gap columns over a rule line read by column', () {
      final a = _read(
        'Emirates NBD <alerts@emiratesnbd.com>',
        'Your new term deposit',
        'Dear Client,\n\n'
            'Here are the details of your new deposit.\n\n'
            'Deposit no.      Amount            Profit rate   Start date     '
            'Maturity date   Debit account\n'
            '=======================================================\n'
            'XXXXXX3318       AED 120,000.00    4.15%         02/03/2027     '
            '02SEP2027       current account XXXX7720\n\n'
            'Regards,\nEmirates NBD\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 12000000);
      expect(a.rateBps, 415);
      expect(a.startOn, const CalDate(2027, 3, 2));
      expect(a.maturesOn, const CalDate(2027, 9, 2));
      expect(a.last4, '3318', reason: 'never the debit account');
    });

    test('a value one space from the next column is cut by position', () {
      final a = _read(
        'HDFC Bank <alerts@hdfcbank.net>',
        'Fixed Deposit booked',
        'Dear Customer,\n'
            'Your Fixed Deposit has been booked.\n'
            'FD number       Principal       ROI     Maturity date\n'
            '503000111122222 Rs 3,25,000.00  7.15%   4th Aug 2028\n'
            'Funded from       Savings XXXX0101\n',
      )!;
      expect(a.principalMinor, 32500000);
      expect(a.rateBps, 715);
      expect(a.maturesOn, const CalDate(2028, 8, 4));
      expect(a.last4, '2222');
      expect(a.startOn, isNull);
    });

    test('a TDS column and a senior citizen note keep the table', () {
      final a = _read(
        'Axis Bank <alerts@axisbank.com>',
        'Your new deposit is open',
        'Dear Customer,\n'
            'Your new deposit details:\n'
            'Deposit number   Principal amount   Rate     Value date    '
            'Maturity date   TDS          Note\n'
            'XXXX6650         INR 80,000.00      7.25%    11-Mar-2027   '
            '11-Mar-2028     Applicable   0.50% extra for senior citizens\n',
      )!;
      expect(a.principalMinor, 8000000);
      expect(a.rateBps, 725);
      expect(a.startOn, const CalDate(2027, 3, 11));
      expect(a.maturesOn, const CalDate(2028, 3, 11));
      expect(a.last4, '6650');
    });

    test('guard: a payout account column is never the deposit number', () {
      final a = _read(
        'ICICI Bank <alerts@icicibank.com>',
        'FD booking confirmation',
        'Dear Customer,\n'
            'Your FD has been booked successfully.\n'
            'Amount            Rate     Maturity date    Interest payout\n'
            'Rs 1,00,000.00    7.00%    19/05/2028       Monthly to account '
            'XXXX4545\n',
      );
      // No deposit number anywhere but the payout account: the advice may
      // still read, but never with the payout account's digits.
      expect(a?.last4, isNot('4545'));
    });

    test('guard: an insurance premium table is not a deposit', () {
      expect(
        _read(
          'LIC <alerts@licindia.in>',
          'Premium due',
          'Dear Policyholder,\n'
              'Policy number    Premium          Due date      Sum assured\n'
              '987654321        Rs 24,500.00     12-Apr-2027   Rs 10,00,000\n',
        ),
        isNull,
      );
    });
  });

  group('dates in any shape', () {
    test('run together, weekday first, ordinal, ISO and slashed ISO', () {
      final a = _read(
        'Kotak Mahindra Bank <alerts@kotak.com>',
        'Fixed Deposit renewed',
        'Your Fixed Deposit XXXX8080 has been renewed.\n'
            'Renewal date: 21dec2026\n'
            'Maturity date: Monday, 21 June 2027\n'
            'Amount: Rs. 2,40,000\n',
      )!;
      expect(a.startOn, const CalDate(2026, 12, 21));
      expect(a.maturesOn, const CalDate(2027, 6, 21));
      final b = _read(
        'Kotak Mahindra Bank <alerts@kotak.com>',
        'Fixed Deposit renewed',
        'Your Fixed Deposit XXXX8081 has been renewed.\n'
            'Renewal date: 2026/12/21\n'
            'Maturity date: 2027-06-21\n'
            'Amount: Rs. 2,40,000\n',
      )!;
      expect(b.startOn, const CalDate(2026, 12, 21));
      expect(b.maturesOn, const CalDate(2027, 6, 21));
    });

    test('guard: a tenure or an impossible date is never a date', () {
      final a = _read(
        'Kotak Mahindra Bank <alerts@kotak.com>',
        'Fixed Deposit renewed',
        'Your Fixed Deposit XXXX8082 has been renewed.\n'
            'Tenure: 12 Months\n'
            'Maturity date: 31FEB2027\n'
            'Amount: Rs. 2,40,000\n',
      )!;
      expect(a.maturesOn, isNull);
    });
  });

  group('money and separators', () {
    test('"UAE Dirhams" before or after, ":-" and "=" rows', () {
      final a = _read(
        'FAB <noreply@bankfab.com>',
        'Term deposit placed',
        'Dear Customer,\nYour term deposit has been placed.\n'
            'Deposit number :- TD99001234\n'
            'Deposit amount :- UAE Dirhams 75,500.50\n'
            'Profit rate = 3.90 % p.a.\n'
            'Maturity date = 14.06.2027\n'
            'Maturity amount = 77,972.00 UAE Dirham\n',
      )!;
      expect(a.currency, 'AED');
      expect(a.principalMinor, 7550050);
      expect(a.rateBps, 390);
      expect(a.maturesOn, const CalDate(2027, 6, 14));
      expect(a.maturityAmountMinor, 7797200);
      expect(a.last4, '1234');
    });

    test('"Renewed amount" is the principal, not the maturity figure', () {
      final a = _read(
        'Federal Bank <alerts@federalbank.co.in>',
        'Your FD is renewed',
        'Dear Customer,\n'
            'Deposit number = XXXXXX1919\n'
            'Renewed amount = ₹3,33,000\n'
            'Maturity amount = ₹3,58,100.25\n'
            'Renewal date = 05JAN2027\n'
            'Maturity date = 05JAN2028\n',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(a.principalMinor, 33300000);
      expect(a.maturityAmountMinor, 35810025);
      expect(a.startOn, const CalDate(2027, 1, 5));
    });

    test('guard: a mail with no deposit word stays alone', () {
      expect(
        _read(
          'FAB <noreply@bankfab.com>',
          'Payment received',
          'Amount :- UAE Dirhams 1,500.00\nDate = 14.06.2027\n',
        ),
        isNull,
      );
    });
  });

  group('one-liners with "matures <date>"', () {
    test('no "on", weekday or ISO date', () {
      final a = _read(
        'Canara Bank <alerts@canarabank.com>',
        'Fixed Deposit opened successfully',
        'Fixed Deposit XXXX2626 opened for Rs 60,000 at 6.85% p.a., '
            'matures Thursday, 8 July 2027.',
      )!;
      expect(a.maturesOn, const CalDate(2027, 7, 8));
      expect(a.rateBps, 685);
      final b = _read(
        'Canara Bank <alerts@canarabank.com>',
        'Fixed Deposit opened successfully',
        'Fixed Deposit XXXX2627 opened for Rs 60,000 at 6.85% p.a., '
            'matures 2027-07-08.',
      )!;
      expect(b.maturesOn, const CalDate(2027, 7, 8));
    });

    test('guard: "matures in 12 months" has no maturity date', () {
      final a = _read(
        'Canara Bank <alerts@canarabank.com>',
        'Fixed Deposit opened successfully',
        'Fixed Deposit XXXX2628 opened for Rs 60,000 at 6.85% p.a., '
            'matures in 12 months.',
      )!;
      expect(a.maturesOn, isNull);
    });
  });

  group('auto renewal notices', () {
    test('"Maturity instruction: Auto renewal" is read as a renewal', () {
      final a = _read(
        'Mashreq <alerts@mashreq.com>',
        'Reminder: your deposit matures on 9 Apr 2027',
        'Dear Client,\n'
            'Your deposit will mature soon.\n'
            'Deposit number: XXXX5151\n'
            'Deposit amount: AED 40,000.00\n'
            'Maturity date: 09APR2027\n'
            'Maturity instruction: Automatic renewal for the same period\n'
            'No action is required.\n',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(a.principalMinor, 4000000);
      expect(a.maturesOn, const CalDate(2027, 4, 9));
      expect(a.last4, '5151');
    });

    test('guard: a reminder that asks the customer to renew is no advice', () {
      expect(
        _read(
          'Mashreq <alerts@mashreq.com>',
          'Reminder: your deposit matures on 9 Apr 2027',
          'Dear Client,\nYour Fixed Deposit XXXX5152 of AED 40,000 will '
              'mature on 09-04-2027. Renew now to keep earning.\n',
        ),
        isNull,
      );
    });

    test('guard: a reminder with no renewal instruction is no advice', () {
      expect(
        _read(
          'Mashreq <alerts@mashreq.com>',
          'Deposit maturity reminder',
          'Dear Client,\nYour Fixed Deposit XXXX5153 of AED 40,000 will '
              'mature on 09-04-2027. Visit a branch for your options.\n',
        ),
        isNull,
      );
    });

    test('guard: an opened advice with an auto renewal instruction stays '
        'opened', () {
      final a = _read(
        'Mashreq <alerts@mashreq.com>',
        'Deposit confirmation',
        'Dear Client,\nYour fixed deposit has been booked.\n'
            'Deposit number: XXXX5154\nDeposit amount: AED 40,000.00\n'
            'Maturity date: 09-04-2028\n'
            'Maturity instruction: Auto renewal\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.autoRenew, isTrue);
    });
  });

  group('prose start dates and numbers with a slash', () {
    test('"placed successfully on" starts the deposit; slash number', () {
      final a = _read(
        'Bank of Baroda <alerts@bankofbaroda.com>',
        'Deposit advice',
        'Dear Customer,\n'
            'Your Term Deposit (Monthly Interest Payout) 0912/00456789 of '
            'Rs 4,00,000 has been placed successfully on 3rd March 2027 at '
            '7.05 % p.a. It matures on 03-MAR-2029.\n',
      )!;
      expect(a.startOn, const CalDate(2027, 3, 3));
      expect(a.maturesOn, const CalDate(2029, 3, 3));
      expect(a.rateBps, 705);
      expect(a.last4, '6789');
    });

    test('guard: a slashed date is never the deposit number', () {
      final a = _read(
        'Bank of Baroda <alerts@bankofbaroda.com>',
        'Deposit advice',
        'Dear Customer,\n'
            'Your Term Deposit of Rs 4,00,000 has been placed successfully '
            'on 03/03/2027 at 7.05% p.a. and matures on 03/03/2029.\n',
      );
      expect(a?.last4, isNull);
    });

    test('a payout product in the subject is still a booking', () {
      final a = _read(
        'Bank of Baroda <alerts@bankofbaroda.com>',
        'Your Fixed Deposit (Monthly Interest Payout) is booked',
        'Deposit number: XXXX7070\nPrincipal: Rs 5,00,000\n'
            'Rate: 7.10%\nMaturity date: 01/04/2028\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.last4, '7070');
    });

    test('guard: an interest payout credit is still no advice', () {
      expect(
        _read(
          'Bank of Baroda <alerts@bankofbaroda.com>',
          'Interest payout credited',
          'Interest of Rs 2,950 on your Fixed Deposit XXXX7070 has been '
              'credited.',
        ),
        isNull,
      );
    });
  });

  group('quoted replies', () {
    test('the quoted advice is read, with the quoted sender', () {
      final a = _read(
        'A Customer <someone.test@example.com>',
        'Re: Deposit renewal advice',
        'Thank you.\n\n'
            'On Tue, 2 Mar 2027 at 09:10, Emirates Islamic '
            '<alerts@emiratesislamic.ae> wrote:\n'
            '> Dear Customer,\n'
            '>\n'
            '> Your deposit has been renewed.\n'
            '> Deposit number: 0101-445566-777\n'
            '> Renewed amount: AED 90,000\n'
            '> Expected profit rate: 3.75% p.a.\n'
            '> Renewal date: 01/03/2027\n'
            '> Maturity date: 01-Mar-2028\n',
      )!;
      expect(a.bank, 'Emirates Islamic');
      expect(a.country, 'AE');
      expect(a.kind, DepositAdviceKind.renewed);
      expect(a.principalMinor, 9000000);
      expect(a.last4, '6777');
    });

    test('guard: a reply quoting a promotion stays alone', () {
      expect(
        _read(
          'A Customer <someone.test@example.com>',
          'Re: Special FD offer',
          'Interested.\n\n'
              'On Tue, 2 Mar 2027 at 09:10, Emirates Islamic '
              '<alerts@emiratesislamic.ae> wrote:\n'
              '> Earn up to 4.5% on a new fixed deposit. Apply now.\n',
        ),
        isNull,
      );
    });
  });
}
