import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/statement_balance.dart';
import 'package:pulse/core/engine/types.dart' show Direction;

/// Made-up statements. A row is only ever read when the sums agree.
void main() {
  List<(String, int, Direction)>? read(String t) =>
      rowsByRunningBalance(t)
          ?.map((r) => (r.date.toIso(), r.amountMinor, r.direction))
          .toList();

  test('columns in any order, checked by the balance', () {
    expect(
      read('''
Opening Balance 1,000.00
01/11/2026 PAY 500.00 1,500.00
02/11/2026 SHOP 200.00 1,300.00
'''),
      [
        ('2026-11-01', 50000, Direction.credit),
        ('2026-11-02', 20000, Direction.debit),
      ],
    );
  });

  test('a row that does not add up: nothing is guessed', () {
    expect(
      read('''
Opening Balance 1,000.00
01/11/2026 PAY 500.00 1,500.00
02/11/2026 SHOP 200.00 1,350.00
'''),
      isNull,
    );
  });

  test('the date and the figures on two lines', () {
    expect(
      read('''
Opening Balance 7,644.90
06-11-2026 UPI TO A SHOP
Chq: 520.00 7,124.90
14-11-2026 NEFT IN
Chq: 2,10,000.00 2,17,124.90
'''),
      [
        ('2026-11-06', 52000, Direction.debit),
        ('2026-11-14', 21000000, Direction.credit),
      ],
    );
  });

  test('a balance printed only on the last row of a day', () {
    expect(
      read('''
02 Nov 26 BALANCE BROUGHT FORWARD 2,240.75
26 Nov 26 CR SALARY 18,750.00
          DD CARD 2,208.00 18,782.75
28 Nov 26 BOOK SHOP 399.00 18,383.75
'''),
      [
        ('2026-11-26', 1875000, Direction.credit),
        ('2026-11-26', 220800, Direction.debit),
        ('2026-11-28', 39900, Direction.debit),
      ],
    );
  });

  test('first row, no opening balance and no clue: left unread', () {
    expect(
      read('''
01/11/2026 ALPHA 500.00 1,500.00
02/11/2026 BETA 200.00 1,300.00
'''),
      isNull,
    );
  });
}
