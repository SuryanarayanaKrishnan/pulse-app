import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/api/api_exception.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/features/cards/card_widgets.dart' show cardName;

import 'local_repository_test.dart' show rig, withCard;

/// "The user can edit everything the app records": cards, categories,
/// accounts and the Undo after taking something out, on the phone's ledger.
void main() {
  group('cards', () {
    test('a removed card comes back with Undo, digits and all', () async {
      final r = await withCard();
      final card = (await r.repo.myCards()).single;
      await r.repo.removeCard(card.id);
      expect(await r.repo.myCards(), isEmpty);
      await r.repo.restoreCard(card.id);
      final back = (await r.repo.myCards()).single;
      expect(back.id, card.id);
      expect(back.last4, card.last4);
      expect(back.limit, card.limit);
    });

    test('restoring brings back only the card just removed', () async {
      final r = await withCard();
      final first = (await r.repo.myCards()).single;
      await r.repo.removeCard(first.id);
      await r.repo.restoreCard(first.id);
      await r.repo.removeCard(first.id);
      await r.repo.restoreCard(first.id);
      expect(await r.repo.myCards(), hasLength(1));
    });

    test('a nickname is the card\'s name until it is cleared', () async {
      final r = await withCard();
      final card = (await r.repo.myCards()).single;
      expect(card.nickname, isNull);
      await r.repo.setCardNickname(card.id, '  Travel card ');
      final named = (await r.repo.myCards()).single;
      expect(named.nickname, 'Travel card');
      expect(cardName(named), 'Travel card');
      await r.repo.setCardNickname(card.id, '');
      final plain = (await r.repo.myCards()).single;
      expect(plain.nickname, isNull);
      expect(cardName(plain), '${plain.issuer} ${plain.name}');
    });

    test('a nickname over 40 letters is refused', () async {
      final r = await withCard();
      final card = (await r.repo.myCards()).single;
      expect(
        () => r.repo.setCardNickname(card.id, 'x' * 41),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('spotted cards', () {
    test(
      'an alert for an unknown card is listed, removed and brought back',
      () async {
        final r = await rig();
        await r.sms(
          'Purchase of AED 50.00 with Credit Card ending 9911 at CARREFOUR, DUBAI.',
        );
        final spotted = (await r.repo.spottedAccounts()).single;
        expect(spotted.name, 'Card ending 9911');
        expect(spotted.last4, '9911');
        expect(spotted.payments, 1);

        await r.repo.deleteAsset('account:${spotted.id}');
        expect(await r.repo.spottedAccounts(), isEmpty);
        expect(
          await r.repo.transactions(),
          hasLength(1),
          reason: 'its payment stays',
        );

        await r.repo.restoreAsset('account:${spotted.id}');
        expect((await r.repo.spottedAccounts()).single.id, spotted.id);
      },
    );

    test('adding the real card absorbs the spotted one', () async {
      final r = await rig();
      await r.sms(
        'Purchase of AED 50.00 with Credit Card ending 1234 at CARREFOUR, DUBAI.',
      );
      expect(await r.repo.spottedAccounts(), hasLength(1));
      await r.repo.addCard(
        catalogId: 'emirates-nbd-skywards-infinite',
        last4: '1234',
      );
      expect(await r.repo.spottedAccounts(), isEmpty);
    });
  });

  group('categories', () {
    test('a custom category is renamed, and past payments follow', () async {
      final r = await rig();
      final pets = await r.repo.createCategory(name: 'Pets', iconKey: 'paw');
      await r.repo.addManualTransaction(
        merchant: 'Vet',
        amount: 120,
        category: pets,
      );
      final renamed = await r.repo.renameCategory(pets, '  Dog  ');
      expect(renamed.label, 'Dog');
      expect(renamed.iconKey, 'paw');
      expect(
        (await r.repo.categories()).firstWhere((c) => c.id == pets.id).label,
        'Dog',
      );
      expect((await r.repo.transactions()).single.category.label, 'Dog');
    });

    test('an empty name is refused; defaults keep their names', () async {
      final r = await rig();
      final pets = await r.repo.createCategory(name: 'Pets');
      expect(
        () => r.repo.renameCategory(pets, '  '),
        throwsA(isA<ApiException>()),
      );
      final same = await r.repo.renameCategory(SpendCategory.groceries, 'Food');
      expect(same.label, 'Groceries');
      expect(
        (await r.repo.categories())
            .firstWhere((c) => c.id == 'groceries')
            .label,
        'Groceries',
      );
    });

    test(
      'a hidden category leaves the pickers but its payments keep it',
      () async {
        final r = await rig();
        final pets = await r.repo.createCategory(name: 'Pets');
        await r.repo.addManualTransaction(
          merchant: 'Vet',
          amount: 120,
          category: pets,
        );
        await r.repo.setCategoryHidden(pets.id, true);
        await r.repo.setCategoryHidden('travel', true);
        final shown = (await r.repo.categories()).map((c) => c.id).toSet();
        expect(shown, isNot(contains(pets.id)));
        expect(shown, isNot(contains('travel')));
        expect(shown, contains('groceries'));
        expect(
          (await r.repo.hiddenCategories()).map((c) => c.id),
          containsAll([pets.id, 'travel']),
        );
        final tx = (await r.repo.transactions()).single;
        expect(tx.category.id, pets.id);
        expect(tx.category.label, 'Pets');

        await r.repo.setCategoryHidden('travel', false);
        expect(
          (await r.repo.categories()).map((c) => c.id),
          contains('travel'),
        );
        expect((await r.repo.hiddenCategories()).map((c) => c.id), [pets.id]);
      },
    );

    test('Other cannot be hidden', () async {
      final r = await rig();
      expect(
        () => r.repo.setCategoryHidden('other', true),
        throwsA(isA<ApiException>()),
      );
      expect((await r.repo.categories()).map((c) => c.id), contains('other'));
    });
  });

  group('accounts and assets', () {
    test('bank, kind and digits change after the account was added', () async {
      final r = await rig();
      final a = await r.repo.addBankAccount(
        bank: 'Mashreq',
        name: 'Current',
        kind: BankAccountKind.current,
        last4: '1111',
        balance: 500,
      );
      await r.repo.updateBankAccount(
        a.id,
        bank: 'Wio',
        kind: BankAccountKind.savings,
        last4: '2222',
      );
      var back = (await r.repo.bankAccounts()).single;
      expect(back.bank, 'Wio');
      expect(back.kind, BankAccountKind.savings);
      expect(back.last4, '2222');
      expect(back.balance, 500, reason: 'the balance is untouched');

      await r.repo.updateBankAccount(
        a.id,
        bank: 'Wio',
        kind: BankAccountKind.current,
        last4: '',
      );
      back = (await r.repo.bankAccounts()).single;
      expect(back.kind, BankAccountKind.current);
      expect(back.last4, isNull);

      await r.repo.updateBankAccount(
        a.id,
        bank: 'e& money',
        kind: BankAccountKind.wallet,
      );
      back = (await r.repo.bankAccounts()).single;
      expect(back.kind, BankAccountKind.wallet);
      expect(back.name, 'Wallet');
    });

    test('bad digits or no bank are refused', () async {
      final r = await rig();
      final a = await r.repo.addBankAccount(
        bank: 'Mashreq',
        name: 'Current',
        kind: BankAccountKind.current,
      );
      expect(
        () => r.repo.updateBankAccount(
          a.id,
          bank: 'Mashreq',
          kind: BankAccountKind.current,
          last4: '12',
        ),
        throwsA(isA<ApiException>()),
      );
      expect(
        () => r.repo.updateBankAccount(
          a.id,
          bank: ' ',
          kind: BankAccountKind.current,
        ),
        throwsA(isA<ApiException>()),
      );
    });

    test('new digits pick up alerts that were waiting on them', () async {
      final r = await rig();
      await r.sms(
        'Your a/c ending 4321 was debited AED 75.00 at ENOC on 12/03/2026.',
      );
      expect(
        (await r.repo.spottedAccounts()).single.last4,
        '4321',
        reason: 'the alert made a placeholder first',
      );
      final a = await r.repo.addBankAccount(
        bank: 'Emirates NBD',
        name: 'Current',
        kind: BankAccountKind.current,
      );
      await r.repo.updateBankAccount(
        a.id,
        bank: 'Emirates NBD',
        kind: BankAccountKind.current,
        last4: '4321',
      );
      expect(await r.repo.spottedAccounts(), isEmpty);
    });

    test('an asset, a loan and an account come back with Undo', () async {
      final r = await rig();
      final asset = await r.repo.addAsset(
        name: 'Gold bar',
        kind: AssetKind.gold,
        value: 9000,
      );
      final loan = await r.repo.addAsset(
        name: 'Car loan',
        kind: AssetKind.liability,
        value: 15000,
      );
      await r.repo.addBankAccount(
        bank: 'Mashreq',
        name: 'Current',
        kind: BankAccountKind.current,
        balance: 800,
      );
      final all = await r.repo.assets();
      final accountId = all.firstWhere((a) => a.id.startsWith('account:')).id;
      for (final id in [asset.id, loan.id, accountId]) {
        await r.repo.deleteAsset(id);
      }
      expect(await r.repo.assets(), isEmpty);
      for (final id in [asset.id, loan.id, accountId]) {
        await r.repo.restoreAsset(id);
      }
      final back = await r.repo.assets();
      expect(
        back.map((a) => a.id),
        containsAll([asset.id, loan.id, accountId]),
      );
      expect(back.firstWhere((a) => a.id == loan.id).value, 15000);
    });
  });
}
