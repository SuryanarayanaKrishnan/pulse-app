import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/recurring_overrides.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/recurring_providers.dart';

import '../../flows/flow_harness.dart' show dubai;
import '../../qa/harness.dart';

/// #724 on screen: Home and Budget show the same "left to spend", never more
/// than the cash, and the sheet lists every amount taken off.
void main() {
  Future<QaApp> open(
    WidgetTester tester, {
    double? balance,
    bool rent = false,
    double scale = 1,
    bool dark = false,
  }) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 2, 9);
    addTearDown(() => AppClock.source = prev);
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/budget',
      size: const Size(750, 1334),
      dpr: 2,
      textScale: scale,
      dark: dark,
      seed: (db) async {
        await db.putSetting('paycycle.day', '1');
        for (final (i, (cat, aed)) in [
          ('rent', 5000),
          ('groceries', 2000),
          ('dining', 1000),
        ].indexed) {
          await db
              .into(db.budgets)
              .insert(
                BudgetsCompanion.insert(
                  id: 'b$i',
                  categoryId: cat,
                  month: '2026-12-01',
                  limitMinor: aed * 100,
                ),
              );
        }
      },
    );
    await app.real(() async {
      if (balance != null) {
        await app.container
            .read(repositoryProvider)
            .addBankAccount(
              bank: 'Test bank',
              name: 'Current',
              kind: BankAccountKind.current,
              balance: balance,
            );
      }
      if (rent) {
        await app.container
            .read(recurringOverridesProvider.notifier)
            .save(
              const RecOverride(
                key: 'rent',
                manual: true,
                name: 'Rent',
                amountMinor: 500000,
                cadence: 'monthly',
                nextOn: CalDate(2026, 12, 5),
                categoryId: 'rent',
              ),
            );
      }
    });
    app.container
      ..invalidate(bankAccountsProvider)
      ..invalidate(budgetProvider)
      ..invalidate(safeToSpendProvider);
    await app.settle(8);
    return app;
  }

  Finder inHero(String text) => find.descendant(
    of: find.byKey(const Key('budget_summary')),
    matching: find.textContaining(text, findRichText: true),
  );

  final how = find.descendant(
    of: find.byKey(const Key('budget_summary')),
    matching: find.byKey(const Key('hero_how')),
  );

  // The fake connectivity plugin has no "cancel".
  List<String> errors(QaApp app) => [
    for (final e in app.errors.drain())
      if (!e.contains('MissingPluginException')) e,
  ];

  testWidgets('a low bank balance: one number on both tabs, and the sheet '
      'lists what comes off', (tester) async {
    final app = await open(tester, balance: 6200, rent: true);
    await qaGuard(app, () async {
      final s = app.container.read(safeToSpendProvider).value!;
      expect(s.available, 1200);
      expect(inHero('Left to spend'), findsOneWidget);
      expect(inHero('1,200'), findsWidgets);
      expect(inHero('Left in your plan: AED 8,000'), findsOneWidget);

      await tester.tap(how);
      await app.settle(6);
      expect(find.byKey(const Key('sts_cash')), findsOneWidget);
      expect(find.text('Rent'), findsOneWidget);
      expect(find.text('Bill due 5 Dec'), findsOneWidget);
      expect(find.byKey(const Key('sts_explain')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('sts_free')),
          matching: find.text('AED 1,200'),
        ),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await app.settle(6);

      await app.go('/home');
      expect(
        find.textContaining('AED 1,200 left to spend', findRichText: true),
        findsOneWidget,
      );
      expect(errors(app), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('no bank balance: goes by the budget and says so', (
    tester,
  ) async {
    final app = await open(tester);
    await qaGuard(app, () async {
      expect(inHero('Left to spend'), findsOneWidget);
      expect(inHero('3,000'), findsWidgets);
      await tester.tap(how);
      await app.settle(6);
      expect(find.byKey(const Key('sts_no_cash')), findsOneWidget);
      expect(errors(app), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('"spent of" opens the payments behind it', (tester) async {
    final app = await open(tester, balance: 6200);
    await qaGuard(app, () async {
      await tester.tap(find.byKey(const Key('budget_spent_why')));
      await app.settle(6);
      expect(find.byKey(const Key('sts_free')), findsNothing);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(errors(app), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('fits a small phone at double text size, in the dark', (
    tester,
  ) async {
    final app = await open(
      tester,
      balance: 6200,
      rent: true,
      scale: 2,
      dark: true,
    );
    await qaGuard(app, () async {
      await tester.ensureVisible(how);
      await app.settle(2);
      await tester.tap(how);
      await app.settle(6);
      expect(find.byKey(const Key('sts_cash')), findsOneWidget);
      expect(errors(app), isEmpty);
    });
    await shutDown(tester);
  });
}
