import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/deposit_banks.dart';
import 'package:pulse/core/engine/deposit_mail.dart';

/// FD advice classes from the sixth unseen batch (#646), written as fresh
/// variants in new wording (not copies of the batch): company (NBFC and
/// housing finance) deposit acknowledgements, tax saver lock-in wording,
/// split currency cells and units in column headings, the bank named by the
/// mail's own words before any sender domain (forwarded from a mailbox,
/// generic domains), renewal notices and advices in bullet, PDF and "Dhs"
/// layouts, effective senior citizen rates, maturity amounts in columns,
/// two-digit years and unpadded dates, closures with two rates, and a
/// renewal's new deposit number. Each class has an overreach guard.
/// Synthetic only: made-up names, numbers and amounts.

DepositAdvice? _read(String from, String subject, String body) =>
    detectDepositAdvice(from: from, subject: subject, body: body);

void main() {
  group('company deposits', () {
    test('an NBFC acknowledgement with an FD receipt number is opened', () {
      final a = _read(
        'Sundaram Finance <fd.desk@sundaramfinance.in>',
        'Deposit acknowledgement',
        'Dear Investor,\n'
            'Thank you for placing your money in the Sundaram Finance Fixed '
            'Deposit. Your investment has been received and the receipt is '
            'enclosed.\n'
            'FD Receipt No. : SF40071239\n'
            'Scheme : Non cumulative, quarterly\n'
            'Deposit Amount : Rs 2,00,000.00\n'
            'Rate of Interest : 7.95% p.a.\n'
            'Period : 36 Months\n'
            'Date of Deposit : 03-Jan-2027\n'
            'Date of Maturity : 03-Jan-2030\n'
            'Company deposits are not covered by DICGC. Premature withdrawal '
            'is permitted after 3 months at a lower rate.\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.bank, 'Sundaram Finance');
      expect(a.country, 'IN');
      expect(a.principalMinor, 20000000);
      expect(a.rateBps, 795);
      expect(a.startOn, const CalDate(2027, 1, 3));
      expect(a.maturesOn, const CalDate(2030, 1, 3));
      expect(a.last4, '1239');
    });

    test('a company deposit marketing mail is still no advice', () {
      // Guard: thanks and a receipt word, but nothing was placed.
      expect(
        _read(
          'Tata Capital <offers@tatacapital.com>',
          'Earn more with a company fixed deposit',
          'Thank you for choosing us. Open a fixed deposit today and earn '
              'up to 8.10% p.a. Rates are subject to change.\n',
        ),
        isNull,
      );
    });
  });

  group('tax saver lock-in', () {
    test('"premature closure is not permitted" never makes a closure', () {
      final a = _read(
        'Canara Bank <alerts@canarabank.com>',
        'Tax saving deposit confirmation',
        'Dear Customer,\n'
            'Your tax saving fixed deposit has been booked.\n'
            'Deposit No: 88123400017731\n'
            'Amount: Rs 1,20,000.00\n'
            'Rate: 6.70% p.a.\n'
            'Start date: 7/1/2027\n'
            'Lock-in: 5 years. Premature closure is not permitted and the '
            'deposit cannot be closed before maturity.\n'
            'Maturity date: 7/1/2032\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.startOn, const CalDate(2027, 1, 7));
      expect(a.maturesOn, const CalDate(2032, 1, 7));
    });

    test('a real premature closure is still a closure', () {
      // Guard: the lock-in rule only drops rule wording.
      final a = _read(
        'Canara Bank <alerts@canarabank.com>',
        'Deposit closed',
        'Dear Customer,\n'
            'Your fixed deposit has been closed prematurely as requested.\n'
            'Deposit No: 88123400019915\n'
            'Principal: Rs 60,000.00\n'
            'Amount credited: Rs 61,120.00\n',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
    });
  });

  group('tables', () {
    test('a currency in its own cell before the figure', () {
      final a = _read(
        'Emirates Islamic <noreply@emiratesislamic.ae>',
        'Deposit placed',
        '<html><body><p>Your deposit is now earning profit.</p><table>'
            '<tr><td>Deposit Number</td><td>XXXX3381</td></tr>'
            '<tr><td>Deposit Amount</td><td>AED</td><td>82,500</td></tr>'
            '<tr><td>Expected profit rate</td><td>3.95%</td></tr>'
            '<tr><td>Start date</td><td>04-JAN-2027</td></tr>'
            '<tr><td>Maturity date</td><td>04-JUL-2027</td></tr>'
            '<tr><td>Maturity amount</td><td>AED</td><td>84,124.51</td></tr>'
            '</table></body></html>',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.currency, 'AED');
      expect(a.principalMinor, 8250000);
      expect(a.maturityAmountMinor, 8412451);
      expect(a.rateBps, 395);
    });

    test('units in the headings and spaces a PDF widened', () {
      final a = _read(
        'IndusInd Bank <alerts@indusind.com>',
        'Term deposit advice',
        'TERM DEPOSIT ADVICE\n'
            'Deposit  No       Amount (Rs.)   ROI %   Value  Date   '
            'Maturity Amt (Rs.)\n'
            '400011223344      75,000.00      7.25    3/1/2027      '
            '80,612.40\n',
      )!;
      expect(a.last4, '3344');
      expect(a.currency, 'INR');
      expect(a.principalMinor, 7500000);
      expect(a.rateBps, 725);
      expect(a.startOn, const CalDate(2027, 1, 3));
      expect(a.maturityAmountMinor, 8061240);
    });

    test('a bare figure under a heading with no percent is no rate', () {
      // Guard: only a heading with "%" lends its sign to a bare figure.
      final a = _read(
        'IndusInd Bank <alerts@indusind.com>',
        'Term deposit advice',
        'Your fixed deposit has been opened successfully.\n'
            'Deposit No      Amount (Rs.)   Tenure (months)\n'
            '400011225566    75,000.00      12\n',
      )!;
      expect(a.rateBps, isNull);
      expect(a.principalMinor, 7500000);
    });

    test('a maturity amount in a second column row with an instruction', () {
      final a = _read(
        'ICICI Bank <alerts@icicibank.com>',
        'Your deposit will renew automatically',
        'Your fixed deposit is maturing soon. As per your instruction it '
            'will be renewed automatically.\n'
            'Deposit No.    Principal        Maturity date\n'
            'XXXXXX7120     INR90,000.00     09-FEB-2027\n'
            'Maturity amount    Maturity instruction\n'
            'INR96,410.25       Renew principal and interest\n',
      )!;
      expect(a.renewalNotice, isTrue);
      expect(a.maturityAmountMinor, 9641025);
      expect(a.principalMinor, 9000000);
    });
  });

  group('bank from the mail words', () {
    test('a forwarded advice names the bank, never the mailbox', () {
      final a = _read(
        'Priya <priya.k.1990@gmail.com>',
        'Fwd: Deposit opened',
        '<html><body><div>fyi</div><div>---------- Forwarded message '
            '---------<br>From: <b>Karur Vysya Bank</b> &lt;alerts@kvb.co.in'
            '&gt;</div><p>Your fixed deposit has been opened successfully.'
            '</p><table><tr><td>Deposit No</td><td>XXXX6612</td></tr>'
            '<tr><td>Amount</td><td>Rs 40,000.00</td></tr>'
            '<tr><td>Maturity date</td><td>12-Mar-2028</td></tr></table>'
            '</body></html>',
      )!;
      expect(a.bank, 'Karur Vysya Bank');
      expect(a.country, 'IN');
    });

    test('a forwarded advice that names no bank gives no bank', () {
      // Guard: a mailbox domain is never a bank, and the person is not.
      final a = _read(
        'Arun Nair <arun.nair.77@outlook.com>',
        'FW: deposit',
        'Your fixed deposit has been opened successfully.\n'
            'Deposit No: XXXX4410\n'
            'Amount: Rs 25,000.00\n'
            'Maturity date: 12-Mar-2028\n',
      )!;
      expect(a.bank, '');
      expect(a.bank.toLowerCase(), isNot(contains('outlook')));
    });

    test('a generic domain spells the bank out', () {
      final a = _read(
        'alerts@centralbankofindia.bank',
        'Deposit opened',
        'Your fixed deposit has been opened.\n'
            'Deposit No.: XXXX0815\n'
            'Amount: Rs 55,000.00\n'
            'Due date: 01-04-2029\n',
      )!;
      expect(a.bank, 'Central Bank of India');
      expect(a.country, 'IN');
    });

    test('the longer name wins over a name inside it', () {
      expect(
        depositBankInText('Regd. Office: Union Bank of India, Mumbai')?.name,
        'Union Bank of India',
      );
      expect(
        depositBankInText('South Indian Bank Ltd, Thrissur')?.name,
        'South Indian Bank',
      );
      // Guard: a plain word is no bank, and short acronyms need capitals.
      expect(depositBankInText('your federal tax and liv savings'), isNull);
      expect(isMailboxDomain('yahoo.co.in'), isTrue);
      expect(isMailboxDomain('sib.bank.in'), isFalse);
      expect(depositBankForDomain('sib.bank.in')?.name, 'South Indian Bank');
      expect(depositBankForDomain('sib.ae')?.name, 'Sharjah Islamic Bank');
    });
  });

  group('layouts', () {
    test('a dash glued to each label and Dhs amounts', () {
      final a = _read(
        'RAKBANK <alerts@rakbank.ae>',
        'FD booked',
        'Your Fixed Deposit has been opened successfully.\n'
            '-Deposit No.: 220019874411\n'
            '-Deposit Amount: Dhs 75000\n'
            '-Profit Rate: 3.70% (per annum)\n'
            '-Start Date: 2nd Jan\'27\n'
            '-Maturity Date: 2nd Jul\'27\n'
            '-Maturity instruction: Auto renewal of principal only\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.currency, 'AED');
      expect(a.principalMinor, 7500000);
      expect(a.startOn, const CalDate(2027, 1, 2));
      expect(a.last4, '4411');
    });

    test('a star glued to each label on a maturity advice', () {
      final a = _read(
        'NBF <alerts@nbf.ae>',
        'Deposit matured',
        'Your term deposit has matured today.\n'
            '*Deposit No.: XXXX0042\n'
            '*Principal: AED 40,000\n'
            '*Date of deposit: 4/9/2026\n'
            '*Maturity Date: 4/1/2027\n'
            '*Maturity Amount: AED 40,612.20\n',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.principalMinor, 4000000);
      expect(a.startOn, const CalDate(2026, 9, 4));
      expect(a.maturityAmountMinor, 4061220);
    });

    test('"rolled over on maturity unless you change it" is a notice', () {
      final a = _read(
        'Mashreq <alerts@mashreq.com>',
        'Your deposit matures soon',
        'Your deposit will be rolled over on maturity unless you change '
            'the instruction before the due date.\n'
            'Deposit No.: xxxx9921\n'
            'Principal: AED 120,000.00\n'
            'Maturity date: 18.01.2027\n',
      )!;
      expect(a.renewalNotice, isTrue);
      expect(a.kind, DepositAdviceKind.renewed);
    });

    test('a renewal that asks for an instruction is still a reminder', () {
      // Guard: "unless you give an instruction" is no standing one.
      expect(
        _read(
          'Mashreq <alerts@mashreq.com>',
          'Your deposit is maturing soon',
          'Your deposit is maturing soon. It will be renewed unless you give '
              'us a maturity instruction.\n'
              'Deposit No.: xxxx9922\n'
              'Principal: AED 120,000.00\n'
              'Maturity date: 18.01.2027\n',
        ),
        isNull,
      );
    });

    test('a standing instruction line does not make a booking a renewal', () {
      final a = _read(
        'ADCB <alerts@adcb.com>',
        'Deposit placed',
        'Your Fixed Deposit has been opened successfully.\n'
            'Deposit No.: 131400007788\n'
            'Deposit Amount: AED 30,000.00\n'
            'Maturity Date: 05-Jan-2028\n'
            'Maturity instruction: Auto renewal of principal and profit\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
    });

    test('a subject-only maturity payout', () {
      final a = _read(
        'Shriram Finance <fd@shriramfinance.in>',
        'Maturity of deposit XXXX5521: Rs 3,18,440.00 credited to your account',
        'Dear Customer,\nDetails are in your account statement.\n',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.maturityAmountMinor, 31844000);
      expect(a.last4, '5521');
    });

    test('a subject-only booking with a masked number', () {
      final a = _read(
        'Axis Bank <alerts@axisbank.com>',
        'Deposit XXXX7781 of Rs. 80000.00 opened at 7.10% till 4/2/2029',
        '<html><body><p>Your deposit advice is attached.</p></body></html>',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 8000000);
      expect(a.rateBps, 710);
      expect(a.maturesOn, const CalDate(2029, 2, 4));
      expect(a.last4, '7781');
    });
  });

  group('masked number bookings', () {
    test('"deposit XXXX9012 will be booked" is no booking', () {
      // Guard: the masked number rule needs the booking to have happened.
      expect(
        _read(
          'Axis Bank <alerts@axisbank.com>',
          'Your request',
          'Dear Customer, your deposit XXXX9012 of Rs. 60000.00 will be '
              'booked on 10-Jan-2027 once the funds clear.',
        ),
        isNull,
      );
    });
  });

  group('rates, amounts and dates', () {
    test('the effective senior citizen rate over the card rate', () {
      final a = _read(
        'Bank of Baroda <alerts@bankofbaroda.co.in>',
        'Fixed deposit opened',
        'Your fixed deposit has been opened with the senior citizen rate.\n'
            'Deposit No.: XXXX1188\n'
            'Principal: Rs 1,00,000.00\n'
            'Card rate: 6.80%\n'
            'Additional rate for senior citizen: 0.50%\n'
            'Applicable rate of interest: 7.30%\n'
            'Maturity date: 10/1/2028\n',
      )!;
      expect(a.rateBps, 730);
    });

    test('a card rate alone is still the rate', () {
      // Guard: with no effective rate the only rate counts, and an
      // additional rate is never taken for it.
      final a = _read(
        'Bank of Baroda <alerts@bankofbaroda.co.in>',
        'Fixed deposit opened',
        'Your fixed deposit has been opened.\n'
            'Deposit No.: XXXX1189\n'
            'Principal: Rs 1,00,000.00\n'
            'Additional rate for senior citizen: 0.50%\n'
            'Card rate: 6.80%\n'
            'Maturity date: 10/1/2028\n',
      )!;
      expect(a.rateBps, 680);
    });

    test('"amount at maturity" in a sentence is never the principal', () {
      final a = _read(
        'HSBC <noreply@hsbc.ae>',
        'Deposit placed',
        'Your time deposit has been placed. You will receive at maturity '
            'AED 101,250.00 on 03-Apr-2027.\n'
            'Deposit Number: XXXX6610\n'
            'Deposit Amount: AED 100,000.00\n',
      )!;
      expect(a.principalMinor, 10000000);
      expect(a.maturityAmountMinor, 10125000);
    });

    test('two-digit years and unpadded days', () {
      final a = _read(
        'SBI <alerts@sbi.co.in>',
        'Fixed deposit booked',
        'Your fixed deposit has been booked.\n'
            'Deposit No.: 33001122\n'
            'Amount: INR 45,000.00\n'
            'Deposit Date: 5/1/27\n'
            'Maturity Date: 5/1/29\n',
      )!;
      expect(a.startOn, const CalDate(2027, 1, 5));
      expect(a.maturesOn, const CalDate(2029, 1, 5));
    });

    test('a year no advice carries is no date', () {
      // Guard: "Customer since 14/03/1985" is never the start date.
      final a = _read(
        'SBI <alerts@sbi.co.in>',
        'Fixed deposit booked',
        'Your fixed deposit has been booked.\n'
            'Deposit No.: 33001123\n'
            'Amount: INR 45,000.00\n'
            'Deposit Date: 14/03/1885\n'
            'Maturity Date: 5/1/29\n',
      )!;
      expect(a.startOn, isNull);
    });

    test('a closure with a contracted and a penalty rate', () {
      final a = _read(
        'PNB Housing Finance <deposits@pnbhousing.com>',
        'Premature closure of deposit',
        'Your deposit has been closed before maturity as requested.\n'
            '• Deposit No.: 7700441\n'
            '• Principal: Rs 3,00,000.00\n'
            '• Date of deposit: 11/6/2026\n'
            '• Original maturity date: 11/6/2028\n'
            '• Contracted rate: 8.05%\n'
            '• Penalty rate: 1.00%\n'
            '• Amount credited: Rs 3,09,880.00\n',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.rateBps, 805);
      expect(a.startOn, const CalDate(2026, 6, 11));
      expect(a.maturesOn, const CalDate(2028, 6, 11));
    });

    test('a renewal prints the new deposit number', () {
      final a = _read(
        'Kotak Mahindra Bank <alerts@kotak.com>',
        'Deposit renewed',
        'Your deposit has been renewed.\n'
            'Old Deposit No.: XXXX1001\n'
            'Deposit No.: XXXX1002\n'
            'New Deposit No.: XXXX2093\n'
            'Renewed Amount: Rs 2,10,500.00\n'
            'Maturity Date: 9/3/2028\n',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(a.last4, '2093');
    });

    test('a renewal with one number keeps it', () {
      // Guard: with no new number the deposit's own number stays.
      final a = _read(
        'Kotak Mahindra Bank <alerts@kotak.com>',
        'Deposit renewed',
        'Your deposit has been renewed.\n'
            'Deposit No.: XXXX1003\n'
            'Renewed Amount: Rs 2,10,500.00\n'
            'Maturity Date: 9/3/2028\n',
      )!;
      expect(a.last4, '1003');
    });
  });
}
