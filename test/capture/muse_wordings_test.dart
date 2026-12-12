import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dedupe.dart';
import 'package:pulse/core/engine/merchants.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/core/engine/types.dart';

/// Bank text wordings Muse reported as dropped or half-read (issues #256,
/// #257, #258, #259). Synthetic values only.
void main() {
  final cases =
      <
        ({
          String id,
          String sender,
          String text,
          int minor,
          String? merchant,
          String last4,
          Direction dir,
        })
      >[
        // #256: one wording from banks that had no parser, and unknown senders.
        for (final s in ['SIB', 'AlHilalBank', 'DubaiFirst'])
          (
            id: '256-$s',
            sender: s,
            text: 'Purchase of AED 75.00 with credit card ending 1234 at LULU HYPERMARKET, SHARJAH.',
            minor: 7500,
            merchant: 'LULU HYPERMARKET',
            last4: '1234',
            dir: Direction.debit,
          ),
        (
          id: '256-SHREQ',
          sender: 'SHREQ',
          text: 'AED 120.00 has been spent on your Mashreq Credit Card ending 1234 at CARREFOUR MOE. Available limit is AED 9,000.00',
          minor: 12000,
          merchant: 'CARREFOUR MOE',
          last4: '1234',
          dir: Direction.debit,
        ),
        (
          id: '256-EI SMS',
          sender: 'EI SMS',
          text: 'A purchase of AED 64.50 was made on your Emirates Islamic Credit Card ending 1234 at NOON.COM on 12/03/2026.',
          minor: 6450,
          merchant: 'NOON.COM',
          last4: '1234',
          dir: Direction.debit,
        ),
        // #257
        (
          id: '257-mashreq',
          sender: 'Mashreq',
          text: 'Thank you for using Mashreq Cashback Card ending 1234 for AED 85.25 at TALABAT on 12-MAR-2026 13:45. Available Balance is AED 4,000.00.',
          minor: 8525,
          merchant: 'TALABAT',
          last4: '1234',
          dir: Direction.debit,
        ),
        (
          id: '257-adcb',
          sender: 'ADCB',
          text: 'Your debit card XXX1234 linked to acc. XXX5678 was used for AED25.00 on Mar 12 2026 09:30 at SPINNEYS,AE. Avl.Bal AED 3,000.00.',
          minor: 2500,
          merchant: 'SPINNEYS',
          last4: '1234',
          dir: Direction.debit,
        ),
        // #258: Arabic alerts (Emirates NBD house style).
        (
          id: '258-enbd-ar',
          sender: 'EmiratesNBD',
          text: 'تمت عملية شراء بمبلغ AED 45.00 باستخدام البطاقة الائتمانية المنتهية بـ 1234 لدى كارفور في 12/03/2026.',
          minor: 4500,
          merchant: 'كارفور',
          last4: '1234',
          dir: Direction.debit,
        ),
        (
          id: '258-alhilal-ar',
          sender: 'AlHilalBank',
          text: 'عملية شراء بقيمة 75.00 درهم على بطاقتك المنتهية بالرقم 1234 لدى لولو هايبرماركت',
          minor: 7500,
          merchant: 'لولو هايبرماركت',
          last4: '1234',
          dir: Direction.debit,
        ),
        // #259: multi-line blocks: the merchant must be read too.
        (
          id: '259-eib',
          sender: 'EmiratesIslamic',
          text: 'Credit Card Purchase\nCard Ending: 1234\nAt: NOON.COM, DUBAI\nAmount: AED 210.00\nDate: 12/03/2026, 10:15\nAvailable Limit: AED 7,000.00',
          minor: 21000,
          merchant: 'NOON.COM',
          last4: '1234',
          dir: Direction.debit,
        ),
        (
          id: '259-fab',
          sender: 'FAB',
          text: 'Debit Card Purchase\nCard: XXXX1234\nAmount: AED 99.99\nMerchant: CARREFOUR CITY CENTRE\nDate: 12/03/2026 10:15\nAvailable Balance: AED 1,234.00',
          minor: 9999,
          merchant: 'CARREFOUR CITY CENTRE',
          last4: '1234',
          dir: Direction.debit,
        ),
        // #259 follow-up from Muse on #266: FAB's comma-separated block.
        for (final s in ['FAB', 'UNKNOWN'])
          (
            id: '259-fab-commas-$s',
            sender: s,
            text: 'Debit Card Purchase\nDebit, Account XXXX5678, Card XXXX1234, AED 99.99, AMAZON AE DUBAI AE, 12/03/26 11:20\nAvailable Balance AED 6,000.00',
            minor: 9999,
            merchant: 'AMAZON AE DUBAI AE',
            last4: '1234',
            dir: Direction.debit,
          ),
      ];

  for (final c in cases) {
    test(c.id, () {
      final p = defaultParserRegistry.parse(c.text, sender: c.sender);
      expect(p, isNotNull, reason: 'dropped');
      expect(p!.amountMinor, c.minor);
      expect(p.direction, c.dir);
      expect(p.last4, c.last4);
      expect(p.merchantRaw?.trim(), c.merchant);
    });
  }

  group('#258 an Arabic merchant name matches its English descriptor', () {
    test('Carrefour', () {
      expect(merchantScore('كارفور', 'CARREFOUR DUBAI AE'), 100);
      expect(normalizeMerchant('كارفور'), 'Carrefour');
    });
    test('Lulu Hypermarket', () {
      expect(
        merchantScore('لولو هايبرماركت', 'LULU HYPERMARKET SHARJAH'),
        greaterThanOrEqualTo(minMerchantScore),
      );
    });
    test('an unknown Arabic name is left alone', () {
      expect(latinBrands('مطعم الأصدقاء'), 'مطعم الأصدقاء');
      expect(
        merchantScore('مطعم الأصدقاء', 'CARREFOUR DUBAI AE'),
        lessThan(minMerchantScore),
      );
    });
    test('a name inside a longer word is not replaced', () {
      expect(latinBrands('نونو'), 'نونو');
    });
  });

  test('Arabic-Indic digits and درهم read as AED', () {
    final p = defaultParserRegistry.parse(
      'تمت عملية شراء بمبلغ ٤٥٫٠٠ درهم باستخدام البطاقة المنتهية بـ ١٢٣٤ لدى كارفور',
      sender: 'EmiratesNBD',
    );
    expect(p?.amountMinor, 4500);
    expect(p?.currency, 'AED');
    expect(p?.last4, '1234');
  });
}
