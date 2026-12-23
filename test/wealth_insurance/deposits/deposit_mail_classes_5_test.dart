import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/deposit_banks.dart';
import 'package:pulse/core/engine/deposit_mail.dart';

/// FD advice classes from the fifth unseen batch (#644), written as fresh
/// variants in new wording (not copies of the batch): HTML character
/// references in plain text, labels a PDF broke over two lines, footers full
/// of numbers, quoted replies, "INR." and "/-" amounts, apostrophe years and
/// "w.e.f." dates, advance auto renewal notices, more principal, maturity
/// and rate labels, subject-only and one-line closures, and a global bank's
/// country. Each class has an overreach guard. Synthetic only: made-up
/// names, numbers and amounts.

DepositAdvice? _read(String from, String subject, String body) =>
    detectDepositAdvice(from: from, subject: subject, body: body);

void main() {
  group('pre-processing', () {
    test('character references in a plain text body are read as money', () {
      final a = _read(
        'Axis Bank <alerts@axisbank.com>',
        'Fixed Deposit opened',
        'Dear Customer,\n'
            'Your Fixed Deposit has been opened successfully.\n'
            'Deposit Number: XXXXXX4410\n'
            'Deposit Value: &#x20B9;2,50,000.00\n'
            'Rate of Interest: 7.05&#37; p.a.\n'
            'Maturity Value: &#8377; 2,68,112.00\n'
            'Maturity Date: 09-Mar-2028\n'
            'Terms &amp; conditions apply.\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.currency, 'INR');
      expect(a.principalMinor, 25000000);
      expect(a.rateBps, 705);
      expect(a.maturityAmountMinor, 26811200);
      expect(a.maturesOn, const CalDate(2028, 3, 9));
    });

    test('labels broken over two lines by a PDF are joined', () {
      final a = _read(
        'Union Bank of India <alerts@unionbankofindia.co.in>',
        'Term deposit advice',
        'Your fixed deposit has been opened successfully.\n\n'
            'Page 1 of 2\n'
            '              TERM DEPOSIT ADVICE\n\n'
            'Fixed Deposit\n'
            'Number           XXXXXXX7731\n'
            'Deposit        : Rs.3,40,000.00\n'
            'Amount\n'
            'Interest       : 6.90 %\n'
            'Rate\n'
            'Start\n'
            'Date        02 Mar 2027\n'
            'Maturity       : 01-Mar-2029\n'
            'Date\n'
            'Page 2 of 2\n',
      )!;
      expect(a.last4, '7731');
      expect(a.principalMinor, 34000000);
      expect(a.rateBps, 690);
      expect(a.startOn, const CalDate(2027, 3, 2));
      expect(a.maturesOn, const CalDate(2029, 3, 1));
    });

    test('a broken label is joined only when the joined label is known', () {
      // Guard: "Deposit : Term Deposit" over "Amount" with the amount on the
      // next line is not glued into "Deposit Amount: Term Deposit".
      final a = _read(
        'Bank of India <alerts@bankofindia.co.in>',
        'Term deposit opened',
        'Your term deposit has been opened successfully.\n'
            'Deposit Number : XXXX5512\n'
            'Deposit : Term Deposit\n'
            'Amount\n'
            'Rs 1,10,000.00\n'
            'Due Date   July 3, 2028\n',
      )!;
      expect(a.principalMinor, 11000000);
      expect(a.maturesOn, const CalDate(2028, 7, 3));
    });

    test('a footer full of numbers never gives a figure', () {
      final a = _read(
        'Karnataka Bank <alerts@karnatakabank.com>',
        'Your FD is booked',
        'Dear Customer,\n'
            'Your fixed deposit has been booked successfully.\n'
            'FD No: XXXXXX2290\n'
            'Principal: Rs 75,000.00\n'
            'ROI: 7.40% p.a.\n'
            'Maturity Date: 14-Jun-2028\n\n'
            '----------------------------------------\n'
            'Karnataka Bank | CIN: L85110KA1924PLC001128 | © 2026\n'
            'Paid up capital Rs. 3,77,81,000 | Toll free 1800 425 1444\n'
            'Deposits are insured by DICGC up to Rs. 5,00,000/- per depositor.\n'
            'Senior citizens earn up to 7.90% p.a. on 400 days.\n',
      )!;
      expect(a.principalMinor, 7500000);
      expect(a.rateBps, 740);
      expect(a.last4, '2290');
      expect(a.maturityAmountMinor, isNull);
    });

    test('the bank reply on top of the customer question is the advice', () {
      final a = _read(
        'Emirates NBD <care@emiratesnbd.com>',
        'RE: Status of my deposit',
        'Dear Customer,\n'
            'Your term deposit has been renewed as per your instruction. '
            'Details: Deposit no. XX6608, amount AED 410,000.00, rate 4.25 %, '
            'from 4th Feb 2027, maturing on 4 February 2028.\n\n'
            'Regards,\nEmirates NBD\n\n'
            'On Tue, 2 Feb 2027 at 09:12, A Customer <someone@example.org> wrote:\n'
            '> Has my deposit renewed yet? Please confirm.\n'
            '> Thanks\n',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(a.bank, 'Emirates NBD');
      expect(a.principalMinor, 41000000);
      expect(a.rateBps, 425);
      expect(a.startOn, const CalDate(2027, 2, 4));
      expect(a.maturesOn, const CalDate(2028, 2, 4));
      expect(a.last4, '6608');
    });

    test(
      'a quoted advice under a short reply is still read from the quote',
      () {
        // Guard: the reply-on-top rule does not drop a quoted advice.
        final a = _read(
          'A Customer <someone@example.org>',
          'Re: Deposit opened',
          'Thanks, noted.\n\n'
              'On Mon, 1 Mar 2027 at 10:00, IDBI Bank <alerts@idbibank.co.in> wrote:\n'
              '> Your fixed deposit has been opened successfully.\n'
              '> Deposit No: XXXX8125\n'
              '> Amount: Rs 2,00,000.00\n'
              '> Maturity Date: 01-Mar-2028\n',
        )!;
        expect(a.bank, 'IDBI Bank');
        expect(a.principalMinor, 20000000);
        expect(a.last4, '8125');
      },
    );

    test('list bullets and quote marks are no part of a label', () {
      final a = _read(
        'Yes Bank <alerts@yesbank.in>',
        'FD booked',
        'Your FD has been booked successfully.\n'
            '> Deposit No.: XXXXXX0917\n'
            '• Amount: ₹ 1,80,000\n'
            '* ROI: 7.75 %\n'
            '- Matures on: 21-Jan-2028\n',
      )!;
      expect(a.last4, '0917');
      expect(a.principalMinor, 18000000);
      expect(a.rateBps, 775);
      expect(a.maturesOn, const CalDate(2028, 1, 21));
    });
  });

  group('amounts and dates', () {
    test('"INR." and "AED." are currency marks, never a zero amount', () {
      final a = _read(
        'Bandhan Bank <alerts@bandhanbank.com>',
        'Fixed deposit booked',
        'Your fixed deposit has been booked successfully.\n'
            'FD NUMBER :- XXXX3304\n'
            'DEPOSIT AMOUNT :- INR.95,500.00\n'
            'AMOUNT ON MATURITY :- INR. 1,02,331/-\n'
            'DATE OF MATURITY :- 3rd Jan\'28\n'
            'OPENING DATE :- 3 Jan\'27\n',
      )!;
      expect(a.principalMinor, 9550000);
      expect(a.maturityAmountMinor, 10233100);
      expect(a.maturesOn, const CalDate(2028, 1, 3));
      expect(a.startOn, const CalDate(2027, 1, 3));
    });

    test('a long deposit number before the amount is never the amount', () {
      final a = _read(
        'RBL Bank <alerts@rblbank.com>',
        'FD renewal advice. 309912345678 INR 4,10,000.00 @ 7.1 % matures '
            '05/05/2028',
        'Dear Customer,\nThe details are in the subject line.\nRBL Bank\n',
      )!;
      expect(a.principalMinor, 41000000);
      expect(a.rateBps, 710);
      expect(a.last4, '5678');
    });

    test('"w.e.f." starts the term, with or without dots', () {
      final a = _read(
        'Mashreq <alerts@mashreq.com>',
        'Term deposit',
        'Dear Customer, your term deposit has been placed. A/c XXXXXX4122 '
            'for AED. 60,000.00 @ 4.05% w.e.f 07-Mar-2027, maturing on '
            '07-Sep-2027. -Mashreq',
      )!;
      expect(a.principalMinor, 6000000);
      expect(a.rateBps, 405);
      expect(a.startOn, const CalDate(2027, 3, 7));
      expect(a.maturesOn, const CalDate(2027, 9, 7));
    });
  });

  group('advance auto renewal notices', () {
    test('"will be rolled over automatically": a renewal notice', () {
      final a = _read(
        'Federal Bank <alerts@federalbank.co.in>',
        'Your deposit falls due soon',
        'Dear Customer,\n'
            'Your fixed deposit falls due shortly and will be rolled over '
            'automatically for a similar term.\n'
            'FD No. : XXXXXX6613\n'
            'Principal : Rs 2,22,000.00\n'
            'Current ROI : 7.15 %\n'
            'Start Date : 10-Feb-2026\n'
            'Due Date : 10-Feb-2027\n',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(a.renewalNotice, isTrue);
      expect(a.canAddHolding, isFalse, reason: 'a notice never adds one');
      expect(a.hasPrincipal, isTrue);
      expect(a.principalMinor, 22200000);
      expect(a.rateBps, 715, reason: 'the running term\'s rate');
      expect(a.startOn, const CalDate(2026, 2, 10));
      expect(a.maturesOn, const CalDate(2027, 2, 10));
      expect(a.last4, '6613');
    });

    test('"standing instruction" with "Existing ROI" in a header table', () {
      final a = _read(
        'Canara Bank <alerts@canarabank.com>',
        'Advance intimation of maturity',
        '<html><body><p>This is to inform you in advance that your term '
            'deposit will mature soon and will be auto-renewed as per your '
            'standing instruction.</p><table>'
            '<tr><td>Deposit No.</td><td>Deposit Amount</td>'
            '<td>Existing ROI</td><td>Matures on</td></tr>'
            '<tr><td>XXXX9031</td><td>&#8377; 5,00,000</td><td>6.80 %</td>'
            '<td>Mar 3rd, 2027</td></tr></table></body></html>',
      )!;
      expect(a.renewalNotice, isTrue);
      expect(a.principalMinor, 50000000);
      expect(a.rateBps, 680);
      expect(a.maturesOn, const CalDate(2027, 3, 3));
    });

    test('a forwarded notice that says "before maturity" is never closed', () {
      final a = _read(
        'A Customer <someone@example.org>',
        'Fwd: Auto renewal of your deposit',
        'fyi\n\n'
            '---------- Forwarded message ---------\n'
            'From: First Abu Dhabi Bank <alerts@bankfab.com>\n'
            'Subject: Auto renewal of your deposit\n\n'
            'Your deposit will roll over on maturity. To change this, reach '
            'us 3 working days before maturity.\n'
            'Deposit no. XXXXXX5802, amount AED 88,000.00, maturing on '
            '2027-04-19.\n',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(a.renewalNotice, isTrue);
      expect(a.bank, 'First Abu Dhabi Bank');
      expect(a.maturesOn, const CalDate(2027, 4, 19));
    });

    test('guard: a reminder that renews only without an instruction', () {
      expect(
        _read(
          'HDFC Bank <alerts@hdfcbank.net>',
          'Your fixed deposit is maturing soon',
          'Your FD XXXXXX1209 of Rs.3,00,000.00 will mature on 05-Mar-2027. '
              'If we do not hear from you, it will be renewed for the same '
              'tenure.',
        ),
        isNull,
      );
    });

    test('guard: a renewal reminder that asks to renew now is a promotion', () {
      expect(
        _read(
          'Kotak Mahindra Bank <alerts@kotak.com>',
          'Your FD is maturing soon',
          'Your FD XXXX4400 of Rs 1,00,000 is maturing on 12-Mar-2027. '
              'Renew now at 7.40% p.a. It will be auto renewed otherwise.',
        ),
        isNull,
      );
    });

    test('guard: a booking that will renew itself is an opening', () {
      final a = _read(
        'ICICI Bank <alerts@icicibank.com>',
        'Fixed Deposit booked',
        'Your Fixed Deposit has been booked successfully. It will be '
            'renewed automatically on maturity.\n'
            'Deposit No: XXXX7741\nAmount: Rs 1,50,000.00\n'
            'Maturity Date: 08-Mar-2028\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.renewalNotice, isFalse);
      expect(a.canAddHolding, isTrue);
    });

    test('guard: a renewal advice is no notice, its "Existing ROI" is old', () {
      final a = _read(
        'Indian Bank <alerts@indianbank.in>',
        'Deposit renewed',
        'Your deposit has been renewed for a further period.\n'
            'Deposit Number : XXXXXX3360\n'
            'Renewed Amount : Rs. 1,25,000.00\n'
            'Existing ROI : 6.50 %\n'
            'Renewal Rate : 7.00 %\n'
            'Next Maturity : 15 Mar 2028\n',
      )!;
      expect(a.renewalNotice, isFalse);
      expect(a.rateBps, 700, reason: 'never the earlier term\'s rate');
      expect(a.principalMinor, 12500000);
      expect(a.maturesOn, const CalDate(2028, 3, 15));
    });
  });

  group('labels', () {
    test('"Original Deposit" and "Maturity Amount Credited"', () {
      final a = _read(
        'Equitas Small Finance Bank <alerts@equitasbank.com>',
        'Deposit matured',
        'Your fixed deposit has matured and the proceeds have been credited.\n'
            'FD No. : XXXXXX0071\n'
            'Original Deposit : ₹1,20,000.00\n'
            'Gross Interest : Rs.9,900.00\n'
            'Maturity Amount Credited : INR 1,29,900.00\n'
            'Due Date : 02 Mar 2027\n'
            'Credited to : XXXXXX8800\n',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.principalMinor, 12000000);
      expect(a.maturityAmountMinor, 12990000);
      expect(a.maturesOn, const CalDate(2027, 3, 2));
      expect(a.last4, '0071', reason: 'never the account credited');
    });

    test('"Amount:" alone is the principal; "Interest earned" is not', () {
      final a = _read(
        'Bank of Maharashtra <alerts@mahabank.co.in>',
        'Deposit renewal advice',
        'This is to confirm the renewal of your term deposit.\n'
            'TDR No. - XXXX4519\n'
            'Amount - Rs.2,40,000/-\n'
            'Applicable Rate - 6.95% per annum\n'
            'Effective Date - 12-Mar-2027\n'
            'Next Maturity - 12 Mar\'29\n'
            'Interest earned in previous term - Rs.16,680.00\n',
      )!;
      expect(a.principalMinor, 24000000);
      expect(a.rateBps, 695);
      expect(a.startOn, const CalDate(2027, 3, 12));
      expect(a.maturesOn, const CalDate(2029, 3, 12));
    });

    test('"RENEWED AMOUNT" with a "Principal" column header', () {
      final a = _read(
        'Indian Overseas Bank <alerts@iob.in>',
        'Your FD has been renewed',
        'Your deposit matured and has been renewed.\n\n'
            'FD No.        |Principal         |Renewal Rate\n'
            '--------------+------------------+-------------\n'
            'XXXX2207      |INR 2,05,000.00   |7.05 %\n\n'
            'Renewal Date - 03-Mar-2027\n'
            'Next Maturity - 2028-03-03\n',
      )!;
      expect(a.principalMinor, 20500000);
      expect(a.rateBps, 705);
      expect(a.startOn, const CalDate(2027, 3, 3));
      expect(a.maturesOn, const CalDate(2028, 3, 3));
      expect(a.last4, '2207');
    });

    test('prose maturity amount after the principal', () {
      final a = _read(
        'UCO Bank <alerts@ucobank.com>',
        'Fixed deposit matured',
        'We wish to inform you that your deposit has matured. Summary: '
            'Deposit no. XX5516, amount ₹3,00,000.00, from 01-Dec-2026, '
            'maturing on 01-Mar-2027, maturity amount INR. 3,05,250.00.',
      )!;
      expect(a.principalMinor, 30000000);
      expect(a.maturityAmountMinor, 30525000);
      expect(a.startOn, const CalDate(2026, 12, 1));
      expect(a.maturesOn, const CalDate(2027, 3, 1));
    });
  });

  group('closures', () {
    test('subject-only closure with a bare deposit number', () {
      final a = _read(
        'Punjab National Bank <alerts@pnb.co.in>',
        'Deposit closed prematurely. 40221187654321 Rs.2,75,000.00 '
            'maturing 11-Aug-2027',
        'Dear Customer,\n\nThis is an automated message.\n\n'
            'Regards,\nPunjab National Bank\n',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.principalMinor, 27500000);
      expect(a.last4, '4321');
      expect(a.maturesOn, const CalDate(2027, 8, 11));
    });

    test('one-line closure with "INR."', () {
      final a = _read(
        'Axis Bank <alerts@axisbank.com>',
        'Deposit closed',
        'Dear Customer, FD closed prematurely. A/c XX9054 for INR. '
            '6,40,000.00. -Axis Bank',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.principalMinor, 64000000);
      expect(a.last4, '9054');
    });

    test('guard: a subject with money but no deposit word is not read', () {
      expect(
        _read(
          'Axis Bank <alerts@axisbank.com>',
          'Payment of Rs.2,75,000.00 received 40221187654321',
          'Dear Customer,\nThank you.\nAxis Bank\n',
        ),
        isNull,
      );
    });
  });

  group('global banks', () {
    test('Standard Chartered from sc.com: its UAE arm by the signature', () {
      final a = _read(
        'Standard Chartered <alerts@sc.com>',
        'Fixed deposit matured',
        'Your fixed deposit has matured and the proceeds have been '
            'credited to your account.\n'
            'Deposit Account No. : XXXXXXXX3307\n'
            'Principal : AED 150,000.00\n'
            'Maturity Amount : AED 152,812.50\n'
            'Maturity Date : 10-Mar-2027\n\n'
            'Standard Chartered Bank Middle East Limited, UAE\n',
      )!;
      expect(a.bank, 'Standard Chartered');
      expect(a.country, 'AE');
      expect(a.currency, 'AED');
    });

    test('guard: a global bank with no country words keeps country empty', () {
      final a = _read(
        'Standard Chartered <alerts@sc.com>',
        'Fixed deposit booked',
        'Your fixed deposit has been booked successfully.\n'
            'Deposit No. : XXXX1180\nPrincipal : USD 20,000.00\n'
            'Maturity Date : 10-Mar-2028\n',
      )!;
      expect(a.bank, 'Standard Chartered');
      expect(a.country, '');
      expect(a.currency, 'USD');
    });

    test('known global sender domains', () {
      expect(depositBankForDomain('sc.com')?.name, 'Standard Chartered');
      expect(depositBankForDomain('mail.sc.com')?.country, '');
      expect(depositBankForDomain('hsbc.com')?.name, 'HSBC');
      // A country's own domain keeps its country.
      expect(depositBankForDomain('hsbc.ae')?.country, 'AE');
      expect(depositBankForDomain('sib.co.in')?.name, 'South Indian Bank');
      expect(countryForText('licensed by the Central Bank of the UAE'), 'AE');
      expect(countryForText('Thank you for banking with us.'), '');
    });
  });
}
