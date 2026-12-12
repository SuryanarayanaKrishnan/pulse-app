import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/sms_parser.dart';

/// Wordings no bank template was written for: refunds keep the shop, the
/// generic reader books a bank-like text by its amount, verbs and card, and
/// notices about beneficiaries, limits and due dates book nothing.
/// (sender, text, amount in fils or null for nothing, d/c, shop or null).
const cases = <(String?, String, int?, String, String?)>[
  (
    'ENBD',
    'Refund of AED 120.00 from AMAZON has been credited to your Credit Card ending 1234.',
    12000,
    'c',
    'amazon',
  ),
  (
    'Wio',
    'AED 82.00 refunded to your Wio card ending 0309 by Noon.',
    8200,
    'c',
    'noon',
  ),
  (
    'FAB',
    'Refund from CAREEM of AED 75.00 to your card XXXX4321.',
    7500,
    'c',
    'careem',
  ),
  (
    'ADCB',
    'Refund: AED 39.00 from TALABAT credited to card XXX4321.',
    3900,
    'c',
    'talabat',
  ),
  (
    'Mashreq',
    'A refund of AED 210.00 by IKEA DUBAI FESTIVAL CITY has been processed to your card ending 9988.',
    21000,
    'c',
    'ikea',
  ),
  // fallback, unseen wordings
  (
    'ENBD',
    'Txn alert: AED 64.25 made at CARREFOUR MOE using card ending 1234 on 07 Dec.',
    6425,
    'd',
    'carrefour',
  ),
  (
    'ADCB',
    'Card XXX4321 swiped for AED 118.00 at LULU HYPERMARKET. Avl limit AED 9,882.00',
    11800,
    'd',
    'lulu',
  ),
  (
    'FAB',
    'Avl bal AED 4,410.00 after AED 90.00 POS at ENOC 1043 on card XXXX1234.',
    9000,
    'd',
    'enoc',
  ),
  (
    'Mashreq',
    'You have spent 45.50 AED at STARBUCKS on your card ending 9988.',
    4550,
    'd',
    'starbucks',
  ),
  (
    'DIB',
    'Amount: AED 230.00, Merchant: SPINNEYS, Card: XXXX7712, Status: Approved',
    23000,
    'd',
    'spinneys',
  ),
  (
    'HSBC',
    'HSBC: Transaction of USD 59.99 at NETFLIX.COM approved on card ending 4402.',
    5999,
    'd',
    'netflix',
  ),
  (
    'RAKBANK',
    'You received AED 350.00 from SARA AHMED in a/c XXXX5678.',
    35000,
    'c',
    'sara',
  ),
  (
    'CBD',
    'Card ending 6633 used at NOON.COM for AED 412.00 on 07/12.',
    41200,
    'd',
    'noon',
  ),
  // notices: never book
  (
    'ENBD',
    'Beneficiary RAVI KUMAR has been added. You can now transfer up to AED 5,000 per day.',
    null,
    'd',
    null,
  ),
  (
    'ADCB',
    'You can transfer up to AED 50,000 daily to your new beneficiary from 8 Dec.',
    null,
    'd',
    null,
  ),
  ('FAB', 'Your daily card limit is set to AED 10,000.', null, 'd', null),
  (
    'Mashreq',
    'Pay AED 2,300.00 by 15/12/2026 to avoid a late payment fee on card ending 9988.',
    null,
    'd',
    null,
  ),
  (
    'EI SMS',
    'Your credit limit has been increased to AED 30,000.',
    null,
    'd',
    null,
  ),
  (
    'DIB',
    'New beneficiary SARA added to your account XXXX5678. If this was not you, call 04 609 2222.',
    null,
    'd',
    null,
  ),
];

void main() {
  for (final (s, t, amt, d, m) in cases) {
    test('$s: $t', () {
      final p = defaultParserRegistry.parse(
        t,
        sender: s,
        receivedAt: DateTime.utc(2026, 12, 7),
      );
      if (amt == null) {
        expect(p, isNull);
        return;
      }
      expect(p, isNotNull);
      expect(p!.amountMinor, amt);
      expect(p.direction.name[0], d);
      if (m != null) {
        expect((p.merchantRaw ?? '').toLowerCase(), contains(m));
      }
    });
  }
}
