import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/statement_parser.dart';

/// "Currency Amount AED Amount" columns: the foreign amount is kept so a
/// payment captured in that currency links to the statement line (synthetic
/// rows; no personal data).
void main() {
  const text = '''SHARJAH ISLAMIC BANK
Credit Card Statement
Card Number: 4111 22XX XXXX 4321
Statement Period: 16/10/2026 to 15/11/2026
Statement Date: 15/11/2026
Payment Due Date: 10/12/2026
Previous Statement Balance 0.00
Total Amount Due AED 1,261.80
Minimum Amount Due 63.09
Transaction Date Posting Date Description Currency Amount AED Amount
20/10 21/10 AIRBNB LONDON GB GBP 237.34 AED 1,141.30 1,141.30
22/10 23/10 CARREFOUR MALL OF EMIRATES AED 120.50 120.50
''';

  test('a foreign line keeps its currency and amount', () {
    final s = parseStatements(text, institution: 'sib').single;
    final fx = s.lines.firstWhere((l) => l.description.startsWith('AIRBNB'));
    expect(fx.description, 'AIRBNB LONDON GB');
    expect(fx.amountMinor, 114130);
    expect(fx.foreignAmountMinor, 23734);
    expect(fx.foreignCurrency, 'GBP');
  });

  test('an AED line has no foreign amount', () {
    final s = parseStatements(text, institution: 'sib').single;
    final aed = s.lines.firstWhere(
      (l) => l.description.startsWith('CARREFOUR'),
    );
    expect(aed.amountMinor, 12050);
    expect(aed.foreignAmountMinor, isNull);
    expect(aed.description, 'CARREFOUR MALL OF EMIRATES');
  });
}
