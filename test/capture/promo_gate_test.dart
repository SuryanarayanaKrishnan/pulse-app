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

  group('a real alert with an offer footer books the alert only (Muse on #274)', () {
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
  });
}
