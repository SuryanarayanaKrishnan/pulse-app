import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/ocr_statement.dart';
import 'package:pulse/core/engine/statement_parser.dart';
import 'package:pulse/core/engine/types.dart';

/// Photo and scan reading, on hand-made recogniser lines (synthetic issuer,
/// merchants and amounts; no personal data).

/// One table row as the recogniser returns it: date, description and amount
/// as three separate lines, tilted by [deg] around the page's left edge.
List<OcrLine> _row(
  double y,
  List<(String, double, double)> cells, {
  double deg = 0,
}) {
  final t = math.tan(deg * math.pi / 180);
  return [
    for (final (text, x0, x1) in cells)
      OcrLine(
        text,
        left: x0,
        right: x1,
        top: y - x0 * t,
        bottom: y - x0 * t + 20,
        angle: deg,
      ),
  ];
}

const _header = [
  'HSBC BANK MIDDLE EAST',
  'Credit Card Statement',
  'Card Number: 4492 66XX XXXX 1111',
  'Statement Period: 26/12/2025 to 25/01/2026',
  'Statement Date: 25/01/2026',
  'Payment Due Date: 19/02/2026',
  'Previous Statement Balance 100.00',
  'Total Amount Due AED 1,450.75',
  'Minimum Amount Due 72.54',
  'Date Description Amount (AED)',
];

const _rows = [
  ('27/12/2025', 'CARREFOUR MALL OF EMIRATES', '120.50'),
  ('30/12/2025', 'ENOC 1001 AL QUOZ', '1,034.00'),
  ('02/01/2026', 'TALABAT DUBAI', '96.25'),
  ('09/01/2026', 'NOON.COM DUBAI', '100.00'),
];

OcrPage _page({double deg = 0, bool shuffle = false, List<String>? amounts}) {
  final lines = <OcrLine>[];
  var y = 40.0;
  for (final h in _header) {
    lines.addAll(_row(y, [(h, 40, 40 + h.length * 11.0)], deg: deg));
    y += 32;
  }
  for (var i = 0; i < _rows.length; i++) {
    final (d, desc, a) = _rows[i];
    final amt = amounts?[i] ?? a;
    lines.addAll(
      _row(y, [
        (d, 40, 150),
        (desc, 200, 200 + desc.length * 11.0),
        (amt, 800, 880),
      ], deg: deg),
    );
    y += 32;
  }
  if (shuffle) {
    // Recognisers return blocks: all dates, then descriptions, then amounts.
    lines.sort((a, b) {
      final c = a.left.compareTo(b.left);
      return c != 0 ? c : a.top.compareTo(b.top);
    });
  }
  return OcrPage(lines);
}

ParsedStatement _parse(String text) =>
    parseStatements(text, institution: 'hsbc').single;

void main() {
  group('rebuildRows', () {
    test('puts a row read as separate blocks back together', () {
      final rows = rebuildRows(_page(shuffle: true));
      expect(rows, contains('27/12/2025 CARREFOUR MALL OF EMIRATES 120.50'));
      expect(rows, contains('30/12/2025 ENOC 1001 AL QUOZ 1,034.00'));
    });

    test('straightens a tilted photo before grouping rows', () {
      final page = _page(deg: 2.2, shuffle: true);
      expect(pageSkew(page), closeTo(2.2, 0.3));
      final rows = rebuildRows(page);
      expect(rows, contains('02/01/2026 TALABAT DUBAI 96.25'));
      expect(rows, contains('09/01/2026 NOON.COM DUBAI 100.00'));
    });

    test('an empty page gives no rows', () {
      expect(rebuildRows(const OcrPage([])), isEmpty);
    });
  });

  group('repairOcrRow', () {
    test('fixes look-alike letters inside amounts and dates', () {
      expect(
        repairOcrRow('O2/O1/2026 TALABAT 9S.25'),
        '02/01/2026 TALABAT 95.25',
      );
      expect(
        repairOcrRow('27/l2/2025 SPINNEYS 1,2B4.50'),
        '27/12/2025 SPINNEYS 1,284.50',
      );
    });

    test('leaves merchant words alone', () {
      expect(
        repairOcrRow('05/01/2026 BOOKS AND SOLES 40.00'),
        '05/01/2026 BOOKS AND SOLES 40.00',
      );
    });

    test('joins split amounts and a ; read for the decimal point', () {
      expect(
        repairOcrRow('05/01/2026 IKEA 1, 234.50'),
        '05/01/2026 IKEA 1,234.50',
      );
      expect(repairOcrRow('05/01/2026 IKEA 120 .50'), '05/01/2026 IKEA 120.50');
      expect(repairOcrRow('05/01/2026 IKEA 353;91'), '05/01/2026 IKEA 353.91');
    });

    test('separates a date glued together', () {
      expect(repairOcrRow('31Jan2026 IKEA 10.00'), '31 Jan 2026 IKEA 10.00');
    });

    test('keeps a credit marker on a refund', () {
      expect(
        repairOcrRow('05/01/2026 REFUND NOON 50.00 C R'),
        '05/01/2026 REFUND NOON 50.00 CR',
      );
    });
  });

  group('photo to statement', () {
    test('a tilted, shuffled photo reads like the text PDF', () {
      final s = _parse(ocrStatementText([_page(deg: -1.5, shuffle: true)]));
      expect(s.lines, hasLength(4));
      expect(s.lines.map((l) => l.amountMinor), [12050, 103400, 9625, 10000]);
      expect(s.closingMinor, 145075);
      expect(statementBalances(s), isTrue);
      expect(balanceGap(s), 0);
      expect(detectStatementIssuer(ocrStatementText([_page()])), 'hsbc');
    });

    test('a garbled amount shows as a balance gap', () {
      final text = ocrStatementText([
        _page(amounts: ['120.50', '1,034.00', '9#.2%', '100.00']),
      ]);
      final s = _parse(text);
      expect(statementBalances(s), isFalse);
      expect(balanceGap(s), 9625);
      final unread = unreadMoneyRows(text, s);
      expect(unread, isEmpty, reason: 'no amount shape, nothing to ask about');
    });

    test('summary rows are never offered as transactions', () {
      final s = ParsedStatement(StatementKind.creditCard);
      expect(
        unreadMoneyRows('25/01/2026 Total Amount Due 1,450.75', s),
        isEmpty,
      );
      expect(unreadMoneyRows('25/01/2026 SPINNEYS 40.00', s), [
        '25/01/2026 SPINNEYS 40.00',
      ]);
    });

    test('balances run the other way for a bank account', () {
      final s = ParsedStatement(StatementKind.bankAccount)
        ..openingMinor = 10000
        ..closingMinor = 15000;
      s.lines.add(
        StatementLine(
          postedOn: CalDate(2026, 1, 5),
          description: 'SALARY',
          amountMinor: 5000,
          direction: Direction.credit,
        ),
      );
      expect(statementBalances(s), isTrue);
    });
  });
}
