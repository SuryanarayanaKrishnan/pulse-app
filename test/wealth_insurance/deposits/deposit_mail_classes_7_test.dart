import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/deposit_banks.dart';
import 'package:pulse/core/engine/deposit_mail.dart';

/// FD advice classes from the seventh unseen batch (#647), written as fresh
/// variants in new wording (not copies of the batch): facts printed only in
/// image alt text, attachment file names or the subject; ALL CAPS and
/// abbreviated labels ("MAT DT", "DEP AMT", "TD A/C"); amounts in words;
/// figures that must agree with each other; the country of co-operative,
/// small finance and other banks; small savings schemes that are never a
/// fixed deposit; tax saver, company and Islamic deposits; renewal by
/// default notices; and mails flattened to one line or hard wrapped. Each
/// class has an overreach guard. Synthetic only: made-up names, numbers and
/// amounts.

DepositAdvice? _read(String from, String subject, String body) =>
    detectDepositAdvice(from: from, subject: subject, body: body);

String? _iso(CalDate? d) => d?.toString();

void main() {
  group('facts in alt text, attachment names and the subject', () {
    test('an HTML advice whose amount is only in an image alt text', () {
      final a = _read(
        'Al Masraf <deposits@almasraf.ae>',
        'Term deposit placed',
        '<html><body><p>Your term deposit is now open.</p>'
            '<img src="cid:hero" alt="Amount placed AED 82,500.00">'
            '<table><tr><td>Deposit ref</td><td>XXXXXX7310</td></tr>'
            '<tr><td>Profit rate</td><td>3.40% p.a.</td></tr>'
            '<tr><td>Start date</td><td>04 Feb 2027</td></tr>'
            '<tr><td>Maturity date</td><td>04 Aug 2027</td></tr></table>'
            '</body></html>',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.bank, 'Al Masraf');
      expect(a.country, 'AE');
      expect(a.principalMinor, 8250000);
      expect(a.rateBps, 340);
      expect(_iso(a.startOn), '2027-02-04');
      expect(_iso(a.maturesOn), '2027-08-04');
      expect(a.last4, '7310');
    });

    test('a text advice with "[image: ...]" lines', () {
      final a = _read(
        'Ruya <hello@ruya.ae>',
        'Your Wakala deposit is open',
        '[image: Ruya]\n'
            'Your Wakala deposit is open\n'
            '[image: Deposit amount AED 40,000.00]\n'
            'Deposit no.   XXXX5521\n'
            'Expected profit   3.90% p.a.\n'
            'Maturity   12 May 2027\n',
      )!;
      expect(a.principalMinor, 4000000);
      expect(a.rateBps, 390);
      expect(_iso(a.maturesOn), '2027-05-12');
      expect(a.last4, '5521');
    });

    test('guard: alt text never overrides a figure the text prints', () {
      final a = _read(
        'ADCB <alerts@adcb.com>',
        'Fixed deposit booked',
        'Your fixed deposit has been booked.\n'
            'Deposit amount: AED 60,000.00\n'
            'Deposit no.: XXXX1180\n'
            'Maturity date: 01/09/2027\n'
            '[image: Deposit amount AED 99,999.00]\n',
      )!;
      expect(a.principalMinor, 6000000);
    });

    test('guard: a promotion in alt text is still no advice', () {
      expect(
        _read(
          'Bank <offers@bankfab.com>',
          'Grow your savings',
          '[image: Fixed deposit rates up to 4.75% p.a. Book now]\n'
              'Open a fixed deposit in minutes on the app.\n',
        ),
        isNull,
      );
    });

    test('the deposit number only in the attachment name', () {
      final a = _read(
        'Emirates NBD <deposits@emiratesnbd.com>',
        'Fixed deposit confirmation',
        'Dear Customer,\n'
            'We confirm the booking of your fixed deposit.\n'
            'Principal: AED 120,000.00\n'
            'Rate: 4.05% p.a.\n'
            'Value date: 15-02-2027\n'
            'Maturity date: 15-02-2028\n'
            '\n'
            'Attachments: FD-Confirmation-7720018845.pdf (84 KB)\n',
      )!;
      expect(a.last4, '8845');
      expect(a.principalMinor, 12000000);
    });

    test('guard: a statement file name gives no deposit number', () {
      final a = _read(
        'Emirates NBD <deposits@emiratesnbd.com>',
        'Fixed deposit confirmation',
        'We confirm the booking of your fixed deposit.\n'
            'Principal: AED 120,000.00\n'
            'Maturity date: 15-02-2028\n'
            'Attachment: Statement_Feb_2027_5521390044.pdf\n',
      );
      expect(a?.last4, isNull);
    });

    test('a subject that names the number and the maturity', () {
      final a = _read(
        'Federal Bank <alerts@federalbank.co.in>',
        'FD XXXX4410 renewed till 20-Mar-2028',
        'Your fixed deposit has been renewed for another term.\n'
            'Renewed amount: Rs. 3,15,000.00\n'
            'Rate of interest: 7.10% p.a.\n',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(a.last4, '4410');
      expect(_iso(a.maturesOn), '2028-03-20');
    });

    test('guard: a body date wins over the subject', () {
      final a = _read(
        'Federal Bank <alerts@federalbank.co.in>',
        'FD XXXX4410 renewed till 20-Mar-2028',
        'Your fixed deposit has been renewed.\n'
            'Renewed amount: Rs. 3,15,000.00\n'
            'Maturity date: 22-Mar-2028\n',
      )!;
      expect(_iso(a.maturesOn), '2028-03-22');
    });
  });

  group('capitals and short labels', () {
    test('an SMS style opening with MAT DT and MAT AMT', () {
      final a = _read(
        'TJSB Bank <sms@tjsbbank.co.in>',
        'FD OPENED',
        'FD A/C NO 004512998871 OPENED FOR RS 60,000.00 @7.25% FOR 400 DAYS. '
            'MAT DT 18/03/2028 MAT AMT RS 64,910.00. TJSB SAHAKARI BANK',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.country, 'IN');
      expect(a.principalMinor, 6000000);
      expect(a.rateBps, 725);
      expect(_iso(a.maturesOn), '2028-03-18');
      expect(a.maturityAmountMinor, 6491000);
      expect(a.last4, '8871');
    });

    test('label lines in capitals with short forms', () {
      final a = _read(
        'Bank of India <alerts@bankofindia.co.in>',
        'TERM DEPOSIT ADVICE',
        'TD A/C: 448800117732\n'
            'DEP AMT: RS 2,50,000.00\n'
            'INT RATE: 6.80% P.A.\n'
            'VAL DT: 02/02/2027\n'
            'MAT DT: 02/02/2029\n'
            'MAT VAL: RS 2,85,410.00\n'
            'YOUR DEPOSIT HAS BEEN OPENED SUCCESSFULLY.\n',
      )!;
      expect(a.principalMinor, 25000000);
      expect(a.rateBps, 680);
      expect(_iso(a.startOn), '2027-02-02');
      expect(_iso(a.maturesOn), '2029-02-02');
      expect(a.maturityAmountMinor, 28541000);
      expect(a.last4, '7732');
    });

    test('a premature closure text in capitals', () {
      final a = _read(
        'Cosmos Bank <sms@cosmosbank.com>',
        'TD CLOSED',
        'TD A/C 330019004421 FOR RS 85,000.00 CLOSED ON 09-02-2027 '
            '(PREMATURE). PROCEEDS CREDITED TO SB A/C XX0912.',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.principalMinor, 8500000);
      expect(a.last4, '4421');
      expect(a.country, 'IN');
    });

    test('guard: the payout account is never the deposit number', () {
      final a = _read(
        'Cosmos Bank <sms@cosmosbank.com>',
        'TD CLOSED',
        'YOUR TD FOR RS 85,000.00 CLOSED ON 09-02-2027 (PREMATURE). '
            'PROCEEDS CREDITED TO YOUR ACCOUNT XXXX0912.',
      );
      expect(a?.last4, isNot('0912'));
    });

    test('guard: "closed before maturity on" is the closing day', () {
      final a = _read(
        'Mashreq <alerts@mashreq.com>',
        'Deposit closed',
        'Your term deposit XXXX6620 of AED 70,000.00 was closed before '
            'maturity on 03 Feb 2027. AED 70,410.00 has been credited.',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.maturesOn, isNull);
    });
  });

  group('amounts in words', () {
    test('Indian rupees in words only', () {
      final a = _read(
        'Karnataka Bank <branch@karnatakabank.com>',
        'Term deposit advice',
        'We advise that a term deposit has been opened in your name.\n'
            'A sum of Rupees Two Lakh Twenty Five Thousand only has been '
            'accepted on 06/02/2027 for a period of 24 months.\n'
            'Interest at the rate of 7.05% per annum will be paid on '
            'maturity, that is on 06/02/2029.\n'
            'Deposit account number 6612009877 is to be quoted in all '
            'correspondence.\n',
      )!;
      expect(a.principalMinor, 22500000);
      expect(a.currency, 'INR');
      expect(a.rateBps, 705);
      expect(_iso(a.startOn), '2027-02-06');
      expect(_iso(a.maturesOn), '2029-02-06');
      expect(a.last4, '9877');
    });

    test('UAE dirhams in words with fils', () {
      final a = _read(
        'Bank of Sharjah <deposits@bankofsharjah.com>',
        'Deposit placed',
        'Your fixed deposit has been placed.\n'
            'Deposit amount: UAE Dirhams Seventy Five Thousand and fils fifty '
            'only\n'
            'Deposit no.: XXXX3307\n'
            'Maturity date: 10/08/2027\n',
      )!;
      expect(a.principalMinor, 7500050);
      expect(a.currency, 'AED');
    });

    test('guard: words with no currency are not an amount', () {
      final a = _read(
        'Karnataka Bank <branch@karnatakabank.com>',
        'Term deposit advice',
        'Your term deposit has been opened.\n'
            'Deposit no.: XXXX1212\n'
            'Tenure: Two Years only\n'
            'Maturity date: 06/02/2029\n',
      );
      expect(a?.principalMinor ?? 0, 0);
    });
  });

  group('figures that must agree', () {
    test('maturity amount read before the amount placed is swapped', () {
      final a = _read(
        'HDFC Bank <alerts@hdfcbank.net>',
        'FD booked',
        'Your fixed deposit has been booked.\n'
            'Deposit no.: XXXX5501\n'
            'Amount: Rs. 1,12,400.00\n'
            'Amount at maturity: Rs. 1,00,000.00\n'
            'Maturity date: 01/03/2028\n',
      )!;
      expect(a.principalMinor, 10000000);
      expect(a.maturityAmountMinor, 11240000);
    });

    test('guard: a closure may pay out less than was placed', () {
      final a = _read(
        'Axis Bank <alerts@axisbank.com>',
        'FD closed prematurely',
        'Your fixed deposit XXXX8819 was closed prematurely.\n'
            'Principal: Rs. 50,000.00\n'
            'Amount credited: Rs. 49,850.00\n',
      )!;
      expect(a.principalMinor, 5000000);
      expect(a.maturityAmountMinor, 4985000);
    });

    test('a start date from prose after the maturity gives way', () {
      final a = _read(
        'ICICI Bank <alerts@icicibank.com>',
        'FD opened',
        'Your FD XXXX2270 of Rs 75,000 was booked on 05/03/2029 by '
            'standing instruction.\n'
            'Maturity date: 05/03/2028\n',
      )!;
      expect(_iso(a.maturesOn), '2028-03-05');
      expect(a.startOn, isNull);
    });

    test('the senior citizen rate the deposit earns, not the bonus', () {
      final a = _read(
        'Utkarsh Small Finance Bank <care@utkarsh.bank>',
        'Your Fixed Deposit is booked',
        'Thank you for booking a fixed deposit.\n'
            'FD Number: 551200991184\n'
            'Deposit amount: ₹2,00,000\n'
            'Interest rate: 8.75 % p.a. (includes 0.60% extra for senior '
            'citizens)\n'
            'Maturity date: 14-Mar-2029\n',
      )!;
      expect(a.rateBps, 875);
      expect(a.country, 'IN');
    });

    test('guard: a rate beyond 20% is no deposit rate', () {
      final a = _read(
        'ICICI Bank <alerts@icicibank.com>',
        'FD opened',
        'Your FD XXXX2270 of Rs 75,000 has been opened.\n'
            'Rate: 72.5%\n'
            'Maturity date: 05/03/2028\n',
      )!;
      expect(a.rateBps, isNull);
    });
  });

  group('country of the bank', () {
    test('listed co-operative, small finance and J&K banks are Indian', () {
      for (final d in [
        'saraswatbank.com',
        'svcbank.com',
        'nkgsb-bank.com',
        'cosmosbank.com',
        'jkbank.com',
        'utkarsh.bank',
      ]) {
        expect(depositBankForDomain(d)?.country, 'IN', reason: d);
      }
      expect(depositBankForDomain('almasraf.ae')?.country, 'AE');
    });

    test('an unlisted co-operative bank is Indian by its name', () {
      final a = _read(
        'Shree Ganesh Nagari Sahakari Bank <fd@sgnsb.org>',
        'FD receipt',
        'Your fixed deposit has been opened.\n'
            'FDR No.: 77100231\n'
            'Amount: 40,000.00\n'
            'Maturity date: 01/03/2028\n'
            'Shree Ganesh Nagari Sahakari Bank Ltd.\n',
      )!;
      expect(a.country, 'IN');
      expect(a.currency, 'INR');
    });

    test('guard: a global bank keeps the country its mail says', () {
      // A US dollar deposit at a global bank names no country. (A dirham
      // or rupee deposit is held in the UAE or India, #752.)
      final a = _read(
        'Citibank <alerts@citi.com>',
        'Time deposit booked',
        'Your time deposit has been booked successfully.\n'
            'Deposit no.: XXXX7702\n'
            'Amount: USD 90,000.00\n'
            'Maturity date: 10/09/2027\n',
      )!;
      expect(a.country, '');
    });
  });

  group('small savings are never a fixed deposit', () {
    for (final (name, subject, body) in [
      (
        'PPF',
        'PPF contribution received',
        'Public Provident Fund deposit received.\nPPF A/c: XXXX4410\n'
            'Amount deposited: Rs 50,000.00\nAccount matures on 31/03/2038\n',
      ),
      (
        'NSC',
        'NSC purchase confirmation',
        'National Savings Certificate issued.\nCertificate no.: 88120044\n'
            'Deposit amount: Rs 1,00,000\nRate: 7.7%\nMatures on 01/02/2032\n',
      ),
      (
        'KVP',
        'Kisan Vikas Patra issued',
        'Your Kisan Vikas Patra deposit of Rs 25,000 has been booked.\n'
            'Certificate no.: 99120011\nMaturity date: 01/05/2036\n',
      ),
      (
        'SCSS',
        'SCSS account opened',
        'Your Senior Citizens Savings Scheme deposit has been opened.\n'
            'Account no.: 55001122\nDeposit amount: Rs 5,00,000\n'
            'Rate: 8.2%\nMaturity date: 01/02/2032\n',
      ),
    ]) {
      test('$name is no fixed deposit', () {
        expect(
          _read('Post Office <care@indiapost.gov.in>', subject, body),
          isNull,
        );
      });
    }

    test('guard: an FD funded from a savings account still reads', () {
      final a = _read(
        'Canara Bank <alerts@canarabank.com>',
        'Fixed deposit opened',
        'Your fixed deposit has been opened, debited from your savings '
            'account XXXX0091.\nDeposit no.: XXXX7310\n'
            'Amount: Rs 80,000.00\nMaturity date: 01/02/2028\n',
      )!;
      expect(a.last4, '7310');
    });
  });

  group('tax saver, company and Islamic deposits', () {
    test('a tax saver deposit "is open" with its lock-in', () {
      final a = _read(
        'Indian Overseas Bank <alerts@iob.in>',
        'Tax saving term deposit',
        'Your tax saving term deposit is open.\n'
            'Account: 22104400918812\n'
            'Amount: Rs.1,50,000\n'
            'Lock-in: 5 years, no premature withdrawal\n'
            'ROI: 6.50%\n'
            'Opened on: 01-02-2027\n'
            'Matures on: 01-02-2032\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 15000000);
      expect(_iso(a.startOn), '2027-02-01');
      expect(a.last4, '8812');
    });

    test('a company deposit maturity paid by NEFT', () {
      final a = _read(
        'Mahindra Finance <fd@mahindrafinance.com>',
        'Deposit maturity',
        'FDR No.: 88004129931\n'
            'Deposit amount: Rs. 2,00,000.00\n'
            'Maturity amount: Rs. 2,47,800.00\n'
            'The maturity amount has been paid to your registered bank '
            'account.\n',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.maturityAmountMinor, 24780000);
    });

    test('an Islamic maturity with "Total credited"', () {
      final a = _read(
        'Sharjah Islamic Bank <deposits@sib.ae>',
        'Deposit matured',
        'Your Mudaraba deposit 551009223318 matured on 03-FEB-2027.\n'
            'Investment amount: AED 35,000.00\n'
            'Profit paid: AED 610.40\n'
            'Total credited: AED 35,610.40\n',
      )!;
      expect(a.principalMinor, 3500000);
      expect(a.maturityAmountMinor, 3561040);
      expect(_iso(a.maturesOn), '2027-02-03');
    });

    test('guard: the profit paid is never the payout', () {
      final a = _read(
        'Sharjah Islamic Bank <deposits@sib.ae>',
        'Deposit matured',
        'Your Mudaraba deposit 551009223318 matured on 03-FEB-2027.\n'
            'Investment amount: AED 35,000.00\n'
            'Profit paid: AED 610.40\n',
      )!;
      expect(a.maturityAmountMinor, isNot(61040));
    });
  });

  group('renewal by default', () {
    test('"if we do not hear from you" is a renewal notice', () {
      final a = _read(
        'United Arab Bank <alerts@uab.ae>',
        'Your deposit matures next week',
        'Your deposit matures on 22 Feb 2027.\n'
            'Deposit XXXX6604 | AED 55,000.00 | current rate 3.95% p.a.\n'
            'If we do not hear from you, it will be rolled over for the same '
            'period at the rate on that day.\n',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(a.renewalNotice, isTrue);
      expect(a.canAddHolding, isFalse);
      expect(_iso(a.maturesOn), '2027-02-22');
      expect(a.rateBps, 395);
    });

    test('a formal intimation renewing by default', () {
      final a = _read(
        'Bank of India <branch@bankofindia.co.in>',
        'Intimation of maturity',
        'This is to inform you that your Term Deposit Account No. '
            '771100223344 for Rs. 4,00,000.00 is due for maturity on '
            '02/03/2027. Where no instruction is received, the deposit '
            'shall be renewed automatically for the same period.\n',
      )!;
      expect(a.renewalNotice, isTrue);
      expect(_iso(a.maturesOn), '2027-03-02');
      expect(a.last4, '3344');
    });

    test('guard: a "maturing soon" reminder that renews only failing an '
        'instruction stays out', () {
      expect(
        _read(
          'FAB <alerts@bankfab.com>',
          'Your fixed deposit is maturing soon',
          'Your FD XXXX1201 of AED 20,000.00 will mature on 01-Mar-2027. If '
              'no instruction is given it will be auto renewed.',
        ),
        isNull,
      );
    });
  });

  group('one-line and hard-wrapped mails', () {
    test('labelled facts strung together as sentences', () {
      final a = _read(
        'Indian Bank <alerts@indianbank.in>',
        'Deposit renewed',
        'Dear Customer. Your deposit has been renewed. Deposit No.: '
            'XXXX9014. Renewed amount: Rs 1,20,000.00. Rate: 6.90%. Renewal '
            'date: 03-02-2027. Maturity date: 03-02-2028. Thank you.',
      )!;
      expect(a.principalMinor, 12000000);
      expect(a.rateBps, 690);
      expect(_iso(a.startOn), '2027-02-03');
      expect(_iso(a.maturesOn), '2028-02-03');
      expect(a.last4, '9014');
    });

    test('a sentence wrapped across lines', () {
      final a = _read(
        'CBD <alerts@cbd.ae>',
        'FD matured',
        'Your Time Deposit no. XXXX4471 of AED 64,000.00 matured on\n'
            '18/02/2027. AED 64,880.25 has been credited to your account\n'
            'XXXX9310.\n',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(_iso(a.maturesOn), '2027-02-18');
      expect(a.maturityAmountMinor, 6488025);
      expect(a.last4, '4471');
    });

    test('guard: label lines are never joined into one', () {
      final a = _read(
        'Axis Bank <alerts@axisbank.com>',
        'FD booked',
        'Your fixed deposit has been booked successfully with us today\n'
            'Deposit no.: XXXX6612\n'
            'Amount: Rs 90,000.00\n'
            'Maturity date: 12/12/2027\n',
      )!;
      expect(a.last4, '6612');
      expect(_iso(a.maturesOn), '2027-12-12');
    });
  });
}
