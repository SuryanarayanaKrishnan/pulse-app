// Mine, theirs and shared totals for each card two people pay with (#726).
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/household/household_engine.dart';
import 'package:pulse/core/household/household_models.dart';

HTx _t(
  String id,
  String owner,
  int amount, {
  String? card = 'card_a',
  bool private = false,
  bool debit = true,
  bool excluded = false,
  String currency = 'AED',
  int day = 5,
}) => HTx(
  id: id,
  owner: owner,
  amountMinor: amount,
  isDebit: debit,
  isPrivate: private,
  excluded: excluded,
  currency: currency,
  cardCatalogId: card,
  postedAt: DateTime.utc(2026, 11, day),
);

void main() {
  List<CardOwnerSpend> run(
    List<HTx> txs, {
    Set<String> own = const {'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'},
    bool shareMine = true,
  }) => cardSpendByOwner(
    txs,
    from: DateTime.utc(2026, 11),
    to: DateTime.utc(2026, 12),
    me: 'me1',
    ownTxIds: own,
    shareMine: shareMine,
  );

  test('one card: mine, theirs and shared add up to the card total', () {
    final r = run([
      _t('a', 'me1', 10000),
      _t('b', 'm_omar', 2550),
      _t('c', 'shared', 4000),
      _t('d', 'me1', 500),
    ]);
    expect(r, hasLength(1));
    expect(r.single.totalOf('me1'), 10500);
    expect(r.single.totalOf('m_omar'), 2550);
    expect(r.single.totalOf('shared'), 4000);
    expect(r.single.totalMinor, 17050);
    expect(r.single.payments.map((t) => t.id), containsAll(['a', 'b', 'c']));
  });

  test('left out: private, refunds, excluded, other currency, other month', () {
    final r = run([
      _t('a', 'me1', 10000),
      _t('b', 'me1', 1, private: true),
      _t('c', 'me1', 1, debit: false),
      _t('d', 'me1', 1, excluded: true),
      _t('e', 'me1', 1, currency: 'USD'),
      _t('f', 'me1', 1, card: null),
      HTx(
        id: 'g',
        owner: 'me1',
        amountMinor: 1,
        isDebit: true,
        cardCatalogId: 'card_a',
        postedAt: DateTime.utc(2026, 12),
      ),
    ]);
    expect(r.single.totalMinor, 10000);
  });

  test('the same card product on two phones stays two lines', () {
    final r = run(
      [_t('a', 'me1', 10000), _t('far', 'm_omar', 9000)],
      own: {'a'},
    );
    expect(r, hasLength(2));
    expect(r.first.onThisPhone, isTrue, reason: 'this phone comes first');
    expect(r.first.totalMinor, 10000);
    expect(r.last.onThisPhone, isFalse);
    expect(r.last.totalOf('m_omar'), 9000);
  });

  test('sharing my items off leaves mine out, as in the other totals', () {
    final r = run([
      _t('a', 'me1', 10000),
      _t('b', 'shared', 4000),
    ], shareMine: false);
    expect(r.single.totalMinor, 4000);
  });
}
