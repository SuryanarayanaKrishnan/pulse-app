import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/api/api_exception.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';

/// Sample data (demo builds) edits the same things the phone's ledger does.
void main() {
  MockPulseRepository repo() => MockPulseRepository(latency: Duration.zero);

  test('a card is removed, put back in its place and nicknamed', () async {
    final r = repo();
    final cards = await r.myCards();
    final second = cards[1];
    await r.removeCard(second.id);
    expect((await r.myCards()).map((c) => c.id), isNot(contains(second.id)));
    await r.restoreCard(second.id);
    expect((await r.myCards())[1].id, second.id);

    await r.setCardNickname(second.id, 'Daily card');
    expect((await r.myCards())[1].nickname, 'Daily card');
    await r.setCardNickname(second.id, ' ');
    expect((await r.myCards())[1].nickname, isNull);
  });

  test('categories are hidden, shown again and renamed', () async {
    final r = repo();
    await r.setCategoryHidden('travel', true);
    expect((await r.categories()).map((c) => c.id), isNot(contains('travel')));
    expect((await r.hiddenCategories()).single.id, 'travel');
    await r.setCategoryHidden('travel', false);
    expect(await r.hiddenCategories(), isEmpty);
    expect(
      () => r.setCategoryHidden('other', true),
      throwsA(isA<ApiException>()),
    );

    final pets = await r.createCategory(name: 'Pets');
    final dog = await r.renameCategory(pets, 'Dog');
    expect(dog.label, 'Dog');
    expect(
      (await r.categories()).firstWhere((c) => c.id == pets.id).label,
      'Dog',
    );
    expect(
      (await r.renameCategory(SpendCategory.groceries, 'Food')).label,
      'Groceries',
    );
  });

  test('copyWith keeps a nickname unless told otherwise', () async {
    final card = (await repo().myCards()).first;
    final named = card.copyWith(nickname: 'Mine');
    expect(named.copyWith(limit: 1).nickname, 'Mine');
    expect(named.copyWith(nickname: null).nickname, isNull);
  });
}
