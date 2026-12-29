import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/deposit_mail.dart';

/// FD advice classes from the seventeenth unseen batch (#758), written as
/// fresh variants in new wording (not copies of the batch): terse text
/// messages in the bank's short words ("Amt", "Mat dt", "Prin", "ROI",
/// "w.e.f.", "Int", "MD"), read by where their labels stand, so a bare
/// amount after the maturity date is the maturity amount and the day after
/// "opened / renewed ... on" is the start; opening advices that print the
/// maturity amount but no deposit amount (still openings, the amount left
/// empty); fintech app activity cards ("Booked · ...", "Set to auto renew
/// · ...") and one-line "opened @rate" texts. Each class has an overreach
/// guard. Synthetic only: made-up names, numbers and amounts.

DepositAdvice? _read(String from, String subject, String body) =>
    detectDepositAdvice(from: from, subject: subject, body: body);

/// The fields as "kind|bank|country|currency|principal|rate|start|maturity|
/// maturity amount|last4", null for a field the advice leaves empty.
String _fields(DepositAdvice a) => [
  a.kind.name,
  a.bank,
  a.country,
  a.currency,
  a.principal,
  a.rateBps,
  a.startOn,
  a.maturesOn,
  a.maturityAmountMinor,
  a.last4,
].map((v) => v?.toString() ?? 'null').join('|');

void main() {
  group('text messages in short words, read by label position', () {
    test('rolled over: amount after the verb, w.e.f. start, Mat dt then '
        'Mat amt', () {
      final a = _read(
        'ADCBAlert',
        '',
        'Your TD A/c XX4402 rolled over for AED 75,000.00 @ 4.10% w.e.f. '
            '03-Jan-2027. Mat dt 03-Jan-2028, Mat amt AED 78,075.00. -ADCB',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'renewed|ADCB|AE|AED|7500000|410|2027-01-03|2028-01-03|7807500|4402',
      );
    });

    test('renewed: a bare Amt right after the maturity date is the amount '
        'due, the amount after "renewed for" is the principal', () {
      final a = _read(
        'JD-SIBSMS',
        '',
        'TD A/c 4471009923318 renewed for Rs 1,80,000 on 09.02.2027. '
            'Mat dt 09.02.2029. Amt Rs. 2,07,412.60. -South Indian Bank',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'renewed|South Indian Bank|IN|INR|18000000|null|2027-02-09|'
        '2029-02-09|20741260|3318',
      );
    });

    test('matured: "matured for" is the principal, the bare Amt after the '
        'maturity date is the payout, a weekday before the date', () {
      final a = _read(
        'VM-BOBTXN',
        '',
        'Fixed Deposit (FD) A/c 60120044817 matured for Rs 40,000. Mat dt '
            'Wed, 3 Mar 2027. Amt Rs. 41,630.20. -Bank of Baroda',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'matured|Bank of Baroda|IN|INR|4000000|null|null|2027-03-03|'
        '4163020|4817',
      );
    });

    test('matured with no principal: the payout is the maturity amount, '
        'never the principal', () {
      final a = _read(
        'EmiratesNBD',
        '',
        'Time Deposit A/c 1029-338100-7712 matured. Mat dt 18 Feb 2027. '
            'Amt 64,250.00 AED. -Emirates NBD',
      );
      expect(a, isNotNull);
      expect(a!.principal, isNull);
      expect(a.hasPrincipal, isFalse);
      expect(
        _fields(a),
        'matured|Emirates NBD|AE|AED|null|null|null|2027-02-18|6425000|7712',
      );
    });

    test('opened, the rate after the verb and the day after "on"', () {
      final a = _read(
        'VM-KOTAKB',
        '',
        'Term Deposit A/c XXXX7781 opened @7.05% p.a. on 11-01-2027. '
            'Mat dt 11-01-2030. -Kotak Mahindra Bank',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|Kotak Mahindra Bank|IN|INR|null|705|2027-01-11|'
        '2030-01-11|null|7781',
      );
    });

    test('a run of short labels: Prin, ROI, w.e.f., Mat dt, Mat amt', () {
      final a = _read(
        'VM-CANBNK',
        '',
        'FD A/c XX6612 booked. Prin Rs 1,20,000 ROI 7.10% w.e.f. '
            '12/02/2027 Mat dt 12/02/2029 Mat amt Rs 1,38,010.50 '
            '-Canara Bank',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|Canara Bank|IN|INR|12000000|710|2027-02-12|2029-02-12|'
        '13801050|6612',
      );
    });

    test('"Int rate" and "MD" written out: the rate and the maturity date', () {
      final a = _read(
        'VM-UBINSM',
        '',
        'Union Bank of India: Your FD no. ...5520 for Rs.75000 is created. '
            'Int rate 7.20 %; MD 03-Oct-29. Never share OTP/PIN with anyone.',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|Union Bank of India|IN|INR|7500000|720|null|2029-10-03|null|'
        '5520',
      );
    });

    test('"Prin Amt" and "Mat Val" written out', () {
      final a = _read(
        'AD-IDFCFB',
        '',
        'FD A/c XXXX8806 opened on 14-01-2027. Prin Amt Rs 2,50,000 ROI '
            '7.25% Mat Val Rs 2,87,180 Mat dt 14-01-2029 -IDFC FIRST Bank',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|IDFC FIRST Bank|IN|INR|25000000|725|2027-01-14|2029-01-14|'
        '28718000|8806',
      );
    });

    test('guard: a bare Amt before the maturity date of a renewal stays '
        'the amount placed', () {
      final a = _read(
        'VM-HDFCBK',
        '',
        'HDFC Bank: FD ...7711 auto renewed on 05/01/2027. Amt ₹2,10,000.00, '
            'ROI 7.1%, Mat dt 05/01/2028.',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'renewed|HDFC Bank|IN|INR|21000000|710|2027-01-05|2028-01-05|null|'
        '7711',
      );
    });

    test('guard: "closed before maturity on" is no maturity date', () {
      final a = _read(
        'VM-BOBTXN',
        '',
        'Bank of Baroda: FD a/c XXXXXX4410 of Rs.65,000.00 closed before '
            'maturity on 14-01-2027. Proceeds credited to your SB a/c.',
      );
      expect(a, isNotNull);
      expect(a!.kind, DepositAdviceKind.closed);
      expect(a.maturesOn, isNull);
      expect(a.principal, 6500000);
    });

    test('guard: a rate offer in short words is no advice', () {
      expect(
        _read(
          'VM-XYZBNK',
          '',
          'FD @7.50% ROI for 444 days. Min Amt Rs 10,000. Mat dt of your '
              'choice. Book now on the app. T&C apply -XYZ Bank',
        ),
        isNull,
      );
    });
  });

  group('opening advices with no deposit amount', () {
    test('a booking advice with the maturity value but no amount placed '
        'is still an opening, its amount empty', () {
      final a = _read(
        'Canara Bank <alerts@canarabank.com>',
        'Your Fixed Deposit is booked',
        'Dear Customer,\n\nYour Fixed Deposit has been booked '
            'successfully.\n\nDeposit No: XXXX6612\nInterest Rate: 7.35% '
            'p.a.\nPeriod: 2 Years\nMaturity Date: 14-03-2029\nMaturity '
            'Value: Rs. 2,31,450.00\n\nRegards,\nCanara Bank',
      );
      expect(a, isNotNull);
      expect(a!.principal, isNull);
      expect(a.principalMinor, 0);
      expect(a.canAddHolding, isFalse);
      expect(
        _fields(a),
        'opened|Canara Bank|IN|INR|null|735|null|2029-03-14|23145000|6612',
      );
    });

    test('a bulleted UAE confirmation with the expected maturity amount', () {
      final a = _read(
        'RAKBANK <noreply@rakbank.ae>',
        'Deposit confirmation',
        'Dear Customer,\n\nWe are pleased to confirm the booking of your '
            'Fixed Deposit.\n\n• Deposit Number: xxxxxx2290\n• Profit Rate: '
            '4.20% p.a.\n• Tenor: 12 Months\n• Maturity Date: 07-FEB-2028\n'
            '• Expected Maturity Amount: AED 104,200.00\n\nRAKBANK',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|RAKBANK|AE|AED|null|420|null|2028-02-07|10420000|2290',
      );
    });

    test('guard: a deposit quotation with a maturity value is no opening', () {
      expect(
        _read(
          'Canara Bank <offers@canarabank.com>',
          'Your FD quotation',
          'Dear Customer,\n\nHere is the quotation you asked for. Book it in '
              'net banking.\n\nInterest Rate: 7.35% p.a.\nPeriod: 2 Years\n'
              'Maturity Value: Rs. 2,31,450.00\n\nRates are subject to '
              'change.',
        ),
        isNull,
      );
    });
  });

  group('fintech app activity cards and one-line opened texts', () {
    test('"Opened · <bank> Fixed Deposit <number>: fields" is an opening at '
        'the partner bank', () {
      final a = _read(
        'Stable Money <updates@stablemoney.example.in>',
        'Your Stable Money weekly summary',
        'Your Stable Money weekly summary\n\n🔔 Complete your KYC.\n\n✅ '
            'Opened · Unity Small Finance Bank Fixed Deposit 4410028812: '
            'Amount ₹1,00,000.00, Interest Rate 9.00% p.a., Tenure 18 '
            'months, Start Date 05 Jan 2027, Maturity Date 05 Jul 2028\n\n'
            'Open Stable Money to view.',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|Unity Small Finance Bank|IN|INR|10000000|900|2027-01-05|'
        '2028-07-05|null|8812',
      );
    });

    test('"Set to auto renew · ..." is an advance renewal notice', () {
      final a = _read(
        'Upswing <updates@upswing.example.in>',
        'Your Upswing activity summary',
        'Your Upswing activity summary\n\n⏳ Set to auto renew · Shivalik '
            'Small Finance Bank Term Deposit 330918264411: Principal ₹ '
            '50,000.00, Rate 8.25%, Date of Deposit 20 Feb 2026, Maturity '
            'Date 20 Feb 2027\n\nOpen Upswing to view.',
      );
      expect(a, isNotNull);
      expect(a!.renewalNotice, isTrue);
      expect(a.canAddHolding, isFalse);
      expect(
        _fields(a),
        'renewed|Shivalik Small Finance Bank|IN|INR|5000000|825|2026-02-20|'
        '2027-02-20|null|4411',
      );
    });

    test('guard: "Booked · <a flight>" in a digest is no deposit', () {
      expect(
        _read(
          'Some App <updates@someapp.example.in>',
          'Your weekly summary',
          'Your weekly summary\n\n✅ Booked · IndiGo flight BLR-DXB on 05 Jan '
              '2027: Amount ₹18,400.00\n\n📈 New: 9.10% p.a. on 2 year '
              'deposits with select partners. Explore now.',
        ),
        isNull,
      );
    });

    test('guard: "Set to auto renew · <a subscription>" is no deposit', () {
      expect(
        _read(
          'Some App <updates@someapp.example.in>',
          'Your weekly summary',
          'Your weekly summary\n\n⏳ Set to auto renew · Streaming plan: '
              'Amount ₹649.00, Renews on 20 Feb 2027',
        ),
        isNull,
      );
    });

    test('guard: "can be opened @" in a promotion is no opening', () {
      expect(
        _read(
          'VM-XYZBNK',
          '',
          'A Fixed Deposit can be opened @7.40% p.a. in 2 minutes on our app. '
              'T&C apply -XYZ Bank',
        ),
        isNull,
      );
    });
  });
}
