import 'package:flutter_test/flutter_test.dart';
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
);

void main() {
  group('findPossibleDuplicates', () {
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
