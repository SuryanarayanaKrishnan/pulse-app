import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/sms_parser.dart';

/// A declined/failed alert often reassures: "No amount was debited."
/// That negation sentence must not read as a completed debit.
/// Synthetic only.
void main() {
  final at = DateTime.utc(2026, 3, 12, 9);
  ParsedTransaction? parse(String t) =>
      defaultParserRegistry.parse(t, sender: 'EMIRATESNBD', receivedAt: at);

  test('declined plus no-amount-debited reassurance never books', () {
    expect(
      parse(
        'Transaction declined: AED 450.00 at APPLE STORE on card ending '
        '1234 due to insufficient funds. No amount was debited.',
      ),
      isNull,
    );
    expect(
      parse(
        'Payment of AED 300.00 to DEWA failed. No amount has been '
        'debited from your account.',
      ),
      isNull,
    );
    expect(
      parse(
        'Transfer of AED 2,000.00 to beneficiary failed. Your account '
        'was not debited.',
      ),
      isNull,
    );
  });

  test('a real debit with a later-credit footer still books', () {
    final x = parse(
      'AED 450.00 debited from card ending 1234 at APPLE STORE. '
      'Cashback will be credited next month.',
    );
    expect(x?.amountMinor, 45000);
  });

  test('unsuccessful transaction credited back still books as credit', () {
    final x = parse(
      'Your unsuccessful transaction of AED 210.00 has been credited '
      'back to your card ending 1234.',
    );
    expect(x?.amountMinor, 21000);
    expect(x?.direction.name, 'credit');
  });
}
