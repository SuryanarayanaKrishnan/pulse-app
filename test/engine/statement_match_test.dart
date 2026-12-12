import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/statement_match.dart';
import 'package:pulse/core/engine/types.dart';

ReconLineIn line(
  int i,
  int day,
  String desc,
  int minor, {
  String? txnId,
  bool own = false,
  Direction dir = Direction.debit,
}) => ReconLineIn(
  index: i,
  postedOn: CalDate(2026, 3, day),
  description: desc,
  amountMinor: minor,
  currency: 'AED',
  direction: dir,
  txnId: txnId,
  ownTransfer: own,
);

ReconTxnIn txn(
  String id,
  int day,
  String merchant,
  int minor, {
  String source = 'sms',
  List<String>? sources,
  bool locked = false,
  bool ack = false,
  Direction dir = Direction.debit,
}) => ReconTxnIn(
  id: id,
  postedAt: DateTime.utc(2026, 3, day, 10),
  amountMinor: minor,
  currency: 'AED',
  direction: dir,
  source: source,
  sources: sources ?? [source],
  merchant: merchant,
  statementLocked: locked,
  acknowledged: ack,
);

ReconOutcome run(List<ReconLineIn> lines, List<ReconTxnIn> txns) =>
    matchStatement(
      lines: lines,
      txns: txns,
      periodStart: const CalDate(2026, 3, 1),
      periodEnd: const CalDate(2026, 3, 31),
    );

void main() {
  test('98 of 100: percent, missing and extra come out of one report', () {
    final lines = <ReconLineIn>[];
    final txns = <ReconTxnIn>[];
    for (var i = 0; i < 100; i++) {
      final day = 1 + i % 25;
      final amt = 1000 + i * 37;
      lines.add(line(i, day, 'MERCHANT${i}X', amt));
      // Two purchases were never captured.
      if (i != 10 && i != 20) {
        txns.add(txn('t$i', day, 'MERCHANT${i}X', amt));
      }
    }
    // One captured payment the bank does not list.
    txns.add(txn('ghost', 12, 'GHOST SHOP', 777700));
    final o = run(lines, txns);
    expect(o.matched, 98);
    expect(o.missing, 2);
    expect(o.matchedPercent, 98);
    expect(o.extras, ['ghost']);
  });

  test(
    'a statement-created row counts as missing, a merged one as matched',
    () {
      final o = run(
        [
          line(0, 3, 'CARREFOUR MARINA', 12050, txnId: 'a'),
          line(1, 5, 'CAREEM RIDE', 3500, txnId: 'b'),
        ],
        [
          txn(
            'a',
            3,
            'CARREFOUR',
            12050,
            sources: ['sms', 'statement'],
            locked: true,
          ),
          txn('b', 5, 'CAREEM RIDE', 3500, source: 'statement', locked: true),
        ],
      );
      expect(o.lines.map((l) => l.state), [LineState.matched, LineState.added]);
      expect(o.matchedPercent, 50);
      expect(o.missing, 1);
    },
  );

  test('no other source on the account: no percentage, only a count', () {
    final o = run(
      [line(0, 3, 'NETFLIX', 5500, txnId: 'a')],
      [txn('a', 3, 'NETFLIX', 5500, source: 'statement', locked: true)],
    );
    expect(o.added, 1);
    expect(o.hadCapture, isFalse);
    expect(o.matchedPercent, isNull);
  });

  test(
    'a line whose transaction was deleted is neither missing nor matched',
    () {
      final o = run(
        [line(0, 3, 'NETFLIX', 5500, txnId: 'gone')],
        [txn('x', 9, 'OTHER', 100)],
      );
      expect(o.lines.single.state, LineState.dismissed);
      expect(o.missing, 0);
    },
  );

  test('lines without a link are paired by amount, day and merchant', () {
    final o = run(
      [
        line(0, 4, 'NOON FOOD DUBAI', 4500),
        line(1, 9, 'MYSTERY', 999),
        line(2, 6, 'Credit card payment 4455', 150000, own: true),
      ],
      [txn('n', 3, 'NOON', 4500)],
    );
    expect(o.lines.map((l) => l.state), [
      LineState.matched,
      LineState.notCaptured,
      LineState.ownTransfer,
    ]);
    // Own transfers stay out of the percentage.
    expect(o.matchedPercent, 50);
  });

  test('two identical lines need two transactions', () {
    final o = run(
      [line(0, 3, 'COFFEE CORNER', 1800), line(1, 3, 'COFFEE CORNER', 1800)],
      [txn('c', 3, 'COFFEE CORNER', 1800)],
    );
    expect(o.matched, 1);
    expect(o.notCaptured, 1);
  });

  test('payments in the last days may simply post next statement', () {
    final o = run(
      [line(0, 3, 'NETFLIX', 5500)],
      [
        txn('a', 3, 'NETFLIX', 5500),
        txn('late', 31, 'SHELL', 9000),
        txn('mid', 15, 'GHOST', 9000),
      ],
    );
    expect(o.extras, ['mid']);
    expect(o.late, ['late']);
  });

  test(
    'rows a statement already confirmed, or the user kept, are not extra',
    () {
      final o = run([], [
        txn('locked', 10, 'A', 100, locked: true),
        txn('kept', 11, 'B', 200, ack: true),
        txn('stmt', 12, 'C', 300, source: 'statement'),
        txn('real', 13, 'D', 400),
        txn('before', 1, 'E', 500),
      ]);
      expect(o.extras, ['real', 'before']);
    },
  );

  test('outside the period is not compared', () {
    final o = matchStatement(
      lines: [],
      txns: [
        ReconTxnIn(
          id: 'feb',
          postedAt: DateTime.utc(2026, 2, 20),
          amountMinor: 1,
          currency: 'AED',
          direction: Direction.debit,
          source: 'sms',
        ),
      ],
      periodStart: const CalDate(2026, 3, 1),
      periodEnd: const CalDate(2026, 3, 31),
    );
    expect(o.extras, isEmpty);
  });

  group('same purchase seen twice', () {
    test('slightly different amount: offered as a merge', () {
      final o = run(
        [line(0, 5, 'AMAZON.AE', 10300, txnId: 'added')],
        [
          txn(
            'added',
            5,
            'AMAZON.AE',
            10300,
            source: 'statement',
            locked: true,
          ),
          txn('sms', 4, 'AMAZON', 10000),
        ],
      );
      expect(o.suggestions, hasLength(1));
      expect(o.suggestions.single.capturedTxnId, 'sms');
      expect(o.suggestions.single.addedTxnId, 'added');
    });

    test('same amount posted a week later: offered as a merge', () {
      final o = run(
        [line(0, 12, 'ZARA DUBAI MALL', 25000, txnId: 'added')],
        [
          txn(
            'added',
            12,
            'ZARA DUBAI MALL',
            25000,
            source: 'statement',
            locked: true,
          ),
          txn('sms', 5, 'ZARA', 25000),
        ],
      );
      expect(o.suggestions.single.capturedTxnId, 'sms');
    });

    test('a different merchant or a big amount gap is never offered', () {
      final o = run(
        [
          line(0, 5, 'AMAZON.AE', 10300, txnId: 'a1'),
          line(1, 6, 'SPINNEYS', 20000, txnId: 'a2'),
        ],
        [
          txn('a1', 5, 'AMAZON.AE', 10300, source: 'statement', locked: true),
          txn('a2', 6, 'SPINNEYS', 20000, source: 'statement', locked: true),
          txn('x', 5, 'CARREFOUR', 10300),
          txn('y', 6, 'SPINNEYS', 26000),
        ],
      );
      expect(o.suggestions, isEmpty);
    });

    test('a tip or final bill a few days apart: offered as a merge', () {
      final o = run(
        [line(0, 6, 'SHAKE SHACK MOE', 11000, txnId: 'added')],
        [
          txn(
            'added',
            6,
            'SHAKE SHACK MOE',
            11000,
            source: 'statement',
            locked: true,
          ),
          txn('sms', 5, 'Shake Shack', 10000),
        ],
      );
      expect(o.suggestions.single.capturedTxnId, 'sms');
      expect(o.suggestions.single.why, contains('tip'));
    });

    test('a tip-sized gap at another merchant is never offered', () {
      final o = run(
        [line(0, 6, 'SHAKE SHACK MOE', 11000, txnId: 'added')],
        [
          txn(
            'added',
            6,
            'SHAKE SHACK MOE',
            11000,
            source: 'statement',
            locked: true,
          ),
          txn('sms', 5, 'FIVE GUYS', 10000),
        ],
      );
      expect(o.suggestions, isEmpty);
    });

    test('one captured row is offered to one line only', () {
      final o = run(
        [
          line(0, 5, 'ZARA', 25000, txnId: 'a1'),
          line(1, 6, 'ZARA', 25000, txnId: 'a2'),
        ],
        [
          txn('a1', 5, 'ZARA', 25000, source: 'statement', locked: true),
          txn('a2', 6, 'ZARA', 25000, source: 'statement', locked: true),
          txn('sms', 5, 'ZARA', 25000),
        ],
      );
      expect(o.suggestions, hasLength(1));
    });
  });

  test('credits are compared with credits only', () {
    final o = run(
      [line(0, 3, 'REFUND NOON', 4500, dir: Direction.credit)],
      [txn('d', 3, 'NOON', 4500)],
    );
    expect(o.lines.single.state, LineState.notCaptured);
  });
}
