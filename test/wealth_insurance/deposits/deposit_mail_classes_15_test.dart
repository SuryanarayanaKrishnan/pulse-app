import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/deposit_mail.dart';

/// FD advice classes from the fifteenth unseen batch (#749), written as
/// fresh variants in new wording (not copies of the batch): WhatsApp
/// business messages and app notifications with pictographs and asterisk
/// bold, read as plain text; a bank's pre-maturity payout notice ("is due
/// for maturity", its field block, "the proceeds will be credited to your
/// account"), read as matured; deposits booked through a fintech platform
/// with a named partner bank (the bank is the partner, never the app);
/// a digital bank's fixed saving space announced by a headline; an SMS
/// "opened for Rs. ... @ 8.10% p.a. on (a date)"; and a bare rate under a
/// "(% p.a.)" column label in PDF text. Each class has an overreach guard.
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
  group('plainChatText: pictographs and bold marks', () {
    test('drops pictographs at a line start and bold marks', () {
      expect(
        plainChatText(
          '*Deposit placed* 🎉\n💵 Amount: Rs. 9,000\n📅 Ends: 1 Jan',
        ),
        'Deposit placed\nAmount: Rs. 9,000\nEnds: 1 Jan',
      );
    });

    test('guard: masks, file names, currency signs and column gaps stay', () {
      const t =
          'FD A/c ******4410 for ₹ 9,000\n'
          'Deposit_Advice_77310.pdf\n'
          'Amount         Rate\n'
          'Note* applies';
      expect(plainChatText(t), t);
    });
  });

  group('WhatsApp business messages with pictographs and bold', () {
    test('an FD booked through an app, fields behind pictographs', () {
      final a = _read(
        'Wealthy Nest <WhatsApp Business>',
        '',
        '*Deposit confirmed* 🎉\n\n'
            '🏛️ Bank: Suryoday Small Finance Bank\n'
            '💵 Amount: ₹ 75,000\n'
            '📊 Rate: 8.25% p.a.\n'
            '📅 Opened: 14 Nov 2026\n'
            '🔚 Maturity: 14 Nov 2027\n\n'
            'Your FD has been booked. — Wealthy Nest',
      )!;
      expect(
        _fields(a),
        'opened|Suryoday Small Finance Bank|IN|INR|7500000|825|2026-11-14|'
        '2027-11-14|null|null',
      );
    });

    test('a bank\'s own WhatsApp message with a bold deposit number', () {
      final a = _read(
        'Example Bank <WhatsApp Business>',
        '',
        '✅ Your *Fixed Deposit* has been opened.\n'
            '*Deposit no:* XXXX5521\n'
            '*Principal:* Rs. 2,40,000.00\n'
            '*Interest rate:* 7.35%\n'
            '*Maturity date:* 03/03/2028\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.last4, '5521');
      expect(a.principalMinor, 24000000);
      expect(a.rateBps, 735);
      expect(a.maturesOn.toString(), '2028-03-03');
    });

    test('guard: an offer on WhatsApp is no advice', () {
      expect(
        _read(
          'Wealthy Nest <WhatsApp Business>',
          '',
          '🔥 *FD rates up to 9.10%* 🔥\n'
              '💰 Invest from ₹1,000 with partner small finance banks.\n'
              'Book your FD today 👉',
        ),
        isNull,
      );
    });
  });

  group('pre-maturity payout notices: read as matured', () {
    test('"is due for maturity", the field block and payout to an account', () {
      final a = _read(
        'Example Bank <alerts@examplebank.co.in>',
        'Maturity intimation for your deposit',
        'Dear Customer,\n\n'
            'Please note that your fixed deposit is due for maturity.\n\n'
            'Deposit number: 556677881234\n'
            'Principal amount: INR 3,50,000.00\n'
            'Rate of interest: 7.40%\n'
            'Maturity date: 09-02-2027\n'
            'Maturity amount: INR 3,76,123.45\n\n'
            'The maturity amount will be credited to your savings account '
            'on the due date.\n',
      )!;
      expect(
        _fields(a),
        'matured|Example Bank|IN|INR|35000000|740|null|2027-02-09|37612345|'
        '1234',
      );
    });

    test('a UAE notice: "will mature on" and principal with interest paid '
        'into the account', () {
      final a = _read(
        'Example Islamic <noreply@exampleislamic.ae>',
        'Upcoming maturity',
        'Your Wakala deposit will mature on 15 March 2027.\n'
            'Deposit Ref: WK00981234\n'
            'Deposit amount: AED 60,000.00\n'
            'Expected profit rate: 3.10%\n'
            'Principal and profit will be paid into your current account.\n',
      )!;
      // An Islamic deposit pays "profit", not interest.
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.principalMinor, 6000000);
      expect(a.rateBps, 310);
      expect(a.maturesOn.toString(), '2027-03-15');
      expect(a.last4, '1234');
    });

    test('guard: a one-line reminder that the value "will be credited" with '
        'no principal stays out', () {
      expect(
        _read(
          'Example Bank <alerts@examplebank.co.in>',
          'FD maturity',
          'Your FD XXXX4420 is due for maturity on 02-02-2027. The maturity '
              'value of Rs.1,10,000.00 will be credited to your savings '
              'account.',
        ),
        isNull,
      );
    });

    test('guard: a notice that the deposit will renew by itself stays a '
        'renewal notice', () {
      final a = _read(
        'Example Bank <alerts@examplebank.co.in>',
        'Maturity intimation',
        'Your fixed deposit is due for maturity.\n'
            'Deposit number: 556677884444\n'
            'Principal amount: INR 1,00,000.00\n'
            'Maturity date: 09-02-2027\n'
            'It will be renewed automatically for the same period. No action '
            'is needed.\n',
      );
      expect(a?.kind, isNot(DepositAdviceKind.matured));
    });

    test('guard: "renew now" in a payout notice keeps it out', () {
      expect(
        _read(
          'Example Bank <alerts@examplebank.co.in>',
          'Your FD is maturing soon',
          'Your deposit is due for maturity.\n'
              'Deposit number: 556677885555\n'
              'Principal amount: INR 1,00,000.00\n'
              'The proceeds will be credited to your savings account. '
              'Renew now to earn 7.5%.\n',
        ),
        isNull,
      );
    });
  });

  group('fintech platforms: the bank is the named partner', () {
    test('"booked with our partner bank" from an app\'s domain', () {
      final a = _read(
        'Moneyleaf <care@moneyleaf.app>',
        'FD booked',
        'Your fixed deposit is booked with our partner bank Suryoday Small '
            'Finance Bank.\n'
            'Investment: ₹ 1,20,000\n'
            'Interest: 8.40% p.a.\n'
            'Booked on: 2 Dec 2026\n'
            'Maturity date: 2 Dec 2027\n'
            'You will get: ₹ 1,30,080.00\n'
            'Team Moneyleaf',
      )!;
      expect(
        _fields(a),
        'opened|Suryoday Small Finance Bank|IN|INR|12000000|840|2026-12-02|'
        '2027-12-02|13008000|null',
      );
    });

    test('"the deposit is held in your name at" a bank the list doesn\'t '
        'know: that bank\'s name, never the app\'s', () {
      final a = _read(
        'Moneyleaf <care@moneyleaf.app>',
        'Your FD is booked',
        'Your FD has been booked.\n'
            'Amount: Rs. 50,000\n'
            'Rate: 8.00%\n'
            'Maturity date: 10/10/2027\n'
            'The deposit is held in your name at Sample Rural Bank; Moneyleaf '
            'is only the platform.\n',
      )!;
      expect(a.bank, 'Sample Rural Bank');
      expect(a.principalMinor, 5000000);
    });

    test(
      'guard: a bank\'s own mail naming a partner keeps the sender bank',
      () {
        final a = _read(
          'HDFC Bank <alerts@hdfcbank.net>',
          'FD booked',
          'Your fixed deposit XXXX7781 of Rs. 1,00,000.00 has been booked. '
              'Insurance is offered with our partner bank Sample Co-op Bank.\n'
              'Maturity date: 01/01/2028',
        );
        expect(a?.bank, 'HDFC Bank');
      },
    );
  });

  group('digital bank fixed saving spaces', () {
    test('a headline "Fixed Savings Pot opened" over the amount line', () {
      final a = _read(
        'Example Neo <notifications@example-neo.ae>',
        'Example Neo: notifications',
        'Example Neo • 1m\n'
            'Fixed Savings Pot opened\n'
            'AED 12,000 locked at 4.2% until Mar 3, 2027.\n\n'
            'Example Neo • 5h\n'
            'You paid AED 48.00 at a cafe\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.currency, 'AED');
      expect(a.principalMinor, 1200000);
      expect(a.rateBps, 420);
      expect(a.maturesOn.toString(), '2027-03-03');
    });

    test('guard: a flexible saving space is no fixed deposit', () {
      expect(
        _read(
          'Example Neo <notifications@example-neo.ae>',
          'Example Neo: notifications',
          'Saving Space created\nAED 12,000 moved to your Saving Space.\n',
        ),
        isNull,
      );
    });

    test('guard: "Fixed Saving Space created" inside a sentence about a '
        'plan is no headline', () {
      expect(
        _read(
          'Example Neo <notifications@example-neo.ae>',
          'Tips',
          'Once a Fixed Saving Space created by you matures, the money '
              'returns to your account. Rates from 3.5%.',
        ),
        isNull,
      );
    });
  });

  group('SMS: "opened for Rs. ... @ rate p.a. on <date>"', () {
    test('the dots of "p.a." are no sentence end', () {
      final a = _read(
        'VM-SAMPLB',
        '',
        'FD A/c XXXXXX3321 opened for Rs.80,000.00 @8.10% p.a. on '
            '04-Jan-2027. Maturity on 04-Jan-2028. -Sample Bank',
      )!;
      expect(a.startOn.toString(), '2027-01-04');
      expect(a.maturesOn.toString(), '2028-01-04');
    });

    test('a run-together date "on 09FEB2027"', () {
      final a = _read(
        'VM-SAMPLB',
        '',
        'FD A/c XX7701 opened for Rs.20,000.00 @ 7.00% p.a. on 09FEB2027. '
            'Maturity on 09AUG2027. -Sample Bank',
      )!;
      expect(a.startOn.toString(), '2027-02-09');
    });

    test('guard: "matures on" after p.a. is never the start', () {
      final a = _read(
        'VM-SAMPLB',
        '',
        'FD A/c XX7702 opened for Rs.20,000.00 @ 7.00% p.a. maturing on '
            '09-08-2027. -Sample Bank',
      )!;
      expect(a.startOn, isNull);
      expect(a.maturesOn.toString(), '2027-08-09');
    });
  });

  group('PDF text: a bare rate under a "(% p.a.)" label', () {
    test('"Rate of Interest (% p.a.)" and a bare figure after a wide gap', () {
      final a = _read(
        'Sample Finance <fd@samplefinance.example>',
        'Fixed Deposit Receipt',
        '--- FDR (PDF text) ---\n'
            'SAMPLE FINANCE CORPORATION\n'
            'FIXED DEPOSIT RECEIPT\n'
            'FDR No.                    FDR/2026/771234\n'
            'Date of Deposit            01/12/2026\n'
            'Amount (Rs.)               2,00,000.00\n'
            'Rate of Interest (% p.a.)  8.15\n'
            'Maturity Date              01/12/2028\n',
      )!;
      expect(a.rateBps, 815);
      expect(a.principalMinor, 20000000);
    });

    test('guard: a bare figure under a rate label with no unit is not '
        'joined from a wide gap', () {
      final a = _read(
        'Sample Finance <fd@samplefinance.example>',
        'Fixed Deposit Receipt',
        'FIXED DEPOSIT RECEIPT\n'
            'FDR No.                    FDR/2026/771235\n'
            'Amount (Rs.)               2,00,000.00\n'
            'Rate Code                  815\n'
            'Maturity Date              01/12/2028\n',
      )!;
      expect(a.rateBps, isNull);
    });
  });
}
