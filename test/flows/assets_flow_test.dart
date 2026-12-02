import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';

import 'flow_harness.dart';

/// Journey: add what you own and owe, edit it, remove it. Net worth, the
/// Wealth list and safe-to-spend's cash must all follow, and a card balance
/// is a debt, not an asset.
void main() {
  test(
    'adding, editing and removing assets moves net worth and the list',
    () async {
      final f = await Flow.open(now: dubai(2026, 12, 2, 9), payday: 25);
      await f.repo.addBankAccount(
        bank: 'Mashreq',
        name: 'Neo',
        kind: BankAccountKind.current,
        balance: 14250,
      );
      await f.repo.addCard(
        catalogId: 'enbd-skywards-infinite',
        last4: '1234',
        limit: 20000,
        owed: 2500,
      );
      final gold = await f.repo.addAsset(
        name: 'Gold',
        kind: AssetKind.gold,
        value: 18000,
      );
      await f.repo.addAsset(
        name: 'Car loan',
        kind: AssetKind.liability,
        value: 5000,
      );
      f.c.invalidate(netWorthProvider);
      f.c.invalidate(assetsProvider);

      var nw = await f.c.read(netWorthProvider.future);
      // 14,250 cash + 18,000 gold - 5,000 loan - 2,500 card balance
      expect(nw.total, 24750.0);

      await f.repo.updateAsset(gold.id, name: 'Gold 24k', value: 20000);
      f.c.invalidate(netWorthProvider);
      f.c.invalidate(assetsProvider);
      nw = await f.c.read(netWorthProvider.future);
      expect(nw.total, 26750.0);
      expect(
        (await f.c.read(assetsProvider.future))
            .any((a) => a.name == 'Gold 24k'),
        isTrue,
      );

      await f.repo.deleteAsset(gold.id);
      f.c.invalidate(netWorthProvider);
      f.c.invalidate(assetsProvider);
      nw = await f.c.read(netWorthProvider.future);
      expect(nw.total, 6750.0);
      expect(
        (await f.c.read(assetsProvider.future))
            .any((a) => a.name.startsWith('Gold')),
        isFalse,
      );
    },
  );

  test('net worth and cash agree after a payment', () async {
    final f = await Flow.open(now: dubai(2026, 12, 2, 9), payday: 25);
    await f.repo.addBankAccount(
      bank: 'Mashreq',
      name: 'Neo',
      kind: BankAccountKind.current,
      balance: 10000,
    );
    final before = (await f.repo.cashflow()).balanceNow;
    expect(before, 10000.0);
    await f.spend('Carrefour', 250, 'groceries', at: dubai(2026, 12, 2, 12));
    f.refresh();
    // A manual payment is cash out of the cash pot, not of the bank account:
    // it must not leave the bank balance and net worth disagreeing about it.
    final cash = (await f.repo.cashflow()).balanceNow;
    final nw = (await f.repo.netWorth()).total;
    expect(nw, cash, reason: 'net worth and cash agree when only cash exists');
  });
}
