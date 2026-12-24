import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/utils/money.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/splits_util.dart';

import '../journeys/journey_kit.dart';

/// #632 through the real app over a real (in-memory) ledger: a split group
/// kept in rupees, made on the New group sheet; an expense typed in dirhams
/// goes into it converted at the rate and shows both; balances, settle-up
/// lines and totals read in the group's currency; the totals across groups
/// in the home currency. Then the group is moved back to dirhams on its
/// edit sheet (convert, with undo). Synthetic names and amounts only.
void main() {
  Future<List<SplitGroup>> groups(Journey j) {
    j.app.container.invalidate(splitGroupsProvider);
    return j.app.real(() => j.app.container.read(splitGroupsProvider.future));
  }

  Future<double> aedToInr(Journey j) async {
    final book = await j.app.real(
      () => j.app.container.read(priceBookProvider.future),
    );
    return book.fxTo('AED', 'INR')!;
  }

  bool shows(Journey j, String text) =>
      j.app.visibleText.any((t) => t.contains(text));

  Future<SplitGroup> makeRupeeGroup(Journey j) async {
    await j.app.go('/splits');
    await j.tapKey('splits-create-group');
    expect(find.text('New group'), findsWidgets);
    await j.type('group-name', 'Goa trip');
    await j.type('group-person', 'Asha');
    await j.tapKey('group-person-add');
    // The home currency (AED) is picked to start with.
    expect(
      find.descendant(
        of: find.byKey(const Key('split-group-currency')),
        matching: find.text('Dirhams (AED)'),
      ),
      findsOneWidget,
    );
    await j.tapKey('split-group-currency-INR');
    await j.tap(find.text('Create group'));
    await j.settle(8);
    final g = (await groups(j)).single;
    expect(g.name, 'Goa trip');
    expect(g.currency, 'INR');
    return g;
  }

  for (final (dark, scale) in [(false, 1.0), (true, 2.0)]) {
    testWidgets(
      'a rupee group: a dirham expense converts and shows both; balances '
      'in rupees, totals in dirhams; convert back with undo '
      '(dark $dark, text x$scale)',
      (tester) async {
        await journey(tester, dark: dark, textScale: scale, (j) async {
          final rate = await aedToInr(j);
          final g = await makeRupeeGroup(j);
          final asha = g.members.firstWhere((m) => m.name == 'Asha');

          // Add an expense Asha paid, typed in dirhams.
          await j.app.go('/group/${g.id}');
          await j.tapKey('group-add-expense');
          await j.tapKey('group-add-new');
          expect(find.text('Add expense'), findsWidgets);
          await j.type('split-title', 'Houseboat');
          // The amount starts in the group's currency.
          expect(
            find.descendant(
              of: find.byKey(const Key('split-amount')),
              matching: find.text('₹'),
            ),
            findsOneWidget,
          );
          await j.tap(find.byKey(const Key('holding_currency')).last);
          await j.tap(find.byKey(const Key('holding_currency_AED')).last);
          await j.type('split-amount', '100');
          final inrMinor = (10000 * rate).round();
          final converted = Money.fmt(inrMinor / 100, 'INR');
          final note = tester.widget<Text>(
            find.byKey(const Key('split-converted')),
          );
          expect(note.data, contains('Adds $converted to Goa trip'));
          await j.tapKey('split-save');
          await j.settle(8);

          final saved = (await groups(j)).single;
          final e = saved.expenses.single;
          expect((e.amount * 100).round(), inrMinor);
          expect(e.originalAmount, 100);
          expect(e.originalCurrency, 'AED');
          expect(e.paidBy, asha.id);
          final mine = groupBalances(saved)['me']!;
          expect((mine * -100).round(), (inrMinor / 2).round());

          // The group's page: rupees, with the dirhams paid beside it.
          await j.app.go('/group/${g.id}');
          expect(shows(j, 'Asha paid AED 100.00'), isTrue);
          expect(shows(j, converted), isTrue);
          final owe = Money.fmt(-mine, 'INR');
          expect(
            shows(j, 'You owe $owe'),
            isTrue,
            reason: '${j.app.visibleText}',
          );
          expect(shows(j, 'in total, in rupees'), isTrue);
          expect(shows(j, 'AED'), isTrue);

          // Splits: Asha's line in rupees, the total across in dirhams.
          await j.app.go('/splits');
          expect(shows(j, 'You owe $owe'), isTrue);
          final totalAed = (-mine / rate * 100).round() / 100;
          final hm = j.app.container.read(homeMoneyProvider);
          expect(
            shows(j, '${hm.fmt(totalAed, decimals: false)} you owe'),
            isTrue,
            reason: '${j.app.visibleText}',
          );

          // Back to dirhams: the sheet says what each choice does first.
          await j.app.go('/group/${g.id}');
          await j.tapKey('group-edit');
          await j.tapKey('split-group-currency-AED');
          await j.tapKey('edit-group-save');
          expect(find.text('Change to dirhams?'), findsOneWidget);
          expect(
            find.byKey(const Key('group-currency-convert')),
            findsOneWidget,
          );
          await j.tapKey('group-currency-convert');
          await j.settle(8);
          var after = (await groups(j)).single;
          expect(after.currency, 'AED');
          expect(
            after.expenses.single.amount,
            100,
            reason: 'paid in dirhams: back to exactly that',
          );
          expect(after.expenses.single.converted, isFalse);
          expect(groupBalances(after)['me'], -50);
          expect(shows(j, 'Goa trip converted to dirhams'), isTrue);

          // Undo puts every number back.
          await tester.tap(find.text('Undo').last);
          await j.settle(8);
          after = (await groups(j)).single;
          expect(after.currency, 'INR');
          expect((after.expenses.single.amount * 100).round(), inrMinor);
          expect(after.expenses.single.originalCurrency, 'AED');
        });
      },
    );
  }

  testWidgets('with home currency INR a new group starts in rupees, and an '
      'old dirham group keeps its own', (tester) async {
    await journey(tester, (j) async {
      final old = await j.app.real(
        () => j.app.container
            .read(repositoryProvider)
            .createSplitGroup(name: 'Flat', currency: 'AED'),
      );
      await j.app.real(
        () => j.app.container
            .read(homeCurrencyProvider.notifier)
            .set(HomeCurrency.inr),
      );
      invalidateLedgerIn(j.app.container);
      await j.app.go('/splits');
      await j.tapKey('splits-view-groups');
      await j.tapKey('splits-new-group');
      // Picked for them: the home currency.
      expect(
        find.descendant(
          of: find.byKey(const Key('split-group-currency')),
          matching: find.text('Rupees (₹)'),
        ),
        findsOneWidget,
      );
      await j.type('group-name', 'Diwali');
      await j.tap(find.text('Create group'));
      await j.settle(8);
      final all = {for (final g in await groups(j)) g.name: g.currency};
      expect(all, {'Flat': 'AED', 'Diwali': 'INR'});
      expect(all[old.name], 'AED');
    });
  });
}
