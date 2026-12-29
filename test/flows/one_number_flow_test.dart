import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/ai/assistant_providers.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/recurring_overrides.dart';
import 'package:pulse/data/insights.dart';
import 'package:pulse/data/local/budget_plan_store.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/recurring_providers.dart';

import 'flow_harness.dart';

/// #724: what is left to spend is one number, never more than the cash, and
/// a bill typed in setup comes off it once.
void main() {
  RecOverride rent(double aed, {int day = 5}) => RecOverride(
    key: 'rent',
    manual: true,
    name: 'Rent',
    amountMinor: (aed * 100).round(),
    cadence: 'monthly',
    nextOn: CalDate(2026, 12, day),
    categoryId: 'rent',
  );

  Future<Flow> open({double? balance}) async {
    final f = await Flow.open(
      now: dubai(2026, 12, 2, 9),
      payday: 1,
      seed: (f) async {
        for (final (cat, aed) in [
          ('rent', 5000.0),
          ('groceries', 2000.0),
          ('dining', 1000.0),
        ]) {
          await f.repo.setBudget(await f.category(cat), aed);
        }
        if (balance != null) {
          await f.repo.addBankAccount(
            bank: 'Test bank',
            name: 'Current',
            kind: BankAccountKind.current,
            balance: balance,
          );
        }
      },
    );
    return f;
  }

  Future<SafeToSpend> safe(Flow f) {
    f.refresh();
    return f.c.read(safeToSpendProvider.future);
  }

  test('a low balance caps it; an unknown one does not make it 0', () async {
    final low = await safe(await open(balance: 1200));
    expect(low.available, 1200);
    expect(low.cashDecides, isTrue);
    final unknown = await safe(await open());
    expect(unknown.basis, SafeBasis.flex);
    expect(unknown.available, 3000);
    expect(unknown.cash.isFinite, isFalse);
  });

  test('typed rent the plan already holds is not taken off twice', () async {
    final f = await open(balance: 20000);
    expect((await safe(f)).available, 3000);
    await f.c.read(recurringOverridesProvider.notifier).save(rent(5000));
    var s = await safe(f);
    expect(s.bills, 5000);
    expect(s.billLines.single.name, 'Rent');
    expect(s.billsInPlan, 5000);
    expect(s.available, 3000, reason: 'the rent line holds it');
    // Dearer than the line: only the part it does not cover comes off.
    await f.c.read(recurringOverridesProvider.notifier).save(rent(5400));
    s = await safe(f);
    expect(s.billsInPlan, 5000);
    expect(s.available, 2600);
  });

  test('Ask Pulse says the very number Home shows', () async {
    final f = await open(balance: 20000);
    await f.c.read(recurringOverridesProvider.notifier).save(rent(5000));
    final home = await safe(f);
    final env = f.c.read(assistantEnvProvider)((_) {});
    final asked = await env.safeToSpend();
    expect(asked.available, home.available);
    expect(asked.basis, home.basis);
    expect(asked.billsInPlan, 5000);
  });

  test('the cash limit keeps the rent back until it is paid, once', () async {
    final f = await open(balance: 6000);
    await f.c.read(recurringOverridesProvider.notifier).save(rent(5000));
    var s = await safe(f);
    expect(s.available, 1000);
    expect(s.cashDecides, isTrue);
    // Paid three days early, under the landlord's name, from the bank.
    final bank = (await f.repo.bankAccounts()).single;
    await f.repo.addManualTransaction(
      merchant: 'Palm Homes',
      amount: 5000,
      category: await f.category('rent'),
      accountId: bank.id,
      date: dubai(2026, 12, 2, 10),
    );
    f.setNow(dubai(2026, 12, 2, 12));
    s = await safe(f);
    expect(s.bills, 0);
    expect(s.cash, 1000);
    expect(s.available, 1000, reason: 'the same before and after paying');
  });

  // The plan holds the rent once, and the payment lands once, wherever it
  // was filed: the number must not move when the rent is paid.
  for (final mode in BudgetMode.values) {
    for (final filed in ['rent', 'other', 'transfer']) {
      test('${mode.name}: rent paid and filed under $filed is counted '
          'once', () async {
        final f = await open(balance: 50000);
        await f.c.read(budgetPlanServiceProvider).setMode(mode);
        await f.c.read(recurringOverridesProvider.notifier).save(rent(5000));
        final before = await safe(f);
        expect(before.available, 3000);
        await f.repo.addManualTransaction(
          merchant: 'Palm Homes',
          amount: 5000,
          category: filed == 'transfer'
              ? const SpendCategory(
                  'transfer',
                  'Transfer',
                  kind: CategoryKind.transfer,
                )
              : await f.category(filed),
          date: dubai(2026, 12, 2, 10),
        );
        f.setNow(dubai(2026, 12, 2, 12));
        final after = await safe(f);
        expect(after.bills, 0);
        expect(after.available, 3000);
        // And real spending after it still comes off.
        await f.spend('Shop', 100, 'groceries', at: dubai(2026, 12, 2, 11));
        expect((await safe(f)).available, 2900);
      });
    }
  }

  test('rent paid the day before the month began is not free money', () async {
    final f = await open(balance: 50000);
    await f.c.read(budgetPlanServiceProvider).setMode(BudgetMode.category);
    await f.c.read(recurringOverridesProvider.notifier).save(rent(5000));
    await f.spend('Palm Homes', 5000, 'rent', at: dubai(2026, 11, 30, 10));
    final s = await safe(f);
    expect(s.bills, 0);
    expect(s.available, 3000);
  });

  test('a rent the plan does not hold comes off once', () async {
    final f = await open(balance: 50000);
    await f.c
        .read(recurringOverridesProvider.notifier)
        .save(
          rent(1000).copyWith(name: 'Money sent home', categoryId: 'family'),
        );
    expect((await safe(f)).available, 2000);
    await f.spend('Exchange', 1000, 'other', at: dubai(2026, 12, 2, 10));
    f.setNow(dubai(2026, 12, 2, 12));
    expect((await safe(f)).available, 2000);
  });

  test('spending with no budget and no balance is not known, not 0', () async {
    final f = await Flow.open(now: dubai(2026, 12, 2, 9), payday: 1);
    await f.spend('Shop', 80, 'groceries', at: dubai(2026, 12, 2, 8));
    expect((await safe(f)).known, isFalse);
  });
}
