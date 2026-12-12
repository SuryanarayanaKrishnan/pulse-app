import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/apple_shortcut.dart';

/// The wallet tap comes from our own Shortcut. Its notification puts the
/// card's name first (the title), then the shop (the subtitle), then the
/// amount (the body), as the public Shortcuts guides show. The card's name
/// is never the shop. All synthetic.
void main() {
  final now = DateTime.utc(2026, 12, 12, 10);
  ShortcutTransaction read(String s) =>
      ShortcutTransaction.fromWalletText(s, now: now)!;

  group('card name first', () {
    for (final (input, shop, card, minor) in [
      (
        'Emirates NBD Visa Platinum\nCARREFOUR MARINA\nAED 45.50',
        'CARREFOUR MARINA',
        'Emirates NBD Visa Platinum',
        4550,
      ),
      (
        'Mashreq Cashback Card\nNoon\n120.00 AED',
        'Noon',
        'Mashreq Cashback Card',
        12000,
      ),
      (
        'ADCB TouchPoints\nStarbucks Dubai Mall\nAED 32.00',
        'Starbucks Dubai Mall',
        'ADCB TouchPoints',
        3200,
      ),
      ('FAB\nLULU HYPERMARKET\nAED 543.10', 'LULU HYPERMARKET', 'FAB', 54310),
      (
        'Liv Credit Card\nTalabat\nAED 69.78',
        'Talabat',
        'Liv Credit Card',
        6978,
      ),
      (
        'Emirates Islamic Switch\nENOC 1043\nAED 154.72',
        'ENOC 1043',
        'Emirates Islamic Switch',
        15472,
      ),
    ]) {
      test(input.split('\n').first, () {
        final t = read(input);
        expect(t.merchant, shop);
        expect(t.card, card);
        expect(t.amountMinor, minor);
        expect(t.direction, 'debit');
      });
    }

    test('masked digits on the card line give the last four', () {
      final t = read('Visa •••• 8710\nSPINNEYS\nAED 12.00');
      expect(t.merchant, 'SPINNEYS');
      expect(t.last4, '8710');
    });
  });

  group('labelled fields (the Shortcut from now on)', () {
    test('Merchant, Amount, Card', () {
      final t = read(
        'Merchant: Carrefour\nAmount: AED 45.50\nCard: ENBD Visa 1234',
      );
      expect(t.merchant, 'Carrefour');
      expect(t.amountMinor, 4550);
      expect(t.currency, 'AED');
      expect(t.card, 'ENBD Visa 1234');
      expect(t.last4, '1234');
    });

    test('Apple\'s names: Transaction, Card or Pass; any order', () {
      final t = read(
        'Card or Pass: Mashreq Cashback\nAmount: 120.00 AED\nTransaction: Noon',
      );
      expect(t.merchant, 'Noon');
      expect(t.card, 'Mashreq Cashback');
      expect(t.amountMinor, 12000);
    });

    test('a refund', () {
      final t = read('Merchant: Noon\nAmount: -AED 99.00\nCard: FAB Cashback');
      expect(t.direction, 'credit');
      expect(t.amountMinor, 9900);
    });

    test('one line, separated', () {
      final t = read('Merchant: Talabat; Amount: AED 32.00; Card: Liv');
      expect(t.merchant, 'Talabat');
      expect(t.amountMinor, 3200);
    });
  });

  group('older orderings still read', () {
    test('Apple Pay, shop, amount, card', () {
      final t = read('Apple Pay\nLULU HYPERMARKET\nAED 543.10\nVisa •••• 8710');
      expect(t.merchant, 'LULU HYPERMARKET');
      expect(t.last4, '8710');
    });

    test('amount at shop', () {
      expect(
        read('986.48 AED at LULU HYPERMARKET').merchant,
        'LULU HYPERMARKET',
      );
    });

    test('shop first', () {
      final t = read('Carrefour\nAED 45.50 at Carrefour City ending 4821');
      expect(t.merchant, 'Carrefour City');
      expect(t.last4, '4821');
    });

    test('a shop with a card word in its name is not taken for a card', () {
      expect(ShortcutTransaction.looksLikeCardName('AED 45.50'), isFalse);
      expect(ShortcutTransaction.looksLikeCardName('at Carrefour'), isFalse);
      expect(ShortcutTransaction.looksLikeCardName('Spinneys'), isFalse);
      expect(ShortcutTransaction.looksLikeCardName('ENBD Visa'), isTrue);
    });
  });
}
