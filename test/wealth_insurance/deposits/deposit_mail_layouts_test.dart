// Fixed deposit advice reader (#625, #628): layouts and wordings beyond the
// accuracy corpora. Every mail here is synthetic: made-up names, numbers and
// a brand-neutral "Example" wherever the bank does not matter.
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/deposit_banks.dart';
import 'package:pulse/core/engine/deposit_mail.dart';
import 'package:pulse/core/engine/mail_wealth.dart';

DepositAdvice? _read(String from, String subject, String body) =>
    detectDepositAdvice(from: from, subject: subject, body: body);

void main() {
  group('SBI style one-line advice (#628)', () {
    test('opened / rolled over with a full number and no dates', () {
      final a = _read(
        'SBI <donotreply.sbialerts@alerts.sbi.bank.in>',
        'Fixed Deposit Advice',
        'Dear Customer,\r\n'
            'A fixed deposit is successfully opened /rolled over with Account '
            'Number 31234567890 for 2,750.00 USD at SAMPLE BRANCH, KOCHI .\r\n'
            'Fixed Deposit Advice is attached as password protected PDF file '
            'for your information and record.\r\n'
            'THIS IS A SYSTEM GENERATED EMAIL. PLEASE DO NOT RESPOND.',
      );
      expect(a, isNotNull);
      expect(a!.kind, DepositAdviceKind.opened);
      expect(a.openedOrRenewed, isTrue);
      expect(a.bank, 'State Bank of India');
      expect(a.country, 'IN');
      expect(a.currency, 'USD');
      expect(a.principalMinor, 275000);
      // Only the last four digits are kept, never the full number.
      expect(a.last4, '7890');
      expect(a.rateBps, isNull);
      expect(a.startOn, isNull);
      expect(a.maturityDate, isNull);
    });

    test('INR amount before the currency word, old domain', () {
      final a = _read(
        'alerts@sbi.co.in',
        'Term Deposit Advice',
        'Dear Customer, Your Term Deposit is opened / rolled over with A/c '
            'Number 40987654321 for INR 1,25,000.00 at SAMPLE BRANCH.',
      );
      expect(a, isNotNull);
      expect(a!.openedOrRenewed, isTrue);
      expect(a.principalMinor, 12500000);
      expect(a.currency, 'INR');
      expect(a.last4, '4321');
    });

    test('becomes a prefilled suggestion that is not complete', () {
      final a = _read(
        'alerts@sbi.bank.in',
        'Fixed Deposit Advice',
        'A fixed deposit is successfully opened /rolled over with Account '
            'Number 31234567890 for 2,750.00 USD at SAMPLE BRANCH.',
      )!;
      final received = CalDate(2026, 12, 10);
      final action = planDepositAdvice(
        a,
        const [],
        const {},
        received: received,
      );
      expect(action, isA<DepositSuggestion>());
      final s = action as DepositSuggestion;
      expect(s.complete, isFalse);
      expect(s.currency, 'USD');
      expect(s.meta.principalMinor, 275000);
      expect(s.meta.bank, 'State Bank of India');
      expect(s.matchKey, 'state bank of india|7890');
    });

    test('a plain booking is not marked opened or renewed', () {
      final a = _read(
        'alerts@hdfc.bank.in',
        'Fixed Deposit booked',
        'Your Fixed Deposit XXXXXXXX4521 for Rs 50,000 has been booked on '
            '03-Dec-2026 at 7.1% p.a. It will mature on 03-Dec-2027.',
      )!;
      expect(a.openedOrRenewed, isFalse);
      expect(a.country, 'IN');
    });
  });

  group('bank registry', () {
    test('new Indian .bank.in senders and Mashreq Neo are known', () {
      expect(
        depositBankForDomain('alerts.sbi.bank.in')?.name,
        'State Bank of India',
      );
      expect(depositBankForDomain('hdfc.bank.in')?.name, 'HDFC Bank');
      expect(depositBankForDomain('canarabank.bank.in')?.name, 'Canara Bank');
      expect(depositBankForDomain('pnb.bank.in')?.name, 'Punjab National Bank');
      expect(depositBankForDomain('mashreqneo.com')?.name, 'Mashreq');
      expect(depositBankForDomain('mail.hsbc.ae')?.name, 'HSBC UAE');
      expect(depositBankForDomain('nbf.ae')?.country, 'AE');
      expect(depositBankForDomain('wio.io')?.country, 'AE');
      expect(depositBankForDomain('sib.ae')?.name, 'Sharjah Islamic Bank');
      expect(
        depositBankForDomain('southindianbank.com')?.name,
        'South Indian Bank',
      );
      expect(depositBankForDomain('example.com'), isNull);
    });

    test('an unlisted .bank.in sender is still an Indian bank', () {
      expect(countryForDomain('alerts.newbank.bank.in'), 'IN');
      expect(countryForDomain('mail.unknownbank.ae'), 'AE');
      expect(countryForDomain('example.com'), '');
      final a = _read(
        'Sample Cooperative Bank <alerts@samplecoop.bank.in>',
        'Fixed Deposit opened',
        'Your Fixed Deposit XXXXXX7310 of Rs. 75,000 has been opened on '
            '01/12/2026 at 7.40% p.a. for 12 months.',
      )!;
      expect(a.country, 'IN');
      expect(a.bank, 'Sample Cooperative Bank');
    });
  });

  group('layouts', () {
    test('header row of labels with the values in the next row', () {
      final a = _read(
        'deposits@nbf.ae',
        'Fixed Deposit booking advice',
        'Dear Customer,\nYour fixed deposit has been booked.\n'
            'Deposit No\tAmount\tRate\tValue Date\tMaturity Date\n'
            'XXXXXX8812\tAED 120,000.00\t4.10%\t02/12/2026\t02/06/2027\n'
            'Regards,\nNBF',
      )!;
      expect(a.bank, 'National Bank of Fujairah');
      expect(a.last4, '8812');
      expect(a.principalMinor, 12000000);
      expect(a.rateBps, 410);
      expect(a.startOn, CalDate(2026, 12, 2));
      expect(a.maturesOn, CalDate(2027, 6, 2));
    });

    test('HTML table with the funding account before the deposit number', () {
      final a = _read(
        'noreply@ajmanbank.ae',
        'Term deposit confirmation',
        '<html><body><p>Your term deposit has been placed.</p><table>'
            '<tr><th>Debit Account</th><th>XXXXXX1111</th></tr>'
            '<tr><td>Term Deposit Number</td><td>TD-0099-2468</td></tr>'
            '<tr><td>Deposit Amount (AED)</td><td>45,500.00</td></tr>'
            '<tr><td>Profit Rate</td><td>3.95% p.a.</td></tr>'
            '<tr><td>Start Date</td><td>Mon, 7 Dec 2026</td></tr>'
            '<tr><td>Tenor</td><td>6 Months</td></tr>'
            '</table></body></html>',
      )!;
      expect(a.last4, '2468');
      expect(a.principalMinor, 4550000);
      expect(a.currency, 'AED');
      expect(a.rateBps, 395);
      expect(a.startOn, CalDate(2026, 12, 7));
      expect(a.maturityDate, CalDate(2027, 6, 7));
    });

    test('dashed list with a value that holds a dash', () {
      final a = _read(
        'alerts@cbd.ae',
        'Deposit advice',
        'Please find below the details of your new deposit.\n'
            '- Deposit Number - 0011-223344-556\n'
            '- Amount - AED 60,000.00\n'
            '- Rate of Interest - 3.70% p.a.\n'
            '- Value Date - 14-12-2026\n'
            '- Maturity Date - 14-12-2027\n'
            '- Maturity Instruction - No - credit to account',
      )!;
      expect(a.last4, '4556');
      expect(a.maturesOn, CalDate(2027, 12, 14));
      expect(a.autoRenew, isFalse);
    });

    test('labels inside one sentence', () {
      final a = _read(
        'alerts@alerts.examplebank.bank.in',
        'Fixed Deposit Advice',
        'Dear Customer, Your Fixed Deposit has been successfully opened. '
            'Deposit Number: XXXXXXX5678. Deposit Amount: INR 2,00,000.00. '
            'Rate of interest: 6.85% p.a. Maturity Date: 15/04/2029.',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.country, 'IN');
      expect(a.last4, '5678');
      expect(a.principalMinor, 20000000);
      expect(a.rateBps, 685);
      expect(a.maturesOn, CalDate(2029, 4, 15));
    });
  });

  group('kinds', () {
    test('renewal in prose with the previous amount mentioned', () {
      final a = _read(
        'alerts@icici.bank.in',
        'FD renewed',
        'Your FD ending 3141 has been renewed automatically for Rs 1,05,250 '
            'with effect from 20/12/2026 at 6.9% p.a. till 20/12/2027. '
            'Previous deposit amount: Rs 1,00,000.',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(a.principalMinor, 10525000);
      expect(a.startOn, CalDate(2026, 12, 20));
      expect(a.maturesOn, CalDate(2027, 12, 20));
      expect(a.rateBps, 690);
    });

    test('matured: the day it reached maturity is its maturity date', () {
      final a = _read(
        'notifications@wio.io',
        'Your fixed deposit has matured',
        'Your Fixed Deposit ****6006 reached maturity on Tue, 1 Dec 2026.\n'
            'Principal: AED 30,000.00\n'
            'Profit: AED 615.00\n'
            'Total amount credited: AED 30,615.00',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.maturesOn, CalDate(2026, 12, 1));
      expect(a.maturityAmountMinor, 3061500);
      expect(a.last4, '6006');
    });

    test('early closure with the net amount and no deposit number', () {
      final a = _read(
        'care@southindianbank.com',
        'Premature closure of Fixed Deposit',
        'Your request for premature closure of your fixed deposit has been '
            'processed. A penalty of 0.5% was applied.\n'
            'Deposit Amount: Rs. 80,000\n'
            'Net Amount Paid: Rs. 81,120.40\n'
            'Date of Closure: 18/11/2026',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.principalMinor, 8000000);
      expect(a.maturityAmountMinor, 8112040);
      expect(a.rateBps, isNull, reason: 'a penalty is not the rate');
      expect(a.last4, isNull);
    });

    test('a forwarded advice is read from the forwarded sender', () {
      final a = _read(
        'Sample Person <sample.person@example.com>',
        'Fwd: Fixed Deposit booked',
        'fyi\n\n---------- Forwarded message ---------\n'
            'From: Union Bank of India <alerts@unionbankofindia.bank.in>\n'
            'Date: Tue, 1 Dec 2026 at 10:00\n'
            'Subject: Fixed Deposit booked\n'
            'To: sample.person@example.com\n\n'
            'Your Fixed Deposit no. XXXXXX9090 for Rs. 3,00,000.00 has been '
            'booked on 01-12-2026 for 2 years at 6.75% p.a.',
      )!;
      expect(a.bank, 'Union Bank of India');
      expect(a.country, 'IN');
      expect(a.maturityDate, CalDate(2028, 12, 1));
    });

    test('"Expected maturity amount" is the maturity figure', () {
      final a = _read(
        'alerts@yesbank.in',
        'Fixed Deposit opened',
        'Your Fixed Deposit has been opened.\n'
            'FD Number: XXXXXXX2020\n'
            'Principal Amount: Rs. 5,00,000/-\n'
            'Expected maturity amount: Rs. 5,38,900.00\n'
            'Date of Opening: 05/12/2026\n'
            'Tenure: 1 Year',
      )!;
      expect(a.principalMinor, 50000000);
      expect(a.maturityAmountMinor, 53890000);
      expect(a.maturityDate, CalDate(2027, 12, 5));
    });
  });

  group('not an advice', () {
    test('a recurring deposit booking', () {
      expect(
        _read(
          'alerts@idbibank.co.in',
          'Recurring Deposit opened',
          'Your Recurring Deposit XXXXXX1212 has been opened. Monthly '
              'instalment: Rs. 2,000. Rate: 6.5% p.a. Maturity date: 01/12/2028.',
        ),
        isNull,
      );
    });

    test('a maturity reminder that offers renewal', () {
      expect(
        _read(
          'alerts@canarabank.bank.in',
          'Your deposit',
          'Your Fixed Deposit XXXXXX3434 of Rs 1,00,000 will mature on '
              '05/01/2027. Renew now at 7.2% p.a.',
        ),
        isNull,
      );
    });

    test('a cash deposit at a machine', () {
      expect(
        _read(
          'alerts@iob.in',
          'Cash deposit',
          'Cash deposit of Rs 12,000 into account XXXXXX5656 on 02/12/2026 '
              'was successful.',
        ),
        isNull,
      );
    });

    test('an insurance renewal notice', () {
      expect(
        _read(
          'service@example-insurer.ae',
          'Policy renewal due',
          'Policy No: POL12345678\nRenewal premium: AED 2,100.00\n'
              'Due date: 10-Jan-2027\nMaturity benefit: AED 40,000.00',
        ),
        isNull,
      );
    });
  });
}
