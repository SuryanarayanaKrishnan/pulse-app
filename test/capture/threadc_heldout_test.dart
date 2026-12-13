import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/core/engine/types.dart';

/// Thread C fresh held-out adversarial wordings (2026-12-13). Synthetic only.
void main() {
  final at = DateTime.utc(2026, 3, 12, 9);
  ParsedTransaction? p(String sender, String text) =>
      defaultParserRegistry.parse(text, sender: sender, receivedAt: at);

  test('Arabic deduction wording books', () {
    final x = p(
      'EmiratesIslamic',
      'تم خصم مبلغ 250.00 درهم من بطاقتك المنتهية بـ 1234 لدى لولو هايبر ماركت بتاريخ 12/03/2026',
    );
    expect(x?.amountMinor, 25000);
    expect(x?.direction, Direction.debit);
    expect(x?.last4, '1234');
  });

  test('Arabic deposit wording books as credit', () {
    final x = p(
      'EmiratesIslamic',
      'تم إيداع مبلغ 5,000.00 درهم في حسابك المنتهي بـ 5678',
    );
    expect(x?.amountMinor, 500000);
    expect(x?.direction, Direction.credit);
  });

  test('fee reads the fee amount, not the VAT slice', () {
    final x = p(
      'FAB',
      'Late payment fee of AED 230.00 plus VAT AED 11.50 charged to card ending 1234.',
    );
    expect(x?.amountMinor, 23000);
    expect(x?.direction, Direction.debit);
  });

  test('exchange-rate advert books nothing', () {
    expect(
      p(
        'Mashreq',
        'Exchange rates today: USD/AED 3.6725, EUR/AED 3.98. '
        'Send money home with zero fees this week!',
      ),
      isNull,
    );
  });

  test('reversal that will reflect later books nothing yet', () {
    expect(
      p(
        'EMIRATESNBD',
        'AED 800.00 transaction at GOLD SOUK was reversed by the merchant. '
        'Funds will reflect in 3-5 days.',
      ),
      isNull,
    );
  });

  test('landed reversal still books as credit', () {
    final x = p(
      'FAB',
      'AED 55.00 reversed to your FAB debit card XXXX1234 for TALABAT.',
    );
    expect(x?.amountMinor, 5500);
    expect(x?.direction, Direction.credit);
  });

  test('wallet ride payment books', () {
    final x = p(
      'CareemPay',
      'Careem Pay: AED 22.50 paid for your ride. Wallet balance AED 77.50',
    );
    expect(x?.amountMinor, 2250);
    expect(x?.direction, Direction.debit);
  });
}
