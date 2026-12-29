import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/core/utils/money.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/providers.dart';

import '../../flows/flow_harness.dart' show dubai;
import '../../qa/harness.dart';

/// #579 through the real app: with home currency INR an AED card payment and
/// a rupee payment both count in the budget in ₹, and the Budget screen, the
/// Home budget tile and cash flow show ₹. Switching back to AED shows the
/// AED figures again.
void main() {
  testWidgets('INR home: budget, Home tile and cash flow in ₹, then AED', (
    tester,
  ) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 10, 9);
    addTearDown(() => AppClock.source = prev);
    final kv = MemoryKvStore()..data[HomeCurrencyController.storageKey] = 'INR';
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/budget',
      overrides: [kvStoreProvider.overrideWithValue(kv)],
      seed: (db) async {
        // A ₹10,000 groceries budget for December.
        await db
            .into(db.budgets)
            .insert(
              BudgetsCompanion.insert(
                id: 'b1',
                categoryId: 'groceries',
                month: '2026-12-01',
                limitMinor: 1000000,
              ),
            );
      },
    );
    await qaGuard(app, () async {
      final c = app.container;
      expect(c.read(homeCurrencyProvider), HomeCurrency.inr);
      final repo = c.read(repositoryProvider);
      final card = await app.real(
        () => repo.addCard(catalogId: 'adcb-365-cashback', last4: '4321'),
      );
      final paid = dubai(2026, 12, 9, 12);
      // The AED payment is stored in AED, as a card alert brings it in. A
      // typed payment with no currency books in the home currency since
      // #580, so with INR home it could not stand for an AED payment (#599).
      Future<void> pay(String id, int minor, String ccy, String name) =>
          app.real(
            () => app.db!
                .into(app.db!.transactions)
                .insert(
                  TransactionsCompanion.insert(
                    id: id,
                    accountId: card.id,
                    amountMinor: minor,
                    currency: Value(ccy),
                    direction: 'debit',
                    categoryId: const Value('groceries'),
                    merchantRaw: Value(name),
                    merchantNormalized: Value(name),
                    postedAt: paid,
                    source: 'manual',
                  ),
                ),
          );
      await pay('aed-1', 20000, 'AED', 'Carrefour');
      await pay('inr-1', 100000, 'INR', 'BigBasket');
      void refresh() => c
        ..invalidate(budgetProvider)
        ..invalidate(budgetPlanProvider)
        ..invalidate(currentFlexPlanProvider)
        ..invalidate(transactionsProvider)
        ..invalidate(cashflowProvider)
        ..invalidate(safeToSpendProvider);
      refresh();
      await app.settle(10);

      // Both payments count, in rupees at the rate.
      final o = await app.real(
        () => c.read(repositoryProvider).budgetOverview(),
      );
      final book = await app.real(
        () => (c.read(repositoryProvider) as LocalPulseRepository).fxBook(),
      );
      final aedInInr = (20000 * book.fxTo('AED', 'INR')!).round();
      expect((o.spent * 100).round(), aedInInr + 100000);
      expect(o.planned, 10000);
      String inr(num v) => Money.fmt(v, 'INR', decimals: false);

      // Budget screen: the hero caption and the category row in ₹.
      expect(
        find.textContaining('${inr(o.spent)} spent of ${inr(o.planned)}'),
        findsOneWidget,
        reason: app.visibleText.join(' | '),
      );
      expect(
        find.textContaining('AED'),
        findsNothing,
        reason: [
          for (final t in app.visibleText)
            if (t.contains('AED')) t,
        ].join(' | '),
      );

      // Cash flow (the forecast chart and the money flow) in ₹.
      Future<void> pick(String key) async {
        final chip = find.byKey(Key('chart-chip-$key'));
        await tester.ensureVisible(chip);
        await app.settle(2);
        await tester.tap(chip);
        await app.settle(6);
      }

      await pick('forecast');
      final cash = await app.real(() => c.read(cashflowProvider.future));
      expect((cash.months.last.spend * 100).round(), aedInInr + 100000);
      expect(
        find.textContaining(
          'after ${inr(cash.committed)} of bills and card dues',
        ),
        findsOneWidget,
      );
      expect(find.text(inr(cash.projectedEndBalance)), findsOneWidget);
      await pick('flow');
      expect(
        find.bySemanticsLabel(
          RegExp(
            'Cash flow for December: .*${RegExp.escape(inr(o.spent))} spent',
          ),
        ),
        findsOneWidget,
      );

      // Home: the budget tile in ₹.
      await app.go('/home');
      final spent = find.byKey(const Key('home_spent_why'));
      await tester.scrollUntilVisible(
        spent,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await app.settle(2);
      expect(
        find.descendant(of: spent, matching: find.text(inr(o.spent))),
        findsOneWidget,
      );
      expect(find.textContaining('of ${inr(o.planned)}'), findsOneWidget);

      // Back to AED: the AED figures (₹1,000 at the bundled rate is
      // AED 42.50) and AED on the tile.
      await app.real(
        () => c.read(homeCurrencyProvider.notifier).set(HomeCurrency.aed),
      );
      // No manual refresh: the app itself redoes the ledger on a switch.
      await app.settle(10);
      final back = await app.real(
        () => c.read(repositoryProvider).budgetOverview(),
      );
      expect(back.spent, closeTo(242.50, 0.001));
      final aedSpent = find.byKey(const Key('home_spent_why'));
      await tester.scrollUntilVisible(
        aedSpent,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await app.settle(2);
      expect(
        find.descendant(
          of: aedSpent,
          matching: find.text(Money.aed(back.spent, decimals: false)),
        ),
        findsOneWidget,
      );
      expect(kv.data[HomeCurrencyController.storageKey], 'AED');
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });
}
