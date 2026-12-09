import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/statement_mask.dart';
import 'package:pulse/core/engine/statement_parser.dart';

/// "Send us a sample" sends a statement's layout, never its contents.
void main() {
  const text = '''
Mr. JANE EXAMPLE SAMPLE
Card Number 510299XXXXXX4321
Statement Period 01/10/2026 to 31/10/2026
 28 Oct 2026 28 Oct 2026 EXAMPLESHOP DUBAI AED -120.50 -120.50
 26 Oct 2026 26 Oct 2026 PAYMENT RECEIVED AED 1500.0 1500.0
OPENING BALANCE 20,000.000
سارة''';

  test('names and numbers go, the shape stays', () {
    final m = maskStatementText(text, random: Random(7));
    expect(m, isNot(contains('JANE')));
    expect(m, isNot(contains('J ')));
    expect(m, isNot(contains('EXAMPLESHOP')));
    expect(m, isNot(contains('4321')));
    expect(m, isNot(contains('1500.0')));
    expect(m, isNot(contains('سارة')));
    // Words that make the layout, dates, currencies and amount shapes stay.
    expect(m, contains('PAYMENT RECEIVED'));
    expect(m, contains('OPENING BALANCE'));
    expect(m, contains('28 Oct 2026'));
    expect(m, contains('AED'));
    expect(RegExp(r'-\d{3}\.\d{2} ').hasMatch(m), isTrue);
    expect(RegExp(r'\d{2},\d{3}\.\d{3}').hasMatch(m), isTrue);
    expect(RegExp(r' \d{4}\.\d ').hasMatch(m), isTrue);
  });

  test('the masked text still reads as the same layout', () {
    final m = maskStatementText(text, random: Random(3));
    final a = parseStatementText(
      text,
      StatementKind.creditCard,
      const Layout(),
    );
    final b = parseStatementText(m, StatementKind.creditCard, const Layout());
    expect(b.lines.length, a.lines.length);
  });
}
