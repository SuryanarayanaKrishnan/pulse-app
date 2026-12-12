import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/bank_email.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/core/engine/types.dart';

/// Muse #268 and #270: offers that quote a purchase or a credit must never
/// book money, and real alerts next to them still must. All text synthetic.
void main() {
  final at = DateTime.utc(2026, 12, 12, 8);
  ParsedTransaction? sms(String sender, String text) =>
      defaultParserRegistry.parse(text, sender: sender, receivedAt: at);
  ParsedTransaction? email(String from, String subject, String body) {
    final text = BankEmail(
      id: 'x',
      from: from,
      subject: subject,
      receivedAt: at,
      body: body,
    ).alertText;
    if (isOtpMessage(text)) return null;
    return defaultParserRegistry.parse(text, sender: from, receivedAt: at);
  }

  group('offers book nothing', () {
    final ads = <String, ParsedTransaction? Function()>{
      '#268 EI convert to EMI': () => sms(
        'EmiratesIslamic',
        'Convert your AED 2,000 purchase to 0% EMI over 12 months. Reply YES. Emirates Islamic.',
      ),
      '#270 reopened: spend and get cashback (SMS)': () => sms(
        'ENBD',
        'Spend AED 500 at Carrefour this weekend and get AED 50 cashback credited to your card ending 1234. Offer valid till 31 Mar.',
      ),
      '#270 reopened: earn cashback when you spend (email)': () => email(
        'alerts@emiratesnbd.com',
        'Earn AED 500 cashback this month',
        'Spend AED 2,000 with your card ending 1234 and AED 500 cashback will be credited to your account. Offer valid until 31 March.',
      ),
      'spend-and-get at a shop': () => sms(
        'ADCB',
        'Spend AED 1,500 at IKEA with your ADCB card ending 4321 and get AED 300 back as cashback.',
      ),
      'shop for and it will be credited': () => sms(
        'Mashreq',
        'Shop for AED 10,000 or more on your Mashreq card ending 9988 this month and AED 1,000 will be credited to your card.',
      ),
      // Muse #309 rebase: greeting before the condition (1/36 on main).
      '#270 greeting then spend, will be credited (email)': () => email(
        'alerts@emiratesnbd.com',
        'Earn AED 500 cashback this month',
        'Dear customer, spend AED 2,000 with your card ending 1234 and AED 500 cashback will be credited to your account. Offer valid until 31 March. Unsubscribe',
      ),
      'future credit, no condition stated': () => sms(
        'FAB',
        'AED 75.00 cashback will be credited to your card ending 1234 within 30 days.',
      ),
      'shop and receive cashback': () => sms(
        'Mashreq',
        'Shop for AED 300 this week and receive AED 30 cashback on your card ending 1234.',
      ),
      'earn, spend, credited next month': () => sms(
        'FAB',
        'Earn AED 200 cashback: spend AED 1,000 on dining with card XXXX4321 before 31 Dec. Cashback credited next month.',
      ),
      'use your card and receive': () => sms(
        'RAKBANK',
        'Use your RAKBANK card ending 1234 for AED 750 at noon.com and receive AED 75 credited to your card within 30 days.',
      ),
      'transact to enjoy': () => sms(
        'DIB',
        'Make transactions worth AED 3,000 on card ending 7712 to enjoy AED 150 cashback. T and C.',
      ),
      '#270.1 ENBD EMI conversion': () => sms(
        'ENBD',
        'Convert your purchase of AED 1,200.00 at IKEA into easy monthly instalments of AED 100 for 12 months. Reply EMI to convert.',
      ),
      '#270.2 FAB EMI email': () => email(
        'alerts@bankfab.com',
        'Convert to EMI at 0%',
        'Convert your purchase of AED 3,499.00 at Sharaf DG on card ending 1234 into 12 instalments of AED 291.58. Click here to convert.',
      ),
      '#270.3 ENBD prize draw': () => sms(
        'ENBD',
        'Win AED 100,000! Every purchase of AED 100 with your card ending 1234 earns one entry into the draw.',
      ),
      '#270.4 ADCB pre-approved loan': () => sms(
        'ADCB',
        'You are eligible for a pre-approved loan of AED 80,000 at 5.99%. The amount will be credited to your account ending 5678 on approval.',
      ),
      '#270.5 Mashreq conditional cashback': () => sms(
        'Mashreq',
        'Cashback of AED 32.50 will be credited to your card ending 1234 if you spend AED 1,000 this month.',
      ),
      // Muse's further variants on #274.
      'split into instalments': () => sms(
        'ENBD',
        'Split your AED 1,200 purchase into 12 instalments of AED 100. Tap to activate.',
      ),
      'pay in easy instalments': () => sms(
        'ENBD',
        'Pay your AED 1,200 purchase in easy instalments of AED 100.',
      ),
      'cashback when you spend': () => sms(
        'Mashreq',
        'Cashback of AED 32.50 will be credited to your card ending 1234 when you spend AED 1,000 this month.',
      ),
      'eligible for personal finance': () => sms(
        'ADCB',
        'Your card ending 1234 is eligible for AED 80,000 personal finance. Amount credited on approval.',
      ),
      'offer on its own lines': () => sms(
        'EmiratesIslamic',
        'Convert your AED 2,000 purchase to 0% EMI\nReply YES\nEmirates Islamic',
      ),
    };
    for (final e in ads.entries) {
      test(e.key, () => expect(e.value(), isNull));
    }
  });

  group('real money next to them still books', () {
    test('earned cashback credit', () {
      final t = sms(
        'Mashreq',
        'Cashback of AED 32.50 has been credited to your card ending 1234.',
      );
      expect(t, isNotNull);
      expect(t!.amountMinor, 3250);
    });

    test('earned cashback (past tense) still books', () {
      final t = sms(
        'ENBD',
        'You earned AED 50.00 cashback. AED 50.00 has been credited to your card ending 1234.',
      );
      expect(t?.amountMinor, 5000);
      expect(t?.direction, Direction.credit);
    });

    test('real purchase with a future-cashback footer books the purchase', () {
      final t = sms(
        'ENBD',
        'Purchase of AED 450.00 with Credit Card ending 1234 at SHARAF DG, DUBAI. Cashback will be credited next month.',
      );
      expect(t?.amountMinor, 45000);
      expect(t?.direction, Direction.debit);
    });

    test('a real purchase', () {
      final t = sms(
        'ENBD',
        'Purchase of AED 1,200.00 with Credit Card ending 1234 at IKEA, DUBAI.',
      );
      expect(t?.amountMinor, 120000);
    });

    test('a real purchase that mentions instalment plans in its footer is not caught by "convert"', () {
      final t = sms(
        'ENBD',
        'Purchase of AED 450.00 with Credit Card ending 1234 at SHARAF DG, DUBAI. Avl Cr. Limit is AED 9,550.00',
      );
      expect(t?.amountMinor, 45000);
    });

    test('a real loan disbursement credit still books', () {
      final t = sms(
        'ADCB',
        'Your account ending 5678 has been credited with AED 80,000.00 (loan disbursement).',
      );
      expect(t, isNotNull);
    });
  });

  group(
    'a real alert with an offer footer books the alert only (Muse on #274)',
    () {
      test('purchase plus EMI footer', () {
        final t = sms(
          'ENBD',
          'Purchase of AED 450.00 with Credit Card ending 1234 at SHARAF DG, DUBAI. Convert this purchase to 0% EMI over 12 months: reply EMI.',
        );
        expect(t?.amountMinor, 45000);
        expect(t?.direction, Direction.debit);
        expect(t?.merchantRaw, contains('SHARAF DG'));
      });

      test('purchase plus pre-approved limit footer', () {
        final t = sms(
          'ENBD',
          'Purchase of AED 120.00 with Credit Card ending 1234 at NOON.COM. You are eligible for a pre-approved limit increase to AED 40,000.',
        );
        expect(t?.amountMinor, 12000);
        expect(t?.direction, Direction.debit);
      });

      test('cashback credit plus prize draw footer', () {
        final t = sms(
          'Mashreq',
          'Cashback of AED 32.50 has been credited to your card ending 1234. Win AED 100,000 in our grand draw.',
        );
        expect(t?.amountMinor, 3250);
        expect(t?.direction, Direction.credit);
      });

      test('footer on its own line', () {
        final t = sms(
          'ENBD',
          'Purchase of AED 450.00 with Credit Card ending 1234 at SHARAF DG, DUBAI\nConvert this purchase to 0% EMI: reply EMI',
        );
        expect(t?.amountMinor, 45000);
      });

      test('the quoted-purchase EMI ad still books nothing', () {
        expect(
          sms(
            'ENBD',
            'Convert your purchase of AED 1,200.00 at IKEA into easy monthly instalments of AED 100 for 12 months. Reply EMI to convert.',
          ),
          isNull,
        );
      });
    },
  );

  // From Muse's #286 (stacked on this branch), ported here: Muse's measured review of #274: the offer gate rejected every genuine
  // alert carrying a promo footer (0/13 booked; 11/13 on main). Banks do
  // append these footers, so a completed alert must book at its own
  // amount/direction whatever the footer offers. Synthetic only.
  group('real alert with a promo footer still books', () {
    final cases = <String, (ParsedTransaction? Function(), int, Direction)>{
      'purchase + EMI footer': (
        () => sms(
          'ENBD',
          'Purchase of AED 450.00 with Credit Card ending 1234 at SHARAF DG, DUBAI. Convert this purchase into easy monthly instalments of AED 37.50 for 12 months. Reply EMI to convert.',
        ),
        45000,
        Direction.debit,
      ),
      'purchase + win footer': (
        () => sms(
          'Mashreq',
          'Purchase of AED 120.00 with Credit Card ending 1234 at CARREFOUR, DUBAI. Win AED 100,000! Every purchase earns one entry into the draw.',
        ),
        12000,
        Direction.debit,
      ),
      'purchase + pre-approved footer': (
        () => sms(
          'ADCB',
          'Purchase of AED 89.50 with Credit Card ending 1234 at TALABAT, DUBAI. You are pre-approved for a personal loan of AED 80,000.',
        ),
        8950,
        Direction.debit,
      ),
      'purchase + if-you-spend footer': (
        () => sms(
          'FAB',
          'Purchase of AED 200.00 with Credit Card ending 1234 at NOON.COM, DUBAI. Cashback of AED 20.00 will be credited if you spend AED 1,000 this month.',
        ),
        20000,
        Direction.debit,
      ),
      'cashback credited + EMI footer': (
        () => sms(
          'ENBD',
          'Cashback of AED 32.50 has been credited to your card ending 1234. Convert your purchases into instalments. Reply EMI to convert.',
        ),
        3250,
        Direction.credit,
      ),
      'cashback credited + win footer': (
        () => sms(
          'Mashreq',
          'Cashback of AED 45.00 has been credited to your card ending 1234. Win AED 50,000 in the monthly draw!',
        ),
        4500,
        Direction.credit,
      ),
      'purchase + eligible limit footer': (
        () => sms(
          'ADCB',
          'Purchase of AED 310.00 with Credit Card ending 1234 at IKEA, DUBAI. You are eligible for a limit increase to AED 40,000. Reply YES to accept.',
        ),
        31000,
        Direction.debit,
      ),
      'refund + EMI footer': (
        () => sms(
          'ENBD',
          'Refund of AED 120.00 to your card ending 1234 from NOON.COM. Convert purchases above AED 500 to 0% EMI for 6 months.',
        ),
        12000,
        Direction.credit,
      ),
      'email purchase + EMI footer': (
        () => email(
          'alerts@emiratesnbd.com',
          'Purchase alert',
          'Purchase of AED 450.00 with Credit Card ending 1234 at SHARAF DG, DUBAI. Convert this purchase into 12 instalments. Reply EMI to convert.',
        ),
        45000,
        Direction.debit,
      ),
      'email cashback credited + pre-approved footer': (
        () => email(
          'alerts@mashreq.com',
          'Cashback credited',
          'Cashback of AED 32.50 has been credited to your card ending 1234. You are pre-approved for a loan of AED 150,000, credited on approval.',
        ),
        3250,
        Direction.credit,
      ),
      'thank-you purchase + EMI footer': (
        () => sms(
          'ADCB',
          'Thank you for using your ADCB Credit Card ending with 1234 for AED 75.50 at SPINNEYS. Convert this purchase into easy monthly instalments. Reply EMI to convert.',
        ),
        7550,
        Direction.debit,
      ),
      'salary credited + pre-approved footer': (
        () => sms(
          'ADCB',
          'Your account ending 5678 has been credited with AED 15,000.00 (salary). You are pre-approved for a personal loan of AED 150,000. Apply now.',
        ),
        1500000,
        Direction.credit,
      ),
      'purchase + reply YES footer': (
        () => sms(
          'EmiratesIslamic',
          'Purchase of AED 600.00 with Credit Card ending 1234 at AMAZON.AE, DUBAI. Reply YES to convert this purchase to a monthly plan.',
        ),
        60000,
        Direction.debit,
      ),
    };
    for (final e in cases.entries) {
      test(e.key, () {
        final t = e.value.$1();
        expect(t, isNotNull, reason: e.key);
        expect(t!.amountMinor, e.value.$2, reason: e.key);
        expect(t.direction, e.value.$3, reason: e.key);
      });
    }
  });
}
