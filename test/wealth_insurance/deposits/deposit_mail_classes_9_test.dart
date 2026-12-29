import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/deposit_mail.dart';

/// FD advice classes from the ninth unseen batch (#688), written as fresh
/// variants in new wording (not copies of the batch): Islamic deposits
/// "redeemed early"; text messages that say a TDR was "closed
/// prematurely"; maturity mails paid by NEFT with an upsell line and a
/// company deposit number with a branch prefix; notices that say a deposit
/// is "set to roll over automatically" ("unless you want to change this");
/// text message auto renewal notices that print only the maturity value;
/// digital banks' "your FD is live" and fixed saving spaces; FCNR(B)
/// deposits in US dollars; a company's "deposit acknowledgement"; and the
/// field classes (a maturity amount with an aside in brackets, "Due
/// Amount", "has matured today, `<date>`", "Open Date", a text message's
/// "opened for Rs. ... on `<date>`", a "Currency" label above a bare amount,
/// a bare "Date" in an opening table). A lien marked on a deposit is never
/// an advice. Plain text advices wrapped in HTML, labels that go on over
/// the next line and the rate a deposit earns are read too. Each class
/// has an overreach guard. Synthetic only: made-up names, numbers and
/// amounts.

DepositAdvice? _read(String from, String subject, String body) =>
    detectDepositAdvice(from: from, subject: subject, body: body);

String? _iso(CalDate? d) => d?.toString();

void main() {
  group('Islamic deposits redeemed early', () {
    test('"redeemed early ... at your request"', () {
      final a = _read(
        'Dubai Islamic Bank <noreply@dib.ae>',
        'Wakala deposit redemption',
        'Dear Customer,\n\n'
            'Your Wakala Investment Deposit 660481220093317 has been redeemed '
            'early on 04/01/2027 at your request. Investment amount AED '
            '65,000.00 has been returned to your account. Profit has been '
            'adjusted as per the early redemption terms.\n',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.country, 'AE');
      expect(a.currency, 'AED');
      expect(a.principalMinor, 6500000);
      expect(a.last4, '3317');
    });

    test(
      '"withdrawn ahead of maturity" and "closed prior to its maturity"',
      () {
        final a = _read(
          'Emirates Islamic <alerts@emiratesislamic.ae>',
          'Your Mudaraba deposit',
          'Your Mudaraba term deposit XXXX4412 was withdrawn ahead of maturity '
              'on 02/01/2027. The deposit amount of AED 75,000.00 has been '
              'returned to your current account.',
        )!;
        expect(a.kind, DepositAdviceKind.closed);
        expect(a.principalMinor, 7500000);
        expect(a.last4, '4412');
        final b = _read(
          'Example Islamic Bank <alerts@example-islamic.ae>',
          'Deposit update',
          'We have closed your Wakala deposit ending 9031 prior to its '
              'maturity date, as requested. Amount AED 12,500.00 is back in '
              'your account.',
        )!;
        expect(b.kind, DepositAdviceKind.closed);
        expect(b.last4, '9031');
      },
    );

    test('an "Early redemption of ... deposit" subject', () {
      final a = _read(
        'Example Islamic Bank <alerts@example-islamic.ae>',
        'Early redemption of your Wakala deposit XXXX1180',
        'Dear Customer,\n\nDeposit amount: AED 30,000.00\n'
            'Redeemed on: 06/01/2027\n',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.last4, '1180');
    });

    test('guard: an offer about early redemption is no advice', () {
      expect(
        _read(
          'Example Islamic Bank <offers@example-islamic.ae>',
          'Early redemption of deposits now allowed',
          'Good news: early redemption of Wakala deposits is now allowed '
              'without any profit adjustment. Open a deposit from AED '
              '10,000 today.',
        ),
        isNull,
      );
    });

    test('guard: an opening that says what an early redemption would do', () {
      final a = _read(
        'Example Islamic Bank <alerts@example-islamic.ae>',
        'Wakala deposit booked',
        'Your Wakala deposit XXXX7720 of AED 90,000.00 has been booked at '
            'an anticipated profit rate of 4.10% p.a., maturing on '
            '10/07/2027. If you redeem it early, profit will be adjusted.',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.rateBps, 410);
    });
  });

  group('text messages: a TDR closed prematurely', () {
    test('"TDR A/c ... has been closed prematurely"', () {
      final a = _read(
        'SBI <donotreply.sbiinb@alerts.sbi.co.in>',
        'Deposit closed',
        'Dear Customer, your TDR A/c XXXXXXX2290 for Rs.1,20,000.00 has '
            'been closed prematurely on 03-01-2027 and proceeds credited to '
            'your SB A/c. If not done by you, call 18001234. -SBI',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.country, 'IN');
      expect(a.principalMinor, 12000000);
      expect(a.last4, '2290');
    });

    test('"TDR No. ... closed prematurely" and an e-TDR', () {
      final a = _read(
        'Example Bank <alerts@examplebank.co.in>',
        'TDR closure',
        'TDR No. XXXX5512 of Rs 75,000.00 closed prematurely on 04-01-2027, '
            'proceeds credited to SB A/c XX1144.',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.last4, '5512');
      expect(a.principalMinor, 7500000);
      final b = _read(
        'Example Bank <alerts@examplebank.co.in>',
        'eTDR closed',
        'Your e-TDR XXXX6631 for Rs.50,000.00 was prematurely closed on '
            '05-01-2027.',
      )!;
      expect(b.kind, DepositAdviceKind.closed);
      expect(b.last4, '6631');
    });

    test('guard: a TDR booking stays an opening', () {
      final a = _read(
        'Example Bank <alerts@examplebank.co.in>',
        'TDR opened',
        'Your TDR A/c XXXX8810 for Rs.60,000.00 has been opened on '
            '06-01-2027 @ 6.80%, maturing on 06-01-2028.',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(_iso(a.startOn), '2027-01-06');
    });
  });

  group('matured, paid by NEFT, with an upsell line', () {
    test('a company deposit number with a branch prefix', () {
      final a = _read(
        'Example Finance <deposits@examplefinance.in>',
        'Deposit matured',
        'Dear Customer,\n\n'
            'Your deposit no. TRV12345678 with Example Finance matured on '
            '05.01.2027. The maturity value of Rs. 2,14,500.00 has been '
            'transferred to your bank account by NEFT.\n\n'
            'Thank you for investing with us. Reinvest today and earn up to '
            '9.10% p.a.\n',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.country, 'IN');
      expect(a.last4, '5678');
      expect(_iso(a.maturesOn), '2027-01-05');
      expect(a.maturityAmountMinor, 21450000);
      // The upsell rate is no rate of this deposit.
      expect(a.rateBps, isNull);
    });

    test('"FD No. ... has matured" with proceeds remitted by NEFT', () {
      final a = _read(
        'Example Housing Finance <fd@examplehfc.in>',
        'Your FD has matured',
        'FD No. BLR00451209 has matured on 11-01-2027 and the maturity '
            'proceeds of Rs 1,05,230.00 have been remitted via NEFT. '
            'Reinvest with us and enjoy rates up to 8.90%.',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.last4, '1209');
      expect(a.maturityAmountMinor, 10523000);
      expect(a.rateBps, isNull);
    });

    test('guard: a PAN next to the deposit number is never the number', () {
      final a = _read(
        'Example Finance <deposits@examplefinance.in>',
        'Deposit matured',
        'Your deposit matured on 07.01.2027. The maturity value of Rs. '
            '1,10,000.00 has been transferred to your bank account.\n'
            'PAN: ABCPD1234K\n'
            'Deposit No.: CHN60033120\n',
      )!;
      expect(a.last4, '3120');
    });
  });

  group('"set to roll over automatically" notices', () {
    test('"set to roll over automatically ... unless you want to change"', () {
      final a = _read(
        'Example Bank UAE <alerts@examplebank.ae>',
        'Fixed deposit maturity reminder',
        'Dear Customer,\n\nReminder: your fixed deposit ****2210 (AED '
            '150,000.00) matures on 15 January 2027. It is set to roll over '
            'automatically. No action is needed unless you want to change '
            'this.\n',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(a.renewalNotice, isTrue);
      expect(a.principalMinor, 15000000);
      expect(_iso(a.maturesOn), '2027-01-15');
      expect(a.last4, '2210');
    });

    test('"scheduled to renew automatically" and "renews automatically"', () {
      final a = _read(
        'Example Bank UAE <alerts@examplebank.ae>',
        'Your deposit is maturing',
        'Your term deposit ****3304 of AED 80,000.00 will mature on 20 '
            'January 2027 and is scheduled to renew automatically. No action '
            'is required unless you wish to change your instruction.',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(a.renewalNotice, isTrue);
      expect(a.last4, '3304');
      final b = _read(
        'Example Bank UAE <alerts@examplebank.ae>',
        'Deposit maturity reminder',
        'Reminder: deposit XXXX8812 of AED 60,000.00 matures on 3 February '
            '2027 and renews automatically for the same term. No action is '
            'needed.',
      )!;
      expect(b.kind, DepositAdviceKind.renewed);
      expect(b.last4, '8812');
    });

    test('guard: a reminder that asks for an instruction is no advice', () {
      expect(
        _read(
          'Example Bank UAE <alerts@examplebank.ae>',
          'Fixed deposit maturity reminder',
          'Your fixed deposit ****5501 of AED 40,000.00 matures on 9 '
              'February 2027. If we do not hear from you, it will be renewed '
              'for the same term. Please share your maturity instruction.',
        ),
        isNull,
      );
    });
  });

  group('text message auto renewal notices with a maturity value', () {
    test(
      '"will mature ... with maturity value ... and will be auto renewed"',
      () {
        final a = _read(
          'SBI <donotreply.sbiinb@alerts.sbi.co.in>',
          'Deposit maturing',
          'Dear Customer, your TDR A/c XXXXXXX4410 will mature on 09-01-2027 '
              'with maturity value Rs.2,10,400.00 and will be auto renewed as '
              'per your instructions. -SBI',
        )!;
        expect(a.kind, DepositAdviceKind.renewed);
        expect(a.renewalNotice, isTrue);
        expect(_iso(a.maturesOn), '2027-01-09');
        expect(a.maturityAmountMinor, 21040000);
        expect(a.last4, '4410');
        // Only the maturity value is printed: no amount placed is made up.
        expect(a.principalMinor, 0);
      },
    );

    test('"maturity amt ... will be renewed automatically"', () {
      final a = _read(
        'Example Bank <alerts@examplebank.co.in>',
        'FD maturity',
        'Dear Customer, FD XXXX7781 maturing on 15-01-2027 (maturity amt '
            'Rs.3,30,000.00) will be renewed automatically for the same '
            'period. -Example Bank',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(a.renewalNotice, isTrue);
      expect(a.maturityAmountMinor, 33000000);
      expect(a.last4, '7781');
    });

    test('guard: a maturity that is paid out is no renewal notice', () {
      expect(
        _read(
          'Example Bank <alerts@examplebank.co.in>',
          'FD maturity',
          'Dear Customer, FD XXXX9912 will mature on 15-01-2027 with '
              'maturity value Rs.1,30,000.00, which will be credited to your '
              'savings account.',
        ),
        isNull,
      );
    });
  });

  group('digital banks: "is live" and fixed saving spaces', () {
    test('"Your ... Fixed Deposit is live" with short labels', () {
      final a = _read(
        'Example Neo <neo@example-neo.ae>',
        'Your Fixed Deposit is live',
        'Hi Sara,\n\nYour Example Neo Fixed Deposit is live.\n\n'
            'FD number: 448120036615\n'
            'Amount: AED 50,000\n'
            'Rate: 4.05% p.a.\n'
            'Opened: Jan 5, 2027\n'
            'Matures: Jul 5, 2027\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.country, 'AE');
      expect(a.principalMinor, 5000000);
      expect(a.rateBps, 405);
      expect(_iso(a.startOn), '2027-01-05');
      expect(_iso(a.maturesOn), '2027-07-05');
      expect(a.last4, '6615');
    });

    test('"your FD is now live" and "Booked" over a date', () {
      final a = _read(
        'Example Digital Bank <hello@exampledigital.ae>',
        'Deposit update',
        'Your FD is now live!\n'
            'Deposit no: 99120044\n'
            'Amount: AED 20,000.00\n'
            'Booked: 7 Jan 2027\n'
            'Maturity: 7 Apr 2027\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(_iso(a.startOn), '2027-01-07');
      expect(a.last4, '0044');
    });

    test('a fixed saving space that is set up or ready', () {
      final a = _read(
        'Wio Bank <hello@wio.io>',
        'Your Fixed Saving Space is ready',
        'Hi Omar,\n\nYour Fixed Saving Space has been set up.\n\n'
            'Space ID: 5511903322\n'
            'Amount locked: AED 45,000.00\n'
            'Interest: 4.20% p.a., paid at maturity\n'
            'Start: 8 Jan 2027\n'
            'Maturity: 8 Jan 2028\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 4500000);
      expect(a.rateBps, 420);
      expect(_iso(a.startOn), '2027-01-08');
      expect(_iso(a.maturesOn), '2028-01-08');
      expect(a.last4, '3322');
      final b = _read(
        'Example Digital Bank <hello@exampledigital.ae>',
        'Your Fixed Savings Pot is ready',
        'Your Fixed Savings Pot is ready.\n'
            'Pot number: 7712400\n'
            'Locked amount: AED 15,000.00\n'
            'Start: 9 Jan 2027\n'
            'Maturity: 9 Jul 2027\n',
      )!;
      expect(b.kind, DepositAdviceKind.opened);
      expect(b.principalMinor, 1500000);
      expect(b.last4, '2400');
    });

    test('guard: rates that are live, a flexible space, an invitation', () {
      expect(
        _read(
          'Example Neo <offers@example-neo.ae>',
          'New FD rates are live',
          'Our new Fixed Deposit rates are live: 4.25% p.a. for 12 months. '
              'Open one in the app from AED 5,000.',
        ),
        isNull,
      );
      expect(
        _read(
          'Wio Bank <hello@wio.io>',
          'Your Saving Space is ready',
          'Your Saving Space is set up. Space ID: 5511900001. Amount: AED '
              '2,000.00. Interest is paid monthly and you can move money any '
              'time.',
        ),
        isNull,
      );
      expect(
        _read(
          'Wio Bank <offers@wio.io>',
          'Lock in a better rate',
          'Set up a Fixed Saving Space today and earn 4.50% p.a. on AED '
              '10,000 or more.',
        ),
        isNull,
      );
    });
  });

  group('FCNR(B) deposits in US dollars', () {
    test('an "FCNR(B) deposit opened" table', () {
      final a = _read(
        'SBI <nri.alerts@sbi.co.in>',
        'FCNR(B) deposit opened',
        'Dear Customer,\n\nFCNR(B) deposit opened\n\n'
            'Account No.   : XXXXXXX5520\n'
            'Amount        : USD 25,000.00\n'
            'Interest rate : 5.20% p.a.\n'
            'Date          : 08/01/2027\n'
            'Maturity date : 08/01/2030\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.country, 'IN');
      expect(a.currency, 'USD');
      expect(a.principalMinor, 2500000);
      expect(a.rateBps, 520);
      expect(_iso(a.startOn), '2027-01-08');
      expect(_iso(a.maturesOn), '2030-01-08');
      expect(a.last4, '5520');
    });

    test(
      '"FCNR-B deposit ... booked" and "FCNR deposit ... has been opened"',
      () {
        final a = _read(
          'Example Bank <nri@examplebank.co.in>',
          'Deposit booked',
          'Your FCNR-B deposit XXXX3381 of USD 40,000.00 has been booked for 2 '
              'years @ 5.25% p.a., maturing on 09-01-2029.',
        )!;
        expect(a.kind, DepositAdviceKind.opened);
        expect(a.currency, 'USD');
        expect(a.last4, '3381');
        final b = _read(
          'Example Bank <nri@examplebank.co.in>',
          'Deposit advice',
          'Your FCNR deposit XXXX9002 has been opened.\n'
              'Amount: USD 12,000.00\n'
              'Maturity date: 10-01-2028\n',
        )!;
        expect(b.kind, DepositAdviceKind.opened);
        expect(b.currency, 'USD');
        expect(b.last4, '9002');
      },
    );

    test('guard: an FCNR(B) offer is no advice', () {
      expect(
        _read(
          'Example Bank <nri@examplebank.co.in>',
          'Grow your dollars',
          'Invest in FCNR(B) deposits and earn up to 5.50% p.a. on USD. Book '
              'now from USD 1,000.',
        ),
        isNull,
      );
    });
  });

  group('a company "deposit acknowledgement"', () {
    test('"We acknowledge your deposit" with its terms', () {
      final a = _read(
        'Example Finance <deposits@examplefinance.in>',
        'Deposit acknowledgement',
        'Dear Customer,\n\nWe acknowledge your deposit and thank you for '
            'your trust.\n\n'
            'Deposit No.      : MDU70044318\n'
            'Amount           : Rs. 1,50,000.00\n'
            'Period           : 36 months\n'
            'ROI              : 8.60% (cumulative)\n'
            'Deposit Date     : 02.01.2027\n'
            'Due Date         : 02.01.2030\n'
            'Maturity Value   : Rs. 1,94,200.00\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 15000000);
      expect(a.rateBps, 860);
      expect(_iso(a.startOn), '2027-01-02');
      expect(_iso(a.maturesOn), '2030-01-02');
      expect(a.maturityAmountMinor, 19420000);
      expect(a.last4, '4318');
    });

    test('"We acknowledge receipt of your fixed deposit"', () {
      final a = _read(
        'Example Housing Finance <fd@examplehfc.in>',
        'Your deposit',
        'We acknowledge receipt of your fixed deposit.\n'
            'Deposit No: 0090004471\n'
            'Amount: Rs. 75,000.00\n'
            'Tenure: 24 months\n'
            'Maturity date: 03/01/2029\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.last4, '4471');
    });

    test('guard: a cash or cheque deposit acknowledgement is no advice', () {
      expect(
        _read(
          'Example Bank <alerts@examplebank.co.in>',
          'Deposit acknowledgement',
          'We acknowledge your deposit of Rs. 10,000.00 in cash to your '
              'savings account XXXX1290 on 04-01-2027.',
        ),
        isNull,
      );
      expect(
        _read(
          'Example Bank <alerts@examplebank.co.in>',
          'Deposit acknowledgement',
          'We acknowledge your deposit of Rs. 25,000.00 to account XXXX1290 '
              'on 04-01-2027. Reference no. 449120.',
        ),
        isNull,
      );
    });
  });

  group('a lien marked on a deposit is never an advice', () {
    test('lien marked, created, placed, released', () {
      for (final (subject, body) in [
        (
          'Lien marked on your deposit',
          'A lien of Rs. 58,000.00 has been marked on your fixed deposit '
              'XXXXXXXX5521 as security for your overdraft. The deposit '
              'cannot be closed while the lien is active.',
        ),
        (
          'Lien created',
          'Lien created on FD XXXX1290 for AED 100,000.00 towards your '
              'credit card limit. Your deposit stays active.',
        ),
        (
          'Your term deposit',
          'We have marked a lien on your term deposit ****5510 of AED '
              '50,000.00 against your bank guarantee.',
        ),
        (
          'Lien released',
          'The lien on your fixed deposit XXXX4471 of Rs. 2,00,000.00 has '
              'been released. Your deposit is now free.',
        ),
      ]) {
        expect(
          _read('Example Bank <alerts@examplebank.co.in>', subject, body),
          isNull,
          reason: subject,
        );
      }
    });

    test('guard: an opening that says no lien is marked', () {
      final a = _read(
        'Example Bank <alerts@examplebank.co.in>',
        'Fixed deposit opened',
        'Your fixed deposit has been opened.\n'
            'Deposit No: XXXX6650\n'
            'Amount: Rs. 80,000.00\n'
            'Maturity date: 10-01-2028\n'
            'No lien marked on this deposit.\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.last4, '6650');
    });
  });

  group('field classes', () {
    test('a maturity amount with an aside in brackets', () {
      final a = _read(
        'Example Bank UAE <alerts@examplebank.ae>',
        'Fixed Deposit matured',
        'Your Fixed Deposit XXXXXXXXX7104 has matured on 4 Jan 2027. AED '
            '52,140.00 (principal AED 50,000.00 plus profit) has been '
            'credited to your current account.',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.principalMinor, 5000000);
      expect(a.maturityAmountMinor, 5214000);
      final b = _read(
        'Example Bank <alerts@examplebank.co.in>',
        'FD matured',
        'Your FD XXXX3390 has matured on 05-01-2027. Rs 1,07,350.00 '
            '(including interest of Rs 7,350.00) has been paid to your '
            'savings account.',
      )!;
      expect(b.maturityAmountMinor, 10735000);
      // The interest in the aside is never the principal.
      expect(b.principalMinor, isNot(735000));
    });

    test('"Due Amount" and "Amount due on maturity"', () {
      final a = _read(
        'Example Bank <alerts@examplebank.co.in>',
        'Deposit opened',
        'Your cumulative term deposit has been opened.\n'
            'Deposit A/c No: 77100223401\n'
            'Deposit Amount: Rs.2,00,000.00\n'
            'Date of Deposit: 05/01/2027\n'
            'Due Date: 05/01/2029\n'
            'Due Amount: Rs.2,29,880.00\n',
      )!;
      expect(a.maturityAmountMinor, 22988000);
      expect(_iso(a.maturesOn), '2029-01-05');
      final b = _read(
        'Example Bank <alerts@examplebank.co.in>',
        'Deposit opened',
        'Your fixed deposit has been opened.\n'
            'Deposit No: 77100223555\n'
            'Principal: Rs.1,00,000.00\n'
            'Maturity date: 06/01/2028\n'
            'Amount due on maturity: Rs.1,07,100.00\n',
      )!;
      expect(b.maturityAmountMinor, 10710000);
      expect(b.principalMinor, 10000000);
    });

    test('"has matured today, <date>" and "matured yesterday (<date>)"', () {
      final a = _read(
        'Example SFB <alerts@examplesfb.com>',
        'Your FD has matured',
        'Your FD 61009900112233 has matured today, 9 January 2027.\n'
            'Amount invested : Rs. 50,000.00\n'
            'Maturity amount : Rs. 54,100.00\n'
            'The amount has been credited to your savings account.\n',
      )!;
      expect(_iso(a.maturesOn), '2027-01-09');
      final b = _read(
        'Example SFB <alerts@examplesfb.com>',
        'Your FD has matured',
        'Your FD 61009900114455 matured yesterday (08-01-2027) and Rs. '
            '54,100.00 has been credited to your savings account.',
      )!;
      expect(_iso(b.maturesOn), '2027-01-08');
    });

    test('"Open Date" and "Date open" labels', () {
      final a = _read(
        'Example Bank <alerts@examplebank.co.in>',
        'Term Deposit Advice',
        'TERM DEPOSIT ADVICE\nA term deposit has been opened as per details '
            'below:\n'
            'A/c No.        : 93330004417712\n'
            'Principal      : Rs. 3,00,000.00\n'
            'ROI            : 6.70 %\n'
            'Open Date      : 07-01-2027\n'
            'Maturity Date  : 07-07-2028\n',
      )!;
      expect(_iso(a.startOn), '2027-01-07');
      final b = _read(
        'Example Bank <alerts@examplebank.co.in>',
        'Term Deposit Advice',
        'A term deposit has been opened.\n'
            'A/c No.   : 93330004417799\n'
            'Principal : Rs. 3,00,000.00\n'
            'Date Open : 08-01-2027\n'
            'Maturity Date : 08-07-2028\n',
      )!;
      expect(_iso(b.startOn), '2027-01-08');
    });

    test('a text message: "opened / booked for Rs. ... on <date>"', () {
      final a = _read(
        'Example Bank <alerts@examplebank.co.in>',
        'FD booked',
        'Dear Customer, FD XXXX1123 booked for Rs.1,00,000.00 on 02-01-2027 '
            '@ 7.10% for 400 days, maturity 06-02-2028. -Example Bank',
      )!;
      expect(_iso(a.startOn), '2027-01-02');
      expect(_iso(a.maturesOn), '2028-02-06');
      final b = _read(
        'Example Bank <alerts@examplebank.co.in>',
        'FD opened',
        'Dear Customer, FD A/c XXXXXXX4402 opened for INR 2,50,000.00 on '
            '05/01/2027 @ 6.90%, maturity 05/01/2028.',
      )!;
      expect(_iso(b.startOn), '2027-01-05');
    });

    test('a "Currency" label above a bare amount', () {
      final a = _read(
        'Example Bank UAE <alerts@examplebank.ae>',
        'Fixed deposit confirmation',
        'Your fixed deposit is confirmed.\n'
            'Account number   : ****7781\n'
            'Deposit currency : USD\n'
            'Principal        : 30,000.00\n'
            'Rate             : 4.40%\n'
            'Booking date     : 6 January 2027\n'
            'Maturity date    : 6 July 2027\n',
      )!;
      expect(a.currency, 'USD');
      expect(a.principalMinor, 3000000);
      final b = _read(
        'Example Bank UAE <alerts@examplebank.ae>',
        'Fixed deposit confirmation',
        'Your fixed deposit is confirmed.\n'
            'Account number : ****7782\n'
            'Currency       : USD\n'
            'Principal      : USD 30,000.00\n'
            'Maturity date  : 6 July 2027\n',
      )!;
      expect(b.currency, 'USD');
    });

    test('guard: an amount with its own currency beats the label', () {
      final a = _read(
        'Example Bank UAE <alerts@examplebank.ae>',
        'Fixed deposit confirmation',
        'Your fixed deposit is confirmed.\n'
            'Account number : ****7783\n'
            'Currency       : USD\n'
            'Principal      : AED 30,000.00\n'
            'Maturity date  : 6 July 2027\n',
      )!;
      expect(a.currency, 'AED');
      // A currency the label names only in words is not taken.
      final b = _read(
        'Example Bank UAE <alerts@examplebank.ae>',
        'Fixed deposit confirmation',
        'Your fixed deposit is confirmed.\n'
            'Account number : ****7784\n'
            'Currency       : as per your account\n'
            'Principal      : 30,000.00\n'
            'Maturity date  : 6 July 2027\n',
      )!;
      expect(b.currency, 'AED');
    });

    test('guard: a bare "Date" is the opening day only inside the table', () {
      // Outside the field table (a line on its own after a blank) it is
      // the advice's own date: never taken.
      final a = _read(
        'Example Bank <alerts@examplebank.co.in>',
        'Fixed deposit opened',
        'Date: 03/01/2027\n\n'
            'Dear Customer, your fixed deposit has been opened. Please keep '
            'this advice for your records.\n\n'
            'Deposit No.   : XXXX6602\n'
            'Amount        : Rs. 40,000.00\n'
            'Maturity date : 08/01/2028\n',
      )!;
      expect(a.startOn, isNull);
      // A "Date" after the maturity is never a start.
      final b = _read(
        'Example Bank <alerts@examplebank.co.in>',
        'Fixed deposit opened',
        'Your fixed deposit has been opened.\n'
            'Deposit No.   : XXXX6603\n'
            'Amount        : Rs. 40,000.00\n'
            'Date          : 09/01/2028\n'
            'Maturity date : 08/01/2028\n',
      )!;
      expect(b.startOn, isNull);
    });
  });
  group('a label that goes on over the next line', () {
    test('"Amount" over "credited INR..." is the amount paid out', () {
      final a = _read(
        'Example SFB <alerts@examplesfb.co.in>',
        'Deposit closed',
        'Dear Customer,\n\n'
            'Your deposit has been closed before maturity as per your '
            'request.\n\n'
            'Deposit No.        xxxxxx4471\n'
            'Principal amount   INR42,000.00\n'
            'Date of deposit    2026-03-02\n'
            'Contracted rate    7.25%\n'
            'Applicable rate\n'
            'after penalty      6.25%\n'
            'Closure date       2026-12-01\n'
            'Amount\n'
            'credited           INR43,510.40\n',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.principalMinor, 4200000);
      // The rate after a penalty is no rate of the deposit.
      expect(a.rateBps, 725);
      expect(_iso(a.startOn), '2026-03-02');
      expect(a.maturityAmountMinor, 4351040);
      expect(a.last4, '4471');
    });

    test('"Total amount" over "paid out" and "Maturity" over "amount"', () {
      final a = _read(
        'Example SFB <alerts@examplesfb.co.in>',
        'Deposit matured',
        'Your fixed deposit has matured and the proceeds have been paid.\n\n'
            'Deposit No.     xxxxxx4472\n'
            'Principal       INR30,000.00\n'
            'Rate            7.10%\n'
            'Start date      2025-12-01\n'
            'Maturity date   2026-12-01\n'
            'Total amount\n'
            'paid out        INR32,130.00\n',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.principalMinor, 3000000);
      expect(a.maturityAmountMinor, 3213000);
      final b = _read(
        'Example SFB <alerts@examplesfb.co.in>',
        'Fixed deposit opened',
        'Your fixed deposit has been opened.\n\n'
            'Deposit No.      xxxxxx4473\n'
            'Principal        INR25,000.00\n'
            'Rate             7.00%\n'
            'Start date       2026-12-01\n'
            'Maturity date    2027-12-01\n'
            'Maturity\n'
            'amount           INR26,795.00\n',
      )!;
      expect(b.kind, DepositAdviceKind.opened);
      expect(b.principalMinor, 2500000);
      expect(b.maturityAmountMinor, 2679500);
    });

    test('guard: a penalty or a penal interest over the next line', () {
      final a = _read(
        'Example SFB <alerts@examplesfb.co.in>',
        'Deposit closed',
        'Your deposit has been closed before maturity as per your '
            'request.\n\n'
            'Deposit No.        xxxxxx4475\n'
            'Principal amount   INR42,000.00\n'
            'Contracted rate    7.25%\n'
            'Applicable rate\n'
            'after penalty 6.25%\n'
            'Penal\n'
            'interest           INR410.00\n'
            'Closure date       2026-12-01\n',
      )!;
      expect(a.rateBps, 725);
      expect(a.principalMinor, 4200000);
      expect(a.maturityAmountMinor, isNull);
    });
  });

  group('the rate the deposit earns, on lines of their own', () {
    test('"Effective rate of interest" after a card rate', () {
      final a = _read(
        'Example Bank <alerts@examplebank.co.in>',
        'Fixed deposit opened',
        'Your fixed deposit has been opened.\n'
            'Deposit No. XXXX5521\n'
            'Amount Rs. 60,000.00\n'
            'Card rate 7.00%\n'
            'Effective rate of interest 7.50%\n'
            'Maturity date 01/12/2027\n',
      )!;
      expect(a.rateBps, 750);
      expect(a.principalMinor, 6000000);
      expect(_iso(a.maturityDate), '2027-12-01');
    });

    test('"Final rate" after a base rate, "Offered rate" before an after '
        'tax rate', () {
      final a = _read(
        'Example Bank <alerts@examplebank.co.in>',
        'Fixed deposit opened',
        'Your fixed deposit has been opened.\n'
            'Deposit No. XXXX5522\n'
            'Amount Rs. 60,000.00\n'
            'Base rate 6.80%\n'
            'Final rate 7.30%\n'
            'Maturity date 01/12/2027\n',
      )!;
      expect(a.rateBps, 730);
      final b = _read(
        'Example Bank <alerts@examplebank.co.in>',
        'Fixed deposit opened',
        'Your fixed deposit has been opened.\n'
            'Deposit No. XXXX5523\n'
            'Amount Rs. 60,000.00\n'
            'Offered rate 7.40%\n'
            'Rate after TDS 6.66%\n'
            'Maturity date 01/12/2027\n',
      )!;
      expect(b.rateBps, 740);
    });

    test('guard: an "effective rate after penalty" is no rate', () {
      final a = _read(
        'Example Bank <alerts@examplebank.co.in>',
        'Deposit closed',
        'Your fixed deposit has been closed before maturity at your '
            'request.\n'
            'Deposit No. XXXX5525\n'
            'Amount Rs. 60,000.00\n'
            'Contracted rate 7.25%\n'
            'Effective rate after penalty 6.25%\n'
            'Closure date 01/12/2026\n',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.rateBps, 725);
    });
  });

  group('plain text advices wrapped in HTML', () {
    test('a column table in "<br>" lines reads as in plain text', () {
      final a = _read(
        'Mashreq <deposits@mashreq.com>',
        'Deposit renewed',
        '<html><body><p>Hello,<br>\n<br>\n'
            'Your deposit has been renewed.<br>\n<br>\n'
            'Deposit number   Product          Renewed amount  Interest '
            'rate   Renewal date    Maturity date<br>\n'
            '${'-' * 96}<br>\n'
            'XXXXXXXXX0612    Fixed Deposit    AED 40,000.00   3.25%       '
            '    05 Jan, 2027    05APR2028<br>\n<br>\n'
            'Regards,<br>\nMashreq</p></body></html>',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(a.principalMinor, 4000000);
      expect(a.rateBps, 325);
      expect(_iso(a.startOn), '2027-01-05');
      expect(_iso(a.maturityDate), '2028-04-05');
      expect(a.last4, '0612');
    });

    test('labels and values on "<div>" lines of their own', () {
      final a = _read(
        'Example Bank <alerts@examplebank.co.in>',
        'Fixed deposit opened',
        '<div>Your fixed deposit has been opened.</div>\n'
            '<div>Deposit No.</div>\n<div>XXXX5524</div>\n'
            '<div>Principal</div>\n<div>Rs. 50,000.00</div>\n'
            '<div>Maturity date: 01/12/2027</div>',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 5000000);
      expect(a.last4, '5524');
      expect(_iso(a.maturityDate), '2027-12-01');
    });

    test('a label broken over two paragraphs in a mail with a table', () {
      final a = _read(
        'Example SFB <alerts@examplesfb.co.in>',
        'Deposit closed',
        '<html><body>\n'
            '<p>Your deposit has been closed before maturity as per your '
            'request.</p>\n'
            '<p>Deposit No.        xxxxxx4474</p>\n'
            '<p>Principal amount   INR42,000.00</p>\n'
            '<p>Date of deposit    2026-03-02</p>\n'
            '<p>Contracted rate    7.25%</p>\n'
            '<p>Closure date       2026-12-01</p>\n'
            '<p>Amount</p>\n'
            '<p>credited           INR43,510.40</p>\n'
            '<table><tr><td>Registered office</td><td>Example Road, '
            'Mumbai</td></tr></table>\n'
            '</body></html>',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.principalMinor, 4200000);
      expect(a.maturityAmountMinor, 4351040);
      expect(a.last4, '4474');
    });
  });
}
