import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;

/// The simple Budget tab, on the real on-device repository: one number for
/// what is left (or over), Over / Close / On track counts, a bar per
/// category, bills as Paid or Due, and spending with no budget called out so
/// the total adds up. Flex groups and charts are one tap away.
void main() {
  testWidgets('Spending but no budget: Build my budget is the first thing', (
    tester,
  ) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 10, 9);
    addTearDown(() => AppClock.source = prev);
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/budget',
    );
    await qaGuard(app, () async {
      final repo = app.container.read(repositoryProvider);
      await app.real(
        () => repo.addManualTransaction(
          merchant: 'Carrefour',
          amount: 250,
          category: SpendCategory.groceries,
          date: dubai(2026, 12, 9, 12),
        ),
      );
      app.container
        ..invalidate(budgetProvider)
        ..invalidate(budgetPlanProvider)
        ..invalidate(transactionsProvider);
      await app.settle(8);
      final build = find.byKey(const Key('budget_set_one'));
      expect(build, findsOneWidget);
      expect(find.byKey(const Key('budget_import_top')), findsOneWidget);
      // On the first screen, without scrolling, and above the spending list.
      final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
      expect(tester.getBottomLeft(build).dy, lessThan(screen.height * 0.6));
      expect(
        tester.getTopLeft(build).dy,
        lessThan(tester.getTopLeft(find.byKey(const Key('line_groceries'))).dy),
      );
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  for (final payday in [1, 25]) {
    testWidgets('Budget at a glance, payday $payday', (tester) async {
      final prev = AppClock.source;
      AppClock.source = () => dubai(2026, 12, 10, 9);
      addTearDown(() => AppClock.source = prev);
      // The budget month for 10 Dec: December (payday 1) or the cycle that
      // began on 25 Nov (payday 25).
      final month = payday == 1 ? '2026-12-01' : '2026-11-01';
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/budget',
        seed: (db) async {
          await db.putSetting('paycycle.day', '$payday');
          var i = 0;
          for (final (cat, aed) in [
            ('groceries', 1000),
            ('dining', 400),
            ('transport', 600),
            ('rent', 5000),
          ]) {
            await db
                .into(db.budgets)
                .insert(
                  BudgetsCompanion.insert(
                    id: 'b${i++}',
                    categoryId: cat,
                    month: month,
                    limitMinor: aed * 100,
                  ),
                );
          }
        },
      );
      await qaGuard(app, () async {
        final repo = app.container.read(repositoryProvider);
        final at = dubai(2026, 12, 9, 12);
        for (final (m, a, c) in [
          ('Carrefour', 1100.0, SpendCategory.groceries),
          ('Talabat', 380.0, SpendCategory.dining),
          ('ENOC', 100.0, SpendCategory.transport),
          ('Landlord', 5000.0, SpendCategory.rent),
          ('Emirates', 700.0, SpendCategory.travel),
        ]) {
          await app.real(
            () => repo.addManualTransaction(
              merchant: m,
              amount: a,
              category: c,
              date: at,
            ),
          );
        }
        app.container
          ..invalidate(budgetProvider)
          ..invalidate(budgetPlanProvider)
          ..invalidate(transactionsProvider);
        await app.settle(8);

        // 7,000 planned, 7,280 spent: over by 280, and the 700 on Travel is
        // why, so it is shown as "Not in your budget".
        final o = await app.real(() => repo.budgetOverview());
        expect(o.planned, 7000);
        expect(o.spent, 7280);
        expect(find.text('Over budget by'), findsOneWidget);
        expect(find.textContaining('7,280 spent of AED 7,000'), findsOneWidget);

        Future<String> count(String s) async {
          final tile = find.byKey(Key('budget_status_$s'));
          await tester.ensureVisible(tile);
          await app.settle(2);
          return tester
              .widgetList<Text>(
                find.descendant(of: tile, matching: find.byType(Text)),
              )
              .first
              .data!;
        }

        expect(await count('over'), '1', reason: 'groceries');
        expect(await count('close'), '1', reason: 'dining at 95%');
        expect(await count('onTrack'), '2', reason: 'transport, rent paid');

        expect(find.text('AED 100 over'), findsOneWidget);
        expect(find.text('AED 20 left'), findsOneWidget);
        expect(find.byKey(const Key('bill_rent')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('bill_rent')),
            matching: find.text('Paid'),
          ),
          findsOneWidget,
        );
        await tester.ensureVisible(
          find.byKey(const Key('budget_unbudgeted_note')),
        );
        expect(
          find.text('AED 700 spent in categories with no amount set.'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('line_travel')), findsOneWidget);

        // Tap "Over": only groceries is left in the list.
        await tester.ensureVisible(find.byKey(const Key('budget_status_over')));
        await tester.tap(find.byKey(const Key('budget_status_over')));
        await app.settle(4);
        expect(find.byKey(const Key('line_groceries')), findsOneWidget);
        expect(find.byKey(const Key('line_dining')), findsNothing);
        expect(find.byKey(const Key('bill_rent')), findsNothing);
        expect(find.byKey(const Key('line_travel')), findsNothing);
        // Tap again: everything is back.
        await tester.tap(find.byKey(const Key('budget_status_over')));
        await app.settle(4);
        expect(find.byKey(const Key('line_dining')), findsOneWidget);

        // Flex groups are one tap away, not on the tab.
        expect(find.byKey(const Key('flex_section')), findsNothing);
        await Scrollable.ensureVisible(
          tester.element(find.byKey(const Key('budget_more_plan'))),
          alignment: 0.3,
        );
        await app.settle(4);
        await tester.tap(find.byKey(const Key('budget_more_plan')));
        await app.settle(8);
        expect(find.byKey(const Key('flex_section')), findsOneWidget);
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });
  }
}
