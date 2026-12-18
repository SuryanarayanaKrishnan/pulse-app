import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dedupe.dart'
    show AlertMarker, alertMarkerFor, identicalAlertKey;
import 'package:pulse/core/engine/review_inbox.dart';

DupCandidate c(
  String id, {
  String m = 'Carrefour',
  int amt = 5000,
  String card = 'k1',
  int min = 0,
  String src = 'sms',
  bool reviewed = false,
  double conf = 1,
  bool skip = false,
  bool income = false,
  Map<String, AlertMarker> identical = const {},
}) => DupCandidate(
  id: id,
  merchant: m,
  amountMinor: amt,
  isIncome: income,
  cardId: card,
  date: DateTime(2026, 11, 28, 10).add(Duration(minutes: min)),
  source: src,
  reviewed: reviewed,
  confidence: conf,
  skip: skip,
  identicalAlerts: identical,
);

void main() {
  group('findPossibleDuplicates', () {
    test('a receipt-only payment and a same-amount card charge under an '
        'unrelated name within 2 hours are asked about', () {
      final pairs = findPossibleDuplicates([
        c('r', m: 'Salik', card: 'unknown', src: 'emailReceipt'),
        c('s', m: 'GOVT SVC 0042', min: 40),
      ]);
      expect(pairs, hasLength(1));
      expect(pairs.single.toSet(), {'r', 's'});
    });

    test('a receipt-only payment and a card charge 3 hours later: '
        'two payments, not asked', () {
      final pairs = findPossibleDuplicates([
        c('r', m: 'Salik', card: 'unknown', src: 'emailReceipt'),
        c('s', m: 'GOVT SVC 0042', min: 180),
      ]);
      expect(pairs, isEmpty);
    });

    test('same card, amount and merchant within minutes pair up', () {
      expect(findPossibleDuplicates([c('a'), c('b', min: 3)]), [
        ['a', 'b'],
      ]);
    });
    test('the more confident row is kept (listed first)', () {
      expect(
        findPossibleDuplicates([c('a', conf: .4), c('b', min: 3, conf: .9)]),
        [
          ['b', 'a'],
        ],
      );
    });
    test('same channel hours apart is two payments', () {
      expect(findPossibleDuplicates([c('a'), c('b', min: 180)]), isEmpty);
    });
    test('another channel a few hours later still pairs', () {
      expect(
        findPossibleDuplicates([c('a'), c('b', min: 180, src: 'statement')]),
        [
          ['a', 'b'],
        ],
      );
    });
    test('different amount, card, direction or merchant never pair', () {
      expect(findPossibleDuplicates([c('a'), c('b', amt: 5001)]), isEmpty);
      expect(findPossibleDuplicates([c('a'), c('b', card: 'k2')]), isEmpty);
      expect(findPossibleDuplicates([c('a'), c('b', income: true)]), isEmpty);
      expect(findPossibleDuplicates([c('a'), c('b', m: 'Uber Trip')]), isEmpty);
    });
    test('settled history is left alone', () {
      expect(
        findPossibleDuplicates([
          c('a', reviewed: true),
          c('b', reviewed: true),
        ]),
        isEmpty,
      );
      expect(
        findPossibleDuplicates([c('a', reviewed: true), c('b')]),
        hasLength(1),
      );
    });
    test('transfers, holds and zero amounts are skipped', () {
      expect(findPossibleDuplicates([c('a', skip: true), c('b')]), isEmpty);
      expect(findPossibleDuplicates([c('a', amt: 0), c('b', amt: 0)]), isEmpty);
    });
    test('keep both is remembered for good', () {
      final d = {pairKey('b', 'a')};
      expect(findPossibleDuplicates([c('a'), c('b')], distinct: d), isEmpty);
    });
    group('word-identical alerts (resend or genuine repeat)', () {
      Map<String, AlertMarker> key(String text) => {
        identicalAlertKey(channel: 'sms', sender: 'BANK', text: text)!:
            alertMarkerFor(text),
      };
      const plain = 'Purchase of AED 12.00 at CAFE NERO, DUBAI.';
      const balance =
          'Purchase of AED 45.00 at CARREFOUR. Avl Cr. Limit is AED 9,955.00';
      const unique =
          'Purchase of AED 45.00 at CARREFOUR on 12-Mar-26 13:05. Ref 8812734';

      test(
        'plain wording an hour or 23 hours apart is flagged, not merged',
        () {
          for (final min in [60, 23 * 60]) {
            expect(
              findPossibleDuplicates([
                c('a', identical: key(plain)),
                c('b', min: min, identical: key(plain)),
              ]),
              hasLength(1),
              reason: '$min minutes',
            );
          }
        },
      );

      test('plain wording over a day apart is left alone', () {
        expect(
          findPossibleDuplicates([
            c('a', identical: key(plain)),
            c('b', min: 25 * 60, identical: key(plain)),
          ]),
          isEmpty,
        );
      });

      test(
        'identical balance three hours apart is flagged (stale balance?)',
        () {
          expect(
            findPossibleDuplicates([
              c('a', identical: key(balance)),
              c('b', min: 180, identical: key(balance)),
            ]),
            hasLength(1),
          );
        },
      );

      test('a changed balance is a genuine repeat and is not flagged', () {
        expect(
          findPossibleDuplicates([
            c('a', identical: key(balance)),
            c(
              'b',
              min: 180,
              identical: key(balance.replaceAll('9,955', '9,910')),
            ),
          ]),
          isEmpty,
        );
      });

      test(
        'unique time/reference three days apart is flagged, eight is not',
        () {
          expect(
            findPossibleDuplicates([
              c('a', identical: key(unique)),
              c('b', min: 3 * 24 * 60, identical: key(unique)),
            ]),
            hasLength(1),
          );
          expect(
            findPossibleDuplicates([
              c('a', identical: key(unique)),
              c('b', min: 8 * 24 * 60, identical: key(unique)),
            ]),
            isEmpty,
          );
        },
      );

      test('two statement rows are two lines, never flagged', () {
        expect(
          findPossibleDuplicates([
            c('a', src: 'statement', identical: key(plain)),
            c('b', min: 60, src: 'statement', identical: key(plain)),
          ]),
          isEmpty,
        );
      });

      test('keep both is remembered for identical alerts too', () {
        expect(
          findPossibleDuplicates(
            [
              c('a', identical: key(plain)),
              c('b', min: 60, identical: key(plain)),
            ],
            distinct: {pairKey('a', 'b')},
          ),
          isEmpty,
        );
      });

      test('marker strength and key identity', () {
        expect(alertMarkerFor(plain), AlertMarker.plain);
        expect(alertMarkerFor(balance), AlertMarker.balance);
        expect(alertMarkerFor(unique), AlertMarker.unique);
        expect(
          identicalAlertKey(channel: 'sms', sender: 'BANK', text: plain),
          identicalAlertKey(
            channel: 'sms',
            sender: 'BANK',
            text: '  purchase   of aed 12.00 at cafe nero, dubai. ',
          ),
        );
        expect(
          identicalAlertKey(channel: 'email', sender: 'BANK', text: plain),
          isNot(identicalAlertKey(channel: 'sms', sender: 'BANK', text: plain)),
        );
        expect(identicalAlertKey(channel: 'sms', text: '  '), isNull);
      });
    });

    test('three captures make one pair, not two', () {
      expect(
        findPossibleDuplicates([c('a'), c('b', min: 1), c('c', min: 2)]),
        hasLength(1),
      );
    });
  });

  test('duplicates come first, then the usual order', () {
    final d = DateTime(2026, 11, 28);
    final out = orderInbox([
      ReviewItem(id: 'tx:small', kind: ReviewKind.category, amount: 5, date: d),
      ReviewItem(id: 'tx:big', kind: ReviewKind.category, amount: 500, date: d),
      ReviewItem(id: 'dup:x', kind: ReviewKind.duplicate, amount: 1, date: d),
      ReviewItem(
        id: 'tx:unsure',
        kind: ReviewKind.category,
        amount: 1,
        confidence: .2,
        date: d,
      ),
    ]);
    expect(
      [for (final i in out) i.id],
      ['dup:x', 'tx:unsure', 'tx:big', 'tx:small'],
    );
  });

  test('distinct pairs round-trip and stay capped', () {
    final s = {for (var i = 0; i < 600; i++) pairKey('a$i', 'b$i')};
    expect(decodeDistinct(encodeDistinct(s)), hasLength(500));
    expect(decodeDistinct(null), isEmpty);
  });
}
