import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/local/statement_service.dart' show reconcile;
import 'package:pulse/core/engine/statement_parser.dart';

/// Muse #269: a statement that prints a purchase again in Arabic on the line
/// below must give one line, not two. Synthetic fixture.
void main() {
  String fx() =>
      File('test/fixtures/statements/layouts/card_arabic_repeat.txt')
          .readAsStringSync();

  test(
    'the Arabic repeat of CARREFOUR is left out and the totals still match',
    () {
      final s = parseStatement(fx(), institution: 'enbd')!;
      final carrefour = s.lines.where((l) => l.amountMinor == 12050).toList();
      expect(carrefour, hasLength(1));
      expect(carrefour.single.description, contains('CARREFOUR'));
      expect(s.lines, hasLength(4));
      expect(reconcile(s).status, 'matched');
    },
  );

  test(
    'an unknown Arabic name right below a same-amount line is a repeat too',
    () {
      final s = parseStatement(
        fx().replaceFirst('كارفور دبي', 'مطعم الريم'),
        institution: 'enbd',
      )!;
      expect(s.lines.where((l) => l.amountMinor == 12050), hasLength(1));
    },
  );

  test('an Arabic line with another amount is a real purchase and stays', () {
    final s = parseStatement(
      fx()
          .replaceFirst('كارفور دبي 120.50', 'كارفور دبي 45.00')
          .replaceFirst(
            '200.00 620.50 0.00 80.00 740.50 740.50',
            '200.00 665.50 0.00 80.00 785.50 785.50',
          ),
      institution: 'enbd',
    )!;
    expect(s.lines, hasLength(5));
  });
}
