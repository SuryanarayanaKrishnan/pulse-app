import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/deposit_mail.dart';

/// FD advice classes from the eleventh unseen batch (#715), written as fresh
/// variants in new wording (not copies of the batch): the start date of a
/// forwarded advice "opened for Rs. 3,20,000.00 on `<date>`" (the dot of
/// "Rs." is no sentence end) and of a sentence split over two paragraphs;
/// "Rollover date", "Rolled over on", "Date of rollover", "Effective from"
/// as a renewal's start; an Islamic maturity "Total amount (investment +
/// actual profit)"; the bank of an Indian SMS from its signature ("-PNB",
/// "- Team HDFC Bank", "Regards, Team ... Bank") or its registered header
/// ("JD-PNBSMS", "AX-ICICIB-S"), never the raw header; and digits inside an
/// alphanumeric reference ("DH3907909") are never money. Each class has an
/// overreach guard. Synthetic only: made-up names, numbers and amounts.

DepositAdvice? _read(String from, String subject, String body) =>
    detectDepositAdvice(from: from, subject: subject, body: body);

String? _iso(CalDate? d) => d?.toString();

void main() {
  group('start date: "opened for Rs. ... on <date>"', () {
    test('a forwarded advice hard wrapped before "on <date>"', () {
      final a = _read(
        'Arjun Rao <arjunrao.sample@gmail.com>',
        'Fwd: FD booked',
        'Please note this one.\n\n'
            '---------- Forwarded message ---------\n'
            'From: ICICI Bank <alerts@icicibank.com>\n'
            'Subject: Fixed Deposit booked\n\n'
            'Dear Customer, your Fixed Deposit XXXXXX4417 has been booked '
            'for Rs. 1,75,000.00\n'
            'on 04/01/2027 at 7.10% p.a. Maturity date: 04/01/2028.\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.bank, 'ICICI Bank');
      expect(a.principalMinor, 17500000);
      expect(a.rateBps, 710);
      expect(_iso(a.startOn), '2027-01-04');
      expect(_iso(a.maturesOn), '2028-01-04');
      expect(a.last4, '4417');
    });

    test('"opened for INR. 80,000 on <date>"', () {
      final a = _read(
        'Kotak Mahindra Bank <fd@kotak.com>',
        'FD opened',
        'Your FD no. XXXX2290 was opened for INR. 80,000 on 06-01-2027 for '
            '400 days. Maturity date: 10-02-2028.\n',
      )!;
      expect(a.principalMinor, 8000000);
      expect(_iso(a.startOn), '2027-01-06');
      expect(_iso(a.maturesOn), '2028-02-10');
    });

    test('a sentence split over two paragraphs', () {
      final a = _read(
        'Reshma Sample <reshma.sample@yahoo.co.in>',
        'Fwd: Fixed Deposit opened',
        '<html><body><p>Made this today.</p>'
            '<p>Dear Customer, your fixed deposit no. XXXXXXXX3316 has been '
            'opened for Rs. 2,10,000.00</p>'
            '<p>on 07/01/2027 at 7.40% for 1 year. Maturity date: '
            '07/01/2028.</p><p>HDFC Bank</p></body></html>',
      )!;
      expect(a.bank, 'HDFC Bank');
      expect(a.principalMinor, 21000000);
      expect(_iso(a.startOn), '2027-01-07');
      expect(_iso(a.maturesOn), '2028-01-07');
    });

    test('guard: "for Rs. 2,50,000.00. On maturity ..." gives no start', () {
      final a = _read(
        'Axis Bank <alerts@axisbank.com>',
        'FD opened',
        'Your FD XX6612 has been created for Rs. 2,50,000.00. On maturity the '
            'amount will be credited to your savings account. Maturity date: '
            '15-01-2028.\n',
      )!;
      expect(a.principalMinor, 25000000);
      expect(a.startOn, isNull);
      expect(_iso(a.maturesOn), '2028-01-15');
    });
  });

  group('a rollover\'s start: "Rollover date", "Effective from"', () {
    test('"Rolled over on" in a rollover advice', () {
      final a = _read(
        'Mashreq <noreply@mashreq.com>',
        'Deposit rolled over',
        'Dear Customer,\n\nYour fixed deposit has been rolled over\n\n'
            'Deposit number: XXXXXX5521\n'
            'Rolled over amount: AED 120,450.00\n'
            'New rate: 3.90% p.a.\n'
            'Rolled over on: 03-Jan-2027\n'
            'New maturity date: 03-Jul-2027\n',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(a.principalMinor, 12045000);
      expect(a.rateBps, 390);
      expect(_iso(a.startOn), '2027-01-03');
      expect(_iso(a.maturesOn), '2027-07-03');
      expect(a.last4, '5521');
    });

    test('"Date of rollover: 2nd January 2027"', () {
      final a = _read(
        'ADCB <noreply@adcb.com>',
        'Deposit renewed',
        'Dear Customer,\n\nYour deposit XXXX8812 has been renewed.\n\n'
            'Renewed amount: AED 75,300.00\n'
            'Profit rate: 3.25%\n'
            'Date of rollover: 2nd January 2027\n'
            'Maturity date: 02-Apr-2027\n',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(_iso(a.startOn), '2027-01-02');
      expect(_iso(a.maturesOn), '2027-04-02');
    });

    test('"Effective from" in an aligned table, "Effective on" with colons', () {
      final a = _read(
        'HDFC Bank <alerts@hdfcbank.net>',
        'FD Renewal Advice',
        'Dear Customer,\n\nYour fixed deposit ending 7719 has been renewed:\n\n'
            '  Principal           Rs. 3,12,400.00\n'
            '  Rate of interest    7.00% p.a.\n'
            '  Effective from      07 Jan 2027\n'
            '  Maturity date       07 Jan 2028\n',
      )!;
      expect(a.principalMinor, 31240000);
      expect(a.rateBps, 700);
      expect(_iso(a.startOn), '2027-01-07');
      expect(_iso(a.maturesOn), '2028-01-07');
      final b = _read(
        'HDFC Bank <alerts@hdfcbank.net>',
        'FD Renewal Advice',
        'Dear Customer,\n\nYour fixed deposit ending 7719 has been renewed:\n\n'
            'Principal: Rs. 3,12,400.00\n'
            'Rate of interest: 7.00% p.a.\n'
            'Effective on: 07-01-2027\n'
            'Maturity date: 07-01-2028\n',
      )!;
      expect(_iso(b.startOn), '2027-01-07');
    });

    test(
      'guard: a notice\'s "Rollover date" is not the running term\'s start',
      () {
        final a = _read(
          'Emirates NBD <noreply@emiratesnbd.com>',
          'Your deposit is maturing soon',
          'Dear Customer,\n\nYour fixed deposit XXXX4410 will mature soon and '
              'will be rolled over automatically.\n\n'
              'Deposit amount: AED 90,000.00\n'
              'Maturity date: 15-Jan-2027\n'
              'Rollover date: 15-Jan-2027\n',
        )!;
        expect(a.renewalNotice, isTrue);
        expect(a.startOn, isNull);
        expect(_iso(a.maturesOn), '2027-01-15');
      },
    );

    test('guard: "Effective from" over no date gives no start', () {
      final a = _read(
        'HDFC Bank <alerts@hdfcbank.net>',
        'FD Renewal Advice',
        'Dear Customer,\n\nYour fixed deposit ending 7719 has been renewed:\n\n'
            'Principal: Rs. 3,12,400.00\n'
            'Rate of interest: 7.00% p.a.\n'
            'Effective from: next business day\n'
            'Maturity date: 07-01-2028\n',
      )!;
      expect(a.startOn, isNull);
      expect(_iso(a.maturesOn), '2028-01-07');
    });
  });

  group('Islamic maturity "Total amount (investment + actual profit)"', () {
    test('"Total (investment + actual profit)"', () {
      final a = _read(
        'Dubai Islamic Bank <noreply@dib.ae>',
        'Deposit matured',
        'Dear Customer,\n\nYour Mudaraba term deposit XXXX3350 has matured.\n\n'
            'Investment amount: AED 150,000.00\n'
            'Actual profit: AED 2,812.50\n'
            'Total (investment + actual profit): AED 152,812.50\n'
            'Maturity date: 05-Jan-2027\n',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.principalMinor, 15000000);
      expect(a.maturityAmountMinor, 15281250);
      expect(_iso(a.maturesOn), '2027-01-05');
    });

    test('"Total amount (principal + profit)" and an opening\'s expected total', () {
      final a = _read(
        'ADIB <noreply@adib.ae>',
        'Investment deposit matured',
        'Dear Customer,\n\nYour Wakala deposit XXXX7720 has matured.\n\n'
            'Principal: AED 60,000.00\n'
            'Profit: AED 1,050.00\n'
            'Total amount (principal + profit): AED 61,050.00\n'
            'Maturity date: 06-Jan-2027\n',
      )!;
      expect(a.principalMinor, 6000000);
      expect(a.maturityAmountMinor, 6105000);
      final b = _read(
        'Emirates Islamic <noreply@emiratesislamic.ae>',
        'Mudaraba deposit opened',
        'Dear Customer,\n\nYour Mudaraba deposit XXXX1180 has been opened.\n\n'
            'Investment amount: AED 100,000.00\n'
            'Expected profit rate: 3.40%\n'
            'Total amount (investment + expected profit): AED 101,700.00\n'
            'Start date: 07-Jan-2027\n'
            'Maturity date: 07-Jul-2027\n',
      )!;
      expect(b.kind, DepositAdviceKind.opened);
      expect(b.principalMinor, 10000000);
      expect(b.maturityAmountMinor, 10170000);
    });

    test(
      'guard: a bare "Total amount" or "Total profit" is no maturity amount',
      () {
        final a = _read(
          'Emirates Islamic <noreply@emiratesislamic.ae>',
          'Fixed deposit opened',
          'Dear Customer,\n\nYour fixed deposit XXXX1180 has been opened.\n\n'
              'Deposit amount: AED 100,000.00\n'
              'Total amount: AED 100,000.00\n'
              'Start date: 07-Jan-2027\n'
              'Maturity date: 07-Jul-2027\n',
        )!;
        expect(a.principalMinor, 10000000);
        expect(a.maturityAmountMinor, isNull);
        final b = _read(
          'Emirates Islamic <noreply@emiratesislamic.ae>',
          'Deposit matured',
          'Dear Customer,\n\nYour Mudaraba deposit XXXX5646 has matured.\n\n'
              'Investment amount: AED 205,000.00\n'
              'Total profit (investment period): AED 3,538.36\n'
              'Maturity date: 16-Dec-2026\n',
        )!;
        expect(b.principalMinor, 20500000);
        expect(b.maturityAmountMinor, isNull);
      },
    );
  });

  group('the bank of an Indian SMS', () {
    test('a known header: "VK-HDFCBK", "AX-ICICIB-S", "JD-PNBSMS"', () {
      final a = _read(
        'AX-ICICIB-S',
        '',
        'FD XX9012 for INR 50,000.00 booked on 04-01-2027, maturity '
            '04-01-2028.\n',
      )!;
      expect(a.bank, 'ICICI Bank');
      expect(a.country, 'IN');
      expect(a.principalMinor, 5000000);
      expect(_iso(a.startOn), '2027-01-04');
      final b = _read(
        'JD-PNBSMS',
        '',
        'Your Term Deposit A/c XX5510 for Rs.75,000.00 opened on 05/01/2027, '
            'ROI 7.25%, maturity 05/01/2028. Not you? call 1800-180-2222\n',
      )!;
      expect(b.bank, 'Punjab National Bank');
      expect(b.rateBps, 725);
    });

    test(
      'the signature: "-SBI", "- Team HDFC Bank", "Regards, Team ... Bank"',
      () {
        final a = _read(
          'BZ-XYZBNK',
          '',
          'Your Term Deposit A/c XX5510 for Rs.75,000.00 opened on 05/01/2027, '
              'ROI 7.25%, maturity 05/01/2028. -SBI\n',
        )!;
        expect(a.bank, 'State Bank of India');
        expect(a.country, 'IN');
        final b = _read(
          'VM-QWERTY',
          '',
          'FD XX4471 of Rs.1,00,000.00 opened on 05-01-2027 @7.00%, maturity '
              '05-01-2028. - Team HDFC Bank\n',
        )!;
        expect(b.bank, 'HDFC Bank');
        final c = _read(
          'VM-UNKWNB',
          '',
          'FD A/c XX3301 for Rs.40,000.00 opened on 05/01/2027, ROI 7.0%, '
              'maturity 05/01/2028. Regards, Team Saraswat Bank\n',
        )!;
        expect(c.bank, 'Saraswat Co-operative Bank');
      },
    );

    test('a premature closure signed "-SBI" after a helpline', () {
      final a = _read(
        'JM-QWERTB',
        '',
        'FD A/c XX7101 closed prematurely via NetBanking on 05-01-2027. '
            'Rs.2,10,400.00 credited to A/c XX0306. Not you? Call 1800111222 '
            '-SBI\n',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.bank, 'State Bank of India');
      expect(a.last4, '7101');
    });

    test(
      'guard: an unknown header and no signature: no bank, never the code',
      () {
        final a = _read(
          'JD-ABCDEF',
          '',
          'Your Term Deposit A/c XX5510 for Rs.75,000.00 opened on 05/01/2027, '
              'ROI 7.25%, maturity 05/01/2028. Call 1800-425-1234\n',
        )!;
        expect(a.bank, '');
        expect(a.country, 'IN');
        expect(a.principalMinor, 7500000);
      },
    );

    test('guard: a dash inside a sentence or a number is no signature', () {
      final a = _read(
        'JD-ABCDEF',
        '',
        'Your Term Deposit A/c XX5510 for Rs.75,000.00 opened on 05/01/2027, '
            'ROI 7.25%, maturity 05/01/2028. Helpline 1800-11-2211 - Customer '
            'Care\n',
      )!;
      expect(a.bank, '');
      expect(a.principalMinor, 7500000);
    });

    test('guard: a person signing with a short alias is no bank', () {
      const body =
          'Dear Sir,\n\nAs requested, your FD XX4410 of Rs. 2,00,000.00 has '
          'been opened on 05/01/2027 at 7.10% p.a., maturing 05/01/2028.\n\n';
      for (final sign in [
        'Thanks, Bob',
        'Cheers - Bob',
        'Auto renewal - Yes\nNominee - Bob',
        'Regards,\nBob',
        'Regards, Citi',
      ]) {
        final a = _read(
          'Ravi Menon <rm.desk.ravi@gmail.com>',
          'Your FD',
          '$body$sign',
        )!;
        expect(a.bank, '', reason: sign);
        expect(a.last4, '4410', reason: sign);
      }
      // In capitals, after "Team" or with "Bank" it is the bank's sign.
      for (final (sign, bank) in [
        ('Regards,\nBOB', 'Bank of Baroda'),
        ('- Team Kotak', 'Kotak Mahindra Bank'),
        ('Thanks, Bank of Baroda', 'Bank of Baroda'),
      ]) {
        final a = _read(
          'Ravi Menon <rm.desk.ravi@gmail.com>',
          'Your FD',
          '$body$sign',
        )!;
        expect(a.bank, bank, reason: sign);
      }
    });
  });

  group('digits inside an alphanumeric reference are never money', () {
    test('"Reference: DH3907909" next to the deposit amount', () {
      final a = _read(
        'Emirates NBD <noreply@emiratesnbd.com>',
        'Fixed deposit opened',
        'Your fixed deposit has been opened.\n'
            'Deposit number: XXXX4410\n'
            'Reference: DH3907909\n'
            'Deposit amount: AED 50,000.00\n'
            'Maturity date: 01-Dec-2027\n',
      )!;
      expect(a.principalMinor, 5000000);
      expect(a.currency, 'AED');
      expect(a.last4, '4410');
    });

    test('"(ref RS4471230)" in a sentence before the amount', () {
      final a = _read(
        'Emirates NBD <noreply@emiratesnbd.com>',
        'Fixed deposit opened',
        'Your fixed deposit XXXX4410 (ref RS4471230) for AED 50,000.00 has '
            'been opened on 01-Dec-2026, maturing on 01-Dec-2027.\n',
      )!;
      expect(a.principalMinor, 5000000);
      expect(a.currency, 'AED');
    });

    test('guard: glued amounts stay money ("Rs5000000", "AED50,000.00")', () {
      final a = _read(
        'SBI <alerts@sbi.co.in>',
        'FD opened',
        'Your FD XX1234 for Rs5000000 has been opened on 01-12-2026, maturing '
            'on 01-12-2027.\n',
      )!;
      expect(a.principalMinor, 500000000);
      final b = _read(
        'Emirates NBD <noreply@emiratesnbd.com>',
        'Fixed deposit opened',
        'Your fixed deposit XXXX1234 has been opened.\n'
            'Deposit amount: AED50,000.00\n'
            'Maturity date: 01-Dec-2027\n',
      )!;
      expect(b.principalMinor, 5000000);
    });
  });
}
