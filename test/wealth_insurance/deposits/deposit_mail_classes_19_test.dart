import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/deposit_mail.dart';

/// FD advice classes from the nineteenth unseen batch (#761), written as
/// fresh variants in new wording (not copies of the batch): bilingual
/// labels with the native words before or after the English ones; a
/// maturity credit text ("credited to a/c XX.. towards maturity of
/// deposit ****.."); a "Deposit of Rs X in FD **** created on" text;
/// early closure payouts ("Amount paid to your account", "is on its way");
/// a chat card's "You got"; one-line pre-maturity payout notices; a
/// company deposit's "matures soon, renew" mail over its own field block.
/// Each class has an overreach guard. Synthetic only: made-up names,
/// numbers and amounts.

DepositAdvice? _read(String from, String subject, String body) =>
    detectDepositAdvice(from: from, subject: subject, body: body);

void main() {
  group('bilingual labels: the English words, whichever side', () {
    test('native label first, a line in another script above', () {
      final a = _read(
        'Bank of Baroda <info@bankofbaroda.co.in>',
        'Term Deposit opened / सावधि जमा खोली गई',
        'તમારી ફિક્સ્ડ ડિપોઝિટની વિગતો નીચે છે.\n'
            'Dear Customer, a term deposit has been opened in your name.\n'
            '\n'
            'जमा खाता / Deposit A/c : 600122337781\n'
            'राशि / Amount : ₹3,50,000.00\n'
            'ब्याज दर / ROI : 6.90%\n'
            'आरंभ तिथि / Start date : 02.03.2027\n'
            'परिपक्वता तिथि / Maturity date : 02.03.2029\n'
            'परिपक्वता राशि / Maturity value : ₹4,01,512.40\n'
            '\n'
            'Bank of Baroda',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 35000000);
      expect(a.rateBps, 690);
      expect(a.startOn, CalDate(2027, 3, 2));
      expect(a.maturesOn, CalDate(2029, 3, 2));
      expect(a.maturityAmountMinor, 40151240);
      expect(a.last4, '7781');
    });

    test('English label first, the native words after it', () {
      final a = _read(
        'Canara Bank <alerts@canarabank.com>',
        'Fixed deposit opened',
        'Dear Customer, your fixed deposit has been opened.\n'
            'Deposit No / ঠিক নম্বর : 110099884452\n'
            'Amount / राशि : ₹75,000.00\n'
            'ROI (வட்டி விகிதம்) : 7.10%\n'
            'Maturity date / परिपक्वता तिथि : 15 Jun 2028\n',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 7500000);
      expect(a.rateBps, 710);
      expect(a.maturesOn, CalDate(2028, 6, 15));
      expect(a.last4, '4452');
    });

    test('guard: a bilingual savings account welcome is no deposit', () {
      expect(
        _read(
          'Punjab National Bank <alerts@pnb.co.in>',
          'Account opened / खाता खोला गया',
          'Dear Customer, your savings account has been opened.\n'
              'खाता / Account No : 803700001234\n'
              'शेष / Balance : ₹10,000.00\n',
        ),
        isNull,
      );
    });
  });

  group('maturity credit text: the deposit after "towards"', () {
    test('"credited to a/c XX.. towards maturity of FD ****.."', () {
      final a = _read(
        'AD-IOBCHN-S',
        '',
        'Indian Overseas Bank: Rs 61,250.00 credited to a/c XX1188 towards '
            'maturity of FD ********2241.',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.maturityAmountMinor, 6125000);
      expect(a.last4, '2241');
      expect(a.currency, 'INR');
    });

    test('guard: "will be credited ... towards maturity" is no payout', () {
      final a = _read(
        'AD-IOBCHN-S',
        '',
        'Indian Overseas Bank: Rs 61,250.00 will be credited to a/c XX1188 '
            'towards maturity of FD ********2241 on 04-May-2027.',
      );
      expect(a?.kind, isNot(DepositAdviceKind.matured));
    });
  });

  group('"Deposit of Rs X in FD **** created on" text', () {
    test('an opening with its start, rate and maturity', () {
      final a = _read(
        'VM-UNIONB-S',
        '',
        'Deposit of Rs 1,25,000.00 in FD ******7310 created on 05/02/2027, '
            'ROI 6.75%, maturity 05/02/2028. -Union Bank of India',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 12500000);
      expect(a.rateBps, 675);
      expect(a.startOn, CalDate(2027, 2, 5));
      expect(a.maturesOn, CalDate(2028, 2, 5));
      expect(a.last4, '7310');
    });

    test('guard: "to be created on" is no opening yet', () {
      expect(
        _read(
          'VM-UNIONB-S',
          '',
          'Your request for a deposit of Rs 1,25,000.00 in FD ******7310 '
              'is to be created on 05/02/2027 once funds are realised. '
              '-Union Bank of India',
        )?.kind,
        isNot(DepositAdviceKind.opened),
      );
    });
  });

  group('early closure payouts: the amount paid out', () {
    test('"Amount paid to your account" is the payout', () {
      final a = _read(
        'Emirates NBD <noreply@emiratesnbd.com>',
        'Deposit closed early',
        'Dear Customer,\n\nYour fixed deposit 1022334455667 has been closed '
            'before maturity on 03 Mar 2027 as requested.\n\n'
            'Deposit amount: AED 120,000.00\n'
            'Amount paid to your account: AED 121,845.50\n',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.principalMinor, 12000000);
      expect(a.maturityAmountMinor, 12184550);
      expect(a.last4, '5667');
    });

    test('guard: "Amount credited to your account" over an account number '
        'is the account, never a payout or the deposit', () {
      final a = _read(
        'Emirates NBD <noreply@emiratesnbd.com>',
        'Deposit closed early',
        'Your fixed deposit 1022334455667 has been closed before maturity '
            'on 03 Mar 2027.\n'
            'Deposit amount: AED 120,000.00\n'
            'Amount credited to your account: XXXX4521\n',
      )!;
      expect(a.maturityAmountMinor, isNull);
      expect(a.last4, '5667');
    });

    test('a digest item: "₹X is on its way to your bank account"', () {
      final a = _read(
        'Notification summary <digest@device.local>',
        'Notification summary',
        'Upstox · FD with Shriram Finance Limited (••4410) closed early. '
            '₹1,40,220.10 is on its way to your bank account.\n'
            '\n'
            'Other notifications:\n'
            'Swiggy · ₹120 off on your next order\n'
            'Jio · Recharge of ₹299 successful\n',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.maturityAmountMinor, 14022010);
      expect(a.last4, '4410');
      // No other item's figure is the amount placed.
      expect(a.principalMinor, isNot(anyOf(12000, 29900)));
    });

    test('guard: a middle-dot line in an advice is no digest item', () {
      final a = _read(
        'HDFC Bank <alerts@hdfcbank.net>',
        'Fixed Deposit closed',
        'HDFC Bank · Fixed Deposits\n'
            'Your fixed deposit 50100223344 has been closed prematurely.\n'
            'Principal : Rs 2,00,000.00\n'
            'Net amount credited : Rs 2,04,110.00\n',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.principalMinor, 20000000);
      expect(a.maturityAmountMinor, 20411000);
    });
  });

  group('a chat card\'s "You got"', () {
    test('"Invested" over "You got" on a matured FD', () {
      final a = _read(
        'Stable Money (WhatsApp) <+91 90000 11122>',
        '',
        'Hello 👋\n\nYour FD with *Unity Small Finance Bank* has matured '
            'today (12 April 2027) 🎉\n\n'
            'Invested: ₹50,000\n'
            'You got: *₹55,480.25*\n'
            'FD no: ••••6620\n',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.principalMinor, 5000000);
      expect(a.maturityAmountMinor, 5548025);
      expect(a.last4, '6620');
    });

    test('guard: "You got" cashback is no deposit', () {
      expect(
        _read(
          'PayApp (WhatsApp) <+91 90000 11122>',
          '',
          'You got: ₹250 cashback on your bill payment 🎉',
        ),
        isNull,
      );
    });
  });

  group('one-line pre-maturity payout notices', () {
    test('"FD XX.. for Rs.X matures on .. Proceeds will be credited"', () {
      final a = _read(
        'JK-KOTAKB-S',
        '',
        'FD XX7720 for Rs.85000.00 matures on 14-Jun-2027. Proceeds will be '
            'credited to your SB a/c. To renew, use the app. -Kotak Bank',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.principalMinor, 8500000);
      expect(a.maturesOn, CalDate(2027, 6, 14));
      expect(a.last4, '7720');
    });

    test('guard: a booking text that also says where proceeds go', () {
      final a = _read(
        'JK-KOTAKB-S',
        '',
        'FD XX7720 for Rs.85000.00 booked successfully. It matures on '
            '14-Jun-2027. Proceeds will be credited to your SB a/c. '
            '-Kotak Bank',
      );
      expect(a?.kind, isNot(DepositAdviceKind.matured));
    });

    test('guard: a reminder with no amount is no notice', () {
      expect(
        _read(
          'JK-KOTAKB-S',
          '',
          'Your FD XX7720 matures on 14-Jun-2027. Proceeds will be credited '
              'to your SB a/c. -Kotak Bank',
        )?.kind,
        isNot(DepositAdviceKind.opened),
      );
    });
  });

  group('company deposit "matures soon, renew" over its field block', () {
    const html =
        '<html><body><p>Dear Investor,</p><p>Your fixed deposit is maturing '
        'soon. Renew now and earn an extra 0.30% on renewal.</p><table>'
        '<tr><td>FD Receipt No.</td><td>881200457</td></tr>'
        '<tr><td>Deposit amount</td><td>₹2,40,000.00</td></tr>'
        '<tr><td>Maturity date</td><td>18-04-2027</td></tr>'
        '<tr><td>Maturity amount</td><td>₹2,96,118.75</td></tr></table>'
        '<p>If we receive no renewal instruction, the maturity amount will be '
        'paid to your registered bank account.</p></body></html>';

    test('read as a maturity notice, its extra rate never the rate', () {
      final a = _read(
        'Shriram Finance <deposits@shriramfinance.in>',
        'Your FD matures soon - renew & earn more',
        html,
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.principalMinor, 24000000);
      expect(a.maturesOn, CalDate(2027, 4, 18));
      expect(a.maturityAmountMinor, 29611875);
      expect(a.last4, '0457');
      expect(a.rateBps, isNull);
    });

    test(
      'guard: the same pitch with no deposit of the user\'s is an offer',
      () {
        expect(
          _read(
            'Shriram Finance <deposits@shriramfinance.in>',
            'Your FD matures soon - renew & earn more',
            '<html><body><p>Dear Investor,</p><p>Fixed deposits maturing soon? '
                'Renew now and earn an extra 0.30% on renewal.</p><p>If we '
                'receive no renewal instruction, the maturity amount will be '
                'paid to your registered bank account.</p></body></html>',
          ),
          isNull,
        );
      },
    );

    test('guard: a reminder that only asks to renew stays out', () {
      expect(
        _read(
          'Shriram Finance <deposits@shriramfinance.in>',
          'Reminder: deposit maturity',
          'Your Fixed Deposit 881200457 of ₹2,40,000 will mature on '
              '18/04/2027. Renew now at 8.10% or update your maturity '
              'instructions.',
        ),
        isNull,
      );
    });
  });
}
