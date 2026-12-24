import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/splits_util.dart' show toHomeWith;
import 'package:pulse/data/vault_service.dart';
import 'package:pulse/data/why_number.dart';

import '../../flows/flow_harness.dart';

/// #632 on the ledger: a bank account in its own currency. Its balance and
/// money in and out are in it (a payment in another currency converted);
/// net worth and every total convert to the home currency. Synthetic data.
void main() {
  final now = dubai(2026, 12, 10, 9);
  final later = dubai(2026, 12, 10, 11);

  Future<Flow> open() => Flow.open(
    now: now,
    payday: 1,
    overrides: [kvStoreProvider.overrideWithValue(MemoryKvStore())],
  );

  Future<void> pay(
    Flow f,
    String account,
    String id,
    int minor,
    String ccy, {
    bool credit = false,
  }) => f.db
      .into(f.db.transactions)
      .insert(
        TransactionsCompanion.insert(
          id: id,
          accountId: account,
          amountMinor: minor,
          currency: Value(ccy),
          direction: credit ? 'credit' : 'debit',
          categoryId: const Value('groceries'),
          merchantRaw: Value('Shop $id'),
          postedAt: later,
          source: 'sms',
        ),
      );

  test('a rupee account: balance, money in and out in rupees; an AED '
      'payment from it converts; net worth converts to the home currency, '
      'exactly in an INR home', () async {
    final f = await open();
    final book = await (f.repo as LocalPulseRepository).fxBook();
    final aedInr = book.fxTo('AED', 'INR')!;
    final a = await f.repo.addBankAccount(
      bank: 'Example Bank India',
      name: 'Savings',
      kind: BankAccountKind.savings,
      balance: 100000,
      currency: 'INR',
    );
    await pay(f, a.id, 'p1', 250000, 'INR');
    await pay(f, a.id, 'p2', 1000000, 'INR', credit: true);
    await pay(f, a.id, 'p3', 10000, 'AED');
    final acc = (await f.repo.bankAccounts()).single;
    expect(acc.currency, 'INR');
    final aedAsInr = (10000 * aedInr).round();
    expect((acc.balance * 100).round(), 10000000 - 250000 + 1000000 - aedAsInr);
    expect((acc.monthIn * 100).round(), 1000000);
    expect((acc.monthOut * 100).round(), 250000 + aedAsInr);

    final line = (await f.repo.assets()).single;
    expect(line.originalCurrency, 'INR');
    expect(line.originalMinor, (acc.balance * 100).round());
    final inrAed = book.fxTo('INR', 'AED')!;
    expect(line.value, closeTo(acc.balance * inrAed, 0.006));
    expect((await f.repo.netWorth()).total, closeTo(line.value, 0.006));

    // The why sheet: converted, with the rupees beside it.
    final hm = HomeMoney(HomeCurrency.aed, book);
    final why = whyAccountBalance([acc], toHome: toHomeWith(hm), unit: 'AED');
    expect(why.total, closeTo(acc.balance * inrAed, 0.006));
    expect(why.sections.single.rows.single.subtitle, contains('₹'));

    // INR home: the account counts exactly.
    await f.c.read(homeCurrencyProvider.notifier).set(HomeCurrency.inr);
    expect((await f.repo.netWorth()).total, closeTo(acc.balance, 0.006));

    // The vault never reads its rupees as dirhams.
    final sources = sourcesFrom(VaultSourceData(accounts: [acc]));
    expect(sources.single.valueMinor, isNull);
  });

  test('editing an account\'s balance on Wealth in rupees keeps it in '
      'rupees', () async {
    final f = await open();
    final a = await f.repo.addBankAccount(
      bank: 'Example Bank',
      name: 'Current',
      kind: BankAccountKind.current,
      balance: 500,
    );
    expect(a.currency, 'AED');
    await f.repo.updateAsset(
      'account:${a.id}',
      name: 'Current',
      value: 20000,
      currency: 'INR',
    );
    final acc = (await f.repo.bankAccounts()).single;
    expect(acc.currency, 'INR');
    expect(acc.balance, 20000);
  });

  test('a label fix keeps the number the balance reads and counts no '
      'payment twice', () async {
    final f = await open();
    final a = await f.repo.addBankAccount(
      bank: 'Example Bank',
      name: 'Current',
      kind: BankAccountKind.current,
      balance: 1000,
    );
    await pay(f, a.id, 'p1', 40000, 'INR');
    final before = (await f.repo.bankAccounts()).single;
    expect(before.balance, lessThan(1000), reason: 'the rupees converted');
    await f.repo.updateBankAccount(
      a.id,
      bank: 'Example Bank',
      kind: BankAccountKind.current,
      currency: 'INR',
    );
    final after = (await f.repo.bankAccounts()).single;
    expect(after.currency, 'INR');
    expect(after.balance, before.balance);
    // Saving again with no change of currency moves nothing.
    await f.repo.updateBankAccount(
      a.id,
      bank: 'Example Bank',
      kind: BankAccountKind.current,
    );
    expect((await f.repo.bankAccounts()).single.balance, before.balance);
  });
}
