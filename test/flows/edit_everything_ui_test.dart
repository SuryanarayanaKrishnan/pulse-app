import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/repository.dart';
import 'package:pulse/features/categories/categories_screen.dart';

import '../qa/harness.dart';

/// "The user can edit everything the app records; detection is a draft."
/// Cards, accounts, spotted cards and categories, edited the way a person
/// would, each removal with an Undo that puts it back.
void main() {
  PulseRepository repoOf(QaApp app) => app.container.read(repositoryProvider);

  /// Scrolls [f] to the middle of its list (clear of the app bar and the tab
  /// bar), then taps it.
  Future<void> tapAt(WidgetTester tester, QaApp app, Finder f) async {
    expect(f, findsWidgets, reason: 'nothing to tap: $f');
    final target = f.first;
    if (Scrollable.maybeOf(tester.element(target)) != null) {
      unawaited(
        Scrollable.ensureVisible(tester.element(target), alignment: 0.5),
      );
    }
    await app.settle(2);
    await tester.tap(target);
    await app.settle();
  }

  Future<void> tapKey(WidgetTester tester, QaApp app, String key) =>
      tapAt(tester, app, find.byKey(Key(key)));

  /// Presses the note's Undo. On the five tabs the floating "+" sits over the
  /// note's right edge (a known overlap, reported separately), so the action
  /// is pressed directly rather than by a tap at its centre.
  Future<void> undo(WidgetTester tester, QaApp app) async {
    final action = find.widgetWithText(SnackBarAction, 'Undo');
    expect(action, findsOneWidget);
    tester.widget<SnackBarAction>(action).onPressed();
    await app.settle(8);
  }

  testWidgets('a card is renamed, removed and brought back with Undo', (
    tester,
  ) async {
    final app = await launchApp(tester, data: QaData.empty, location: '/home');
    await qaGuard(app, () async {
      final repo = repoOf(app);
      final card = await app.real(
        () => repo.addCard(catalogId: 'adcb-365-cashback', last4: '4321'),
      );
      app.container.invalidate(myCardsProvider);
      await app.go('/cards');
      await tapAt(tester, app, find.byType(CreditCardVisual));
      await app.settle(4);

      await tapKey(tester, app, 'edit_card_details');
      await tester.enterText(
        find.byKey(const Key('edit_card_nickname')),
        'Groceries card',
      );
      await tapKey(tester, app, 'edit_card_save');
      expect((await app.real(repo.myCards)).single.nickname, 'Groceries card');

      await tapKey(tester, app, 'edit_card_details');
      await tapKey(tester, app, 'edit_card_remove');
      await tapKey(tester, app, 'confirm_remove_card');
      expect(await app.real(repo.myCards), isEmpty);
      expect(
        find.byKey(const Key('edit_card_details')),
        findsNothing,
        reason: 'the card\'s page closed with it',
      );

      await undo(tester, app);
      final back = (await app.real(repo.myCards)).single;
      expect(back.id, card.id);
      expect(back.nickname, 'Groceries card');
    });
    await shutDown(tester);
  });

  testWidgets('an account\'s bank and digits are edited; delete has Undo', (
    tester,
  ) async {
    final app = await launchApp(tester, data: QaData.empty, location: '/home');
    await qaGuard(app, () async {
      final repo = repoOf(app);
      await app.real(
        () => repo.addBankAccount(
          bank: 'Mashreq',
          name: 'Current',
          kind: BankAccountKind.current,
          balance: 900,
        ),
      );
      invalidateLedgerIn(app.container);
      await app.go('/cards');
      await tapAt(tester, app, find.byType(AccountCardVisual));
      await app.settle(4);

      await tapKey(tester, app, 'edit_account_details');
      await tester.enterText(find.byKey(const Key('edit_account_bank')), 'Wio');
      await tester.enterText(
        find.byKey(const Key('edit_account_last4')),
        '7788',
      );
      await tapKey(tester, app, 'edit_account_save');
      var account = (await app.real(repo.bankAccounts)).single;
      expect(account.bank, 'Wio');
      expect(account.last4, '7788');
      expect(account.balance, 900);

      await tapKey(tester, app, 'edit_account_details');
      await tapKey(tester, app, 'edit_account_delete');
      await tapKey(tester, app, 'confirm_delete_asset');
      expect(await app.real(repo.bankAccounts), isEmpty);

      await undo(tester, app);
      account = (await app.real(repo.bankAccounts)).single;
      expect(account.bank, 'Wio');
    });
    await shutDown(tester);
  });

  testWidgets('a spotted "Card ending" is removed, then comes back with Undo', (
    tester,
  ) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/home',
      seed: (PulseDatabase db) => db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              id: 'spot1',
              type: 'unconfirmed',
              name: 'Card ending 9911',
              institution: const Value('Emirates NBD'),
              last4: const Value('9911'),
            ),
          ),
    );
    await qaGuard(app, () async {
      final repo = repoOf(app);
      await app.go('/cards');
      await tapKey(tester, app, 'spotted_spot1');
      expect(find.text('Add this card'), findsOneWidget);
      await tapKey(tester, app, 'spotted_remove');
      await tapKey(tester, app, 'confirm_delete_asset');
      expect(await app.real(repo.spottedAccounts), isEmpty);
      expect(find.byKey(const Key('spotted_spot1')), findsNothing);

      await undo(tester, app);
      expect((await app.real(repo.spottedAccounts)).single.id, 'spot1');
      expect(find.byKey(const Key('spotted_spot1')), findsOneWidget);
    });
    await shutDown(tester);
  });

  testWidgets('categories: hide, show again, and rename your own', (
    tester,
  ) async {
    final app = await launchApp(tester, data: QaData.empty, location: '/home');
    await qaGuard(app, () async {
      final repo = repoOf(app);
      final pets = await app.real(() => repo.createCategory(name: 'Pets'));
      app.container.invalidate(categoriesProvider);
      await app.go('/categories');

      await tapAt(tester, app, find.widgetWithText(ListRow, 'Travel'));
      await tapKey(tester, app, 'category_hide');
      expect(
        (await app.real(repo.categories)).map((c) => c.id),
        isNot(contains('travel')),
      );
      // The Hidden list is at the end of the page.
      final list = find
          .descendant(
            of: find.byType(CategoriesScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('category_show_travel')),
        300,
        scrollable: list,
      );
      expect(find.byKey(const Key('hidden_categories')), findsOneWidget);

      await tapKey(tester, app, 'category_show_travel');
      expect(
        (await app.real(repo.categories)).map((c) => c.id),
        contains('travel'),
      );
      expect(find.byKey(const Key('hidden_categories')), findsNothing);

      await tapAt(tester, app, find.widgetWithText(ListRow, 'Pets'));
      await tester.enterText(find.byKey(const Key('category_name')), 'Dog');
      await tapKey(tester, app, 'category_save');
      expect(
        (await app.real(repo.categories))
            .firstWhere((c) => c.id == pets.id)
            .label,
        'Dog',
      );
      expect(find.widgetWithText(ListRow, 'Dog'), findsOneWidget);
    });
    await shutDown(tester);
  });
}
