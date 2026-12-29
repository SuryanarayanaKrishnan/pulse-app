import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/deposit_mail.dart';

/// FD advice classes from the eighth unseen batch (#680), written as fresh
/// variants in new wording (not copies of the batch): "thank you for
/// booking / placing" templates and "your FD with X is open" subjects; text
/// messages that say an FD was "created successfully", sweep-in FDs; a
/// request to break or close a deposit that "has been processed"; openings
/// whose disclaimers talk about early withdrawal (a conditional sentence
/// never decides the kind); Islamic "amount invested" over an expected
/// profit; NRE advices that print the remittance credited; a rate label over
/// a bare number; SBI's "upto" date maturity; deposit numbers written with
/// slashes. Each class has an overreach guard. Synthetic only: made-up
/// names, numbers and amounts.

DepositAdvice? _read(String from, String subject, String body) =>
    detectDepositAdvice(from: from, subject: subject, body: body);

String? _iso(CalDate? d) => d?.toString();

void main() {
  group('"thank you for booking" templates', () {
    test('a placing template with its details below', () {
      final a = _read(
        'Federal Bank <alerts@federalbank.co.in>',
        'Fixed deposit placed',
        'Hello Meera,\n\n'
            'Thanks for placing a Term Deposit with Federal Bank. The details '
            'of your deposit are given below.\n\n'
            'Deposit Account     : 14420100093318\n'
            'Amount              : Rs. 1,75,000.00\n'
            'Interest Rate       : 7.20% p.a.\n'
            'Start Date          : 05-Jan-2027\n'
            'Maturity Date       : 05-Apr-2028\n\n'
            'Regards,\nFederal Bank',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.country, 'IN');
      expect(a.principalMinor, 17500000);
      expect(a.rateBps, 720);
      expect(_iso(a.startOn), '2027-01-05');
      expect(_iso(a.maturesOn), '2028-04-05');
      expect(a.last4, '3318');
    });

    test('a subject that says "your FD ... is open"', () {
      final a = _read(
        'IDFC FIRST Bank <noreply@idfcfirstbank.com>',
        'Your FD with IDFC FIRST Bank is open',
        'Dear Customer,\n\n'
            'Deposit No.   XXXXXXX6120\n'
            'Principal     INR 80,000.00\n'
            'ROI           7.25% p.a.\n'
            'Opened on     09 Jan 2027\n'
            'Matures on    09 Jan 2028\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 8000000);
      expect(a.last4, '6120');
    });

    test('guard: a thank-you newsletter with a rate card is no advice', () {
      expect(
        _read(
          'Federal Bank <offers@federalbank.co.in>',
          'Thank you for banking with us',
          'Thank you for booking your locker with Federal Bank. Did you '
              'know you can book a Fixed Deposit online and earn up to 7.40% '
              'p.a.? Visit our website to know more.',
        ),
        isNull,
      );
    });

    test('guard: "our FD window is open" is no advice', () {
      expect(
        _read(
          'Yes Bank <offers@yesbank.in>',
          'Our special FD window is open',
          'Our special 500 day FD window is open till 31 January. Book now '
              'at 7.75% p.a. from Rs. 10,000.',
        ),
        isNull,
      );
    });
  });

  group('text messages that create an FD', () {
    test('"created successfully" with the FD number after it', () {
      final a = _read(
        'Kotak Mahindra Bank <alerts@kotak.com>',
        'FD alert',
        'Your Fixed Deposit for INR 75,000.00 has been created '
            'successfully. FD No XXXX4411, ROI 7.10% p.a., maturity on '
            '05-Mar-2028. -Kotak',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 7500000);
      expect(a.rateBps, 710);
      expect(_iso(a.maturesOn), '2028-03-05');
      expect(a.last4, '4411');
    });

    test('a sweep-in FD made from the savings account', () {
      final a = _read(
        'HDFC Bank <alerts@hdfcbank.net>',
        'Sweep-in alert',
        'Sweep-in FD XX2211 for Rs 1,20,000.00 created from SB A/c XX9081 '
            'on 03/01/2027 at 6.90% p.a. Maturity: 03/01/2028.',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 12000000);
      expect(a.rateBps, 690);
      expect(_iso(a.startOn), '2027-01-03');
      expect(_iso(a.maturesOn), '2028-01-03');
      expect(a.last4, '2211');
    });

    test('guard: an FD that could not be created is no advice', () {
      expect(
        _read(
          'Kotak Mahindra Bank <alerts@kotak.com>',
          'FD alert',
          'Your request for an FD of Rs. 50,000.00 could not be processed '
              'due to insufficient balance. -Kotak',
        ),
        isNull,
      );
    });

    test('guard: a sweep FD broken for a debit is never an opening', () {
      final a = _read(
        'HDFC Bank <alerts@hdfcbank.net>',
        'Sweep alert',
        'Sweep FD XX2211 of Rs 20,000.00 has been broken prematurely to '
            'meet a debit in SB A/c XX9081 on 15/01/2027.',
      );
      expect(a?.kind, isNot(DepositAdviceKind.opened));
    });
  });

  group('a request to break or close a deposit', () {
    test('"request to break your fixed deposit ... completed"', () {
      final a = _read(
        'Emirates NBD <customercare@emiratesnbd.com>',
        'Deposit update',
        'Dear Customer,\n\n'
            'We have processed your request. The request to break your term '
            'deposit XXXXXX3307 has been completed on 18 January 2027.\n\n'
            'Deposit amount: AED 90,000.00\n'
            'Interest paid: AED 210.40\n'
            'Credited to account: ending 5512\n',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.principalMinor, 9000000);
      expect(a.last4, '3307');
      expect(a.maturesOn, isNull);
    });

    test('a premature closure request that has been processed', () {
      final a = _read(
        'Axis Bank <alerts@axisbank.com>',
        'Premature closure processed',
        'Your request for premature closure of FD XXXX8812 of Rs '
            '2,40,000.00 has been processed on 12 Jan 2027. The proceeds are '
            'credited to your savings account.',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.last4, '8812');
    });

    test('guard: a closure on maturity is a matured deposit', () {
      final a = _read(
        'Bajaj Finance <fd@bajajfinserv.in>',
        'Deposit closure',
        'The closure of your fixed deposit XXXX2290 on maturity has been '
            'completed on 10 January 2027. The maturity amount of Rs '
            '1,12,400.00 has been credited to your bank account.',
      );
      expect(a?.kind, isNot(DepositAdviceKind.closed));
    });

    test('guard: a request only received is never a closure', () {
      final a = _read(
        'Emirates NBD <customercare@emiratesnbd.com>',
        'Request received',
        'Your request to break your fixed deposit XXXXXX3307 has been '
            'received and will be processed within two working days.',
      );
      expect(a?.kind, isNot(DepositAdviceKind.closed));
    });
  });

  group('conditional sentences never decide the kind', () {
    test('an opening whose small print talks about early withdrawal', () {
      final a = _read(
        'RAKBANK <noreply@rakbank.ae>',
        'Your deposit has been placed',
        'Dear Customer,\n\n'
            'Your Fixed Deposit has been placed as below.\n\n'
            'Deposit number: XXXXXX4471\n'
            'Deposit amount: AED 65,000.00\n'
            'Interest rate: 3.95% p.a.\n'
            'Value date: 02 February 2027\n'
            'Maturity date: 02 August 2027\n\n'
            'Should the deposit be withdrawn before maturity, a lower rate '
            'will apply. Premature closure is subject to the terms of the '
            'bank. In case of early withdrawal no interest is paid for the '
            'first 7 days. Illustration: a deposit closed before its due '
            'date may earn less.',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 6500000);
      expect(a.rateBps, 395);
    });

    test('a co-operative bank receipt with "premature payment" rules', () {
      final a = _read(
        'Example Co-operative Bank <branch@examplecoop.in>',
        'TD Advice',
        'TERM DEPOSIT RECEIPT\n\n'
            'Received the sum of Rs. 60,000.00 for a fixed period.\n\n'
            'Receipt No.     : 214/TDR/30551\n'
            'Deposit Date    : 03.01.2027\n'
            'Rate            : 7.00% p.a.\n'
            'Due Date        : 03.07.2028\n\n'
            'Premature payment is subject to the rules of the bank and may '
            'result in reduced interest.',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.last4, '0551');
      expect(_iso(a.maturesOn), '2028-07-03');
    });

    test('guard: a real closure keeps its kind beside the disclaimer', () {
      final a = _read(
        'Mashreq <customercare@mashreq.com>',
        'Deposit closed',
        'Your fixed deposit XXXXXX9025 of AED 40,000.00 has been closed '
            'before maturity on 20-Jan-2027 as per your request. Premature '
            'closure is subject to a penalty as per the schedule of charges.',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
    });

    test('guard: a deposit named only in small print makes no advice', () {
      expect(
        _read(
          'Canara Bank <alerts@canarabank.com>',
          'Your NRE account is open',
          'Your NRE savings account XXXXXX7731 has been opened. Your debit '
              'card will reach you soon. Premature withdrawal of a fixed '
              'deposit is subject to a penalty as per the rules of the bank.',
        ),
        isNull,
      );
    });
  });

  group('Islamic deposits: the amount invested', () {
    test('"Investment amount" is the principal, the profit never is', () {
      final a = _read(
        'Dubai Islamic Bank <deposits@dib.ae>',
        'Investment deposit confirmation',
        'We are pleased to confirm your Mudaraba Term Deposit.\n\n'
            'Deposit no: TD5512093381\n'
            'Investment amount: AED 60,000.00\n'
            'Investment date: 11 January 2027\n'
            'Maturity date: 11 July 2027\n'
            'Anticipated profit rate: 3.10% per annum\n'
            'Anticipated profit on maturity: AED 924.66\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 6000000);
      expect(a.maturityAmountMinor, isNull);
      expect(a.rateBps, 310);
    });

    test('guard: interest alone beside the principal is no maturity '
        'amount, whichever is read first', () {
      final a = _read(
        'ADCB <donotreply@adcb.com>',
        'Your deposit has been placed',
        'Thank you for opening a Fixed Deposit with ADCB.\n'
            'Deposit account number: TD4412098871\n'
            'Deposit amount: AED 20,000\n'
            'Interest rate: 3.60% p.a.\n'
            'Value date: 1 March 2027\n'
            'Maturity date: 1 June 2027\n'
            'Interest at maturity: AED 181.48\n',
      )!;
      expect(a.principalMinor, 2000000);
      expect(a.maturityAmountMinor, isNull);
    });

    test('guard: an Islamic maturity keeps the total paid', () {
      final a = _read(
        'Emirates Islamic <deposits@emiratesislamic.ae>',
        'Deposit matured',
        'Your Wakala deposit TD8800123456 has matured on 05-Jan-2027.\n'
            'Amount invested: AED 50,000.00\n'
            'Profit paid: AED 640.00\n'
            'Total credited: AED 50,640.00\n',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.principalMinor, 5000000);
      expect(a.maturityAmountMinor, 5064000);
    });
  });

  group('NRE: the remittance credited is no maturity amount', () {
    test('the maturity value after a credited line', () {
      final a = _read(
        'ICICI Bank <nri@icicibank.com>',
        'NRE FD booked',
        'Your remittance was received and an NRE Fixed Deposit has been '
            'booked as instructed.\n'
            'Remitted: USD 4,000.00\n'
            'Amount credited (INR): INR 3,33,200.00\n'
            'Deposit No.: XXXXXX0917\n'
            'Principal: INR 3,33,200\n'
            'Rate: 6.60%\n'
            'Start date: 08-01-2027\n'
            'Maturity date: 08-01-2029\n'
            'Maturity value: INR 3,79,040.10\n',
      )!;
      expect(a.principalMinor, 33320000);
      expect(a.maturityAmountMinor, 37904010);
    });

    test('guard: no maturity line leaves the maturity amount empty', () {
      final a = _read(
        'ICICI Bank <nri@icicibank.com>',
        'NRE FD booked',
        'An NRE Fixed Deposit has been booked from your remittance.\n'
            'Amount credited: INR 2,50,000.00\n'
            'Deposit No.: XXXXXX0918\n'
            'Rate: 6.60%\n'
            'Maturity date: 08-01-2028\n',
      )!;
      expect(a.principalMinor, 25000000);
      expect(a.maturityAmountMinor, isNull);
    });

    test('guard: a payout deposit may mature at its principal', () {
      final a = _read(
        'Canara Bank <alerts@canarabank.com>',
        'Fixed deposit opened',
        'Your Fixed Deposit has been opened successfully.\n'
            'Deposit No: XXXX5531\n'
            'Principal: Rs. 1,00,000.00\n'
            'Rate of Interest: 7.00% p.a.\n'
            'Interest payout: Quarterly\n'
            'Maturity Date: 10-01-2028\n'
            'Maturity Value: Rs. 1,00,000.00\n',
      )!;
      expect(a.maturityAmountMinor, 10000000);
    });
  });

  group('a rate label over a bare number', () {
    test('"Rate of Interest (p.a.): 7.05" and "ROI - 6.6"', () {
      final a = _read(
        'Punjab National Bank <alerts@pnb.co.in>',
        'Term Deposit opened',
        'Term Deposit opened through Internet Banking.\n'
            'TD Account Number: 0712000100448831\n'
            'Amount: Rs. 3,00,000.00\n'
            'Rate of Interest (p.a.): 7.05\n'
            'Opening Date: 04/01/2027\n'
            'Maturity Date: 04/01/2029\n',
      )!;
      expect(a.rateBps, 705);
      final b = _read(
        'Canara Bank <alerts@canarabank.com>',
        'Deposit opened',
        'Your FD has been opened successfully.\n'
            'FD No: XXXX7710\nAmount: Rs. 90,000\nROI - 6.6\n'
            'Maturity Date: 01-02-2028\n',
      )!;
      expect(b.rateBps, 660);
    });

    test('"Current rate of interest on the deposit" in a notice', () {
      final a = _read(
        'Equitas Small Finance Bank <noreply@equitasbank.com>',
        'Your FD is maturing soon',
        'Your Fixed Deposit No. XXXXXX8803 for Rs.1,50,000 will mature on '
            '30th January 2027. As per your maturity instruction, the '
            'deposit will be renewed automatically for the same period. '
            'Current rate of interest on the deposit: 8.05%.',
      )!;
      expect(a.renewalNotice, isTrue);
      expect(a.rateBps, 805);
    });

    test('guard: an exchange rate or a figure over 20 is no rate', () {
      final a = _read(
        'SBI <nri.alerts@sbi.co.in>',
        'NRE FD booked',
        'A Fixed Deposit has been booked in your NRE account.\n'
            'Exchange rate: 24.30\n'
            'Deposit No.: XXXXXXX4410\n'
            'Principal: INR 2,43,000\n'
            'Rate: 24\n'
            'Maturity date: 21-12-2028\n',
      )!;
      expect(a.rateBps, isNull);
    });
  });

  group('SBI "upto <date>" maturity', () {
    test('a renewal text with "@ rate upto date"', () {
      final a = _read(
        'SBI <sbialerts@sbi.co.in>',
        'Deposit renewed',
        'Your TDR A/c No. XXXXXXX3390 has been renewed on 07/01/2027 for '
            'Rs.2,12,500.00 @ 6.80% upto 14/08/2028. -SBI',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(_iso(a.startOn), '2027-01-07');
      expect(_iso(a.maturesOn), '2028-08-14');
      expect(a.rateBps, 680);
    });

    test('guard: "up to" before an amount or a tenure is no date', () {
      final a = _read(
        'SBI <sbialerts@sbi.co.in>',
        'Deposit renewed',
        'Your TDR A/c No. XXXXXXX3391 has been renewed on 07/01/2027 for '
            'Rs.1,00,000.00 @ 6.80% for upto 3 years. Deposits are insured '
            'up to Rs. 5 lakh.',
      )!;
      expect(a.maturesOn, isNull);
    });
  });

  group('deposit numbers written with slashes', () {
    test('branch / product / serial and branch-product-serial', () {
      final a = _read(
        'Example Co-operative Bank <branch@examplecoop.in>',
        'FD Advice',
        'Your fixed deposit has been opened.\n'
            'A/c No. : 112/FDR/45120\n'
            'Amount  : Rs. 50,000.00\n'
            'Due Date: 11.01.2028\n',
      )!;
      expect(a.last4, '5120');
      final b = _read(
        'Example Co-operative Bank <branch@examplecoop.in>',
        'FD Advice',
        'Your fixed deposit has been opened.\n'
            'Deposit No: 0451-TD-778812\n'
            'Amount: Rs. 50,000.00\n'
            'Due Date: 11.01.2028\n',
      )!;
      expect(b.last4, '8812');
    });

    test('guard: a date or an amount with a slash is no number', () {
      final a = _read(
        'Example Co-operative Bank <branch@examplecoop.in>',
        'FD Advice',
        'Your fixed deposit has been opened.\n'
            'Deposit No: XXXX6604\n'
            'Amount: Rs. 25,000/-\n'
            'Deposit Date: 12/01/2027\n'
            'Due Date: 12/01/2028\n',
      )!;
      expect(a.last4, '6604');
      expect(a.principalMinor, 2500000);
    });
  });
}
