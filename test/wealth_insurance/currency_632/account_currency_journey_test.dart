import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/utils/money.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';

import '../journeys/journey_kit.dart';

/// #632 through the real app over a real (in-memory) ledger: a bank account
/// kept in rupees, added on the Add an account sheet. Its balance and its
/// payments read in rupees; the totals and net worth convert to the home
/// currency. Its currency can be fixed on its edit sheet (the balance keeps
/// its number). Synthetic bank names and amounts only.
void main() {
  Future<List<BankAccount>> accounts(Journey j) {
    j.app.container.invalidate(bankAccountsProvider);
    return j.app.real(() => j.app.container.read(bankAccountsProvider.future));
  }

  Future<double> inrToAed(Journey j) async {
    final book = await j.app.real(
      () => j.app.container.read(priceBookProvider.future),
    );
    return book.fxTo('INR', 'AED')!;
  }

  bool shows(Journey j, String text) =>
      j.app.visibleText.any((t) => t.contains(text));

  Future<BankAccount> addRupeeAccount(Journey j) async {
    await j.app.go('/wealth-section/cash');
    await j.tap(find.text('Add an account'));
    await j.type('add_account_bank', 'Example Bank India');
    // The home currency (AED) to start with; switch to rupees.
    final prefix = find.descendant(
      of: find.byKey(const Key('add_account_balance')),
      matching: find.byKey(const Key('holding_currency')),
    );
    expect(
      find.descendant(of: prefix, matching: find.text('AED')),
      findsOneWidget,
    );
    await j.tap(prefix);
    await j.tap(find.byKey(const Key('holding_currency_INR')).last);
    await j.type('add_account_balance', '100000');
    await j.tapKey('add_account_save');
    await j.settle(8);
    final a = (await accounts(j)).single;
    expect(a.currency, 'INR');
    expect(a.balance, 100000);
    return a;
  }

  Future<void> spendFrom(Journey j, String accountId) => j.app.real(() async {
    final db = j.app.db!;
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            id: 'inr-pay-1',
            accountId: accountId,
            amountMinor: 250000,
            currency: const Value('INR'),
            direction: 'debit',
            categoryId: const Value('groceries'),
            merchantRaw: const Value('Example Mart'),
            merchantNormalized: const Value('Example Mart'),
            // After the balance was typed (the clock is pinned at journeyNow).
            postedAt: journeyNow.add(const Duration(minutes: 1)),
            source: 'sms',
          ),
        );
  });

  for (final (dark, scale) in [(false, 1.0), (true, 2.0)]) {
    testWidgets('a rupee account: balance and payments in rupees, totals '
        'and net worth in dirhams; a label fix keeps the number '
        '(dark $dark, text x$scale)', (tester) async {
      await journey(tester, dark: dark, textScale: scale, (j) async {
        final rate = await inrToAed(j);
        final a = await addRupeeAccount(j);
        await spendFrom(j, a.id);
        invalidateLedgerIn(j.app.container);
        await j.settle(4);

        final now = (await accounts(j)).single;
        expect(now.balance, 97500, reason: 'in rupees, less the ₹2,500');
        expect(now.monthOut, 2500);

        // The list: the account in rupees, the total in dirhams.
        await j.app.go('/wealth-section/cash');
        expect(
          shows(j, Money.fmt(97500, 'INR', decimals: false)),
          isTrue,
          reason: '${j.app.visibleText}',
        );
        final hm = j.app.container.read(homeMoneyProvider);
        expect(
          shows(j, hm.fmt(2500 * rate, decimals: false)),
          isTrue,
          reason: 'month out, converted: ${j.app.visibleText}',
        );

        // Net worth counts it converted, with its rupees kept.
        final line = (await j.assets()).firstWhere(
          (x) => x.id == 'account:${a.id}',
        );
        expect(line.value, aedClose(97500 * rate));
        expect(line.originalMinor, 9750000);
        expect(line.originalCurrency, 'INR');
        expect(await j.total(), aedClose(97500 * rate));

        // Its page: the payment in rupees.
        await j.tapKey('account-row-${a.id}');
        await j.settle(6);
        await j.reveal(find.text('Example Mart'));
        expect(shows(j, '-₹2,500.00'), isTrue, reason: '${j.app.visibleText}');
        expect(shows(j, Money.fmt(2500, 'INR', decimals: false)), isTrue);

        // Fix the label: it was dirhams all along. Same number.
        await j.tapKey('edit_account_details');
        await j.tapKey('edit_account_currency_AED');
        expect(
          find.byKey(const Key('edit_account_currency_note')),
          findsOneWidget,
        );
        await j.tapKey('edit_account_save');
        await j.settle(8);
        final fixed = (await accounts(j)).single;
        expect(fixed.currency, 'AED');
        expect(fixed.balance, 97500, reason: 'a label fix moves no number');
        expect(await j.total(), aedClose(97500));
      });
    });
  }

  testWidgets('with home currency INR a new account starts in rupees and '
      'counts exactly; an AED one converts', (tester) async {
    await journey(tester, (j) async {
      await j.app.real(
        () => j.app.container
            .read(homeCurrencyProvider.notifier)
            .set(HomeCurrency.inr),
      );
      invalidateLedgerIn(j.app.container);
      await j.app.go('/wealth-section/cash');
      await j.tap(find.text('Add an account'));
      await j.type('add_account_bank', 'Example Bank India');
      expect(
        find.descendant(
          of: find.byKey(const Key('add_account_balance')),
          matching: find.text('₹'),
        ),
        findsOneWidget,
      );
      await j.type('add_account_balance', '50000');
      await j.tapKey('add_account_save');
      await j.settle(8);
      await j.app.real(
        () => j.app.container
            .read(repositoryProvider)
            .addBankAccount(
              bank: 'Example Bank UAE',
              name: 'Current',
              kind: BankAccountKind.current,
              balance: 1000,
              currency: 'AED',
            ),
      );
      final all = {
        for (final a in await accounts(j)) a.bank: (a.currency, a.balance),
      };
      expect(all, {
        'Example Bank India': ('INR', 50000.0),
        'Example Bank UAE': ('AED', 1000.0),
      });
      final book = await j.app.real(
        () => j.app.container.read(priceBookProvider.future),
      );
      final aedInInr = 1000 * book.fxTo('AED', 'INR')!;
      expect(await j.total(), closeTo(50000 + aedInInr, 0.02));
    });
  });
}
