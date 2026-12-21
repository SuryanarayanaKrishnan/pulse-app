import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/transactions/tx_tile.dart';

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;

/// "The user can edit everything the app records": a payment's name, amount
/// and day from its sheet, and many payments at once from Activity (delete,
/// change category), each with Undo.
/// A payment's row in Activity, not its "Where you spent most" tile (#338).
Finder _row(String merchant) =>
    find.descendant(of: find.byType(TxTile), matching: find.text(merchant));

void main() {
  Future<(QaApp, List<Transaction>)> open(WidgetTester tester) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 5, 9);
    addTearDown(() => AppClock.source = prev);
    final app = await launchApp(tester, data: QaData.empty, location: '/home');
    final repo = app.container.read(repositoryProvider);
    final txs = await app.real(() async {
      return [
        for (final (m, a, d) in [
          ('Example Grocer', 80.0, 3),
          ('Example Cafe', 25.0, 4),
          ('Example Fuel', 120.0, 4),
        ])
          await repo.addManualTransaction(
            merchant: m,
            amount: a,
            category: SpendCategory.groceries,
            date: dubai(2026, 12, d, 18),
          ),
      ];
    });
    invalidateLedgerIn(app.container);
    await app.settle();
    return (app, txs);
  }

  Future<List<Transaction>> all(QaApp app) =>
      app.real(() => app.container.read(repositoryProvider).transactions());

  Future<Transaction?> reload(QaApp app, String id) async =>
      (await all(app)).where((t) => t.id == id).firstOrNull;

  Future<void> tapUndo(WidgetTester tester, QaApp app) async {
    final undo = find.widgetWithText(SnackBarAction, 'Undo');
    expect(undo, findsOneWidget);
    await tester.tap(undo);
    await app.settle(8);
  }

  testWidgets('a payment: edit its name and amount, then Undo', (tester) async {
    final (app, txs) = await open(tester);
    await qaGuard(app, () async {
      await app.go('/activity');
      await tester.tap(_row('Example Cafe'));
      await app.settle();
      await tester.tap(find.byKey(const Key('tx_edit')));
      await app.settle();
      expect(find.text('Edit payment'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('tx_edit_merchant')),
        'Example Bistro',
      );
      await tester.enterText(find.byKey(const Key('tx_edit_amount')), '27.5');
      await app.settle();
      await tester.tap(find.byKey(const Key('tx_edit_save')));
      await app.settle(8);
      final edited = (await reload(app, txs[1].id))!;
      expect(edited.merchant, 'Example Bistro');
      expect(edited.amount, 27.5);
      expect(edited.edited, isTrue);
      // Like delete, the sheet closes: the list shows the fix.
      expect(find.text('Edit payment'), findsNothing);
      expect(find.text('Example Bistro'), findsWidgets);
      expect(find.text('Updated Example Bistro'), findsOneWidget);

      await tapUndo(tester, app);
      final back = (await reload(app, txs[1].id))!;
      expect(back.merchant, 'Example Cafe');
      expect(back.amount, 25);
      expect(back.edited, isFalse);
    });
    await shutDown(tester);
  });

  testWidgets('an edited payment says so on its sheet', (tester) async {
    final (app, txs) = await open(tester);
    await app.real(
      () => app.container
          .read(repositoryProvider)
          .editTransaction(txs[0].id, merchant: 'Example Market'),
    );
    invalidateLedgerIn(app.container);
    await app.settle();
    await qaGuard(app, () async {
      await app.go('/activity');
      await tester.tap(_row('Example Market'));
      await app.settle();
      expect(find.text('You set this'), findsOneWidget);
    });
    await shutDown(tester);
  });

  testWidgets('a category you pick says "You set this" and is kept as yours', (
    tester,
  ) async {
    final (app, txs) = await open(tester);
    await qaGuard(app, () async {
      await app.go('/activity');
      await tester.tap(_row('Example Cafe'));
      await app.settle();
      // Typed by hand: every detail is the person's from the start.
      expect(find.text('Added by you'), findsNWidgets(2));
      await tester.tap(find.byKey(const Key('tx_category')));
      await app.settle();
      final shopping = find.text('Shopping').last;
      await tester.ensureVisible(shopping);
      await tester.tap(shopping);
      await app.settle();
      // "Just this one" is already chosen on the scope sheet.
      expect(find.byKey(const ValueKey('scope-once')), findsOneWidget);
      await tester.tap(find.text('Apply'));
      await app.settle(8);
      expect(find.text('You set this'), findsOneWidget);
      final picked = (await reload(app, txs[1].id))!;
      expect(picked.category, SpendCategory.shopping);
      expect(picked.categoryByYou, isTrue);
    });
    await shutDown(tester);
  });

  testWidgets('many payments: Select, pick two, Delete, then Undo', (
    tester,
  ) async {
    final (app, txs) = await open(tester);
    await qaGuard(app, () async {
      await app.go('/activity');
      await tester.tap(find.byKey(const Key('activity_pick_toggle')));
      await app.settle();
      await tester.tap(find.text('Example Grocer'));
      await tester.tap(find.text('Example Fuel'));
      await app.settle();
      await tester.tap(find.byKey(const Key('activity_bulk_delete')));
      await app.settle();
      expect(find.text('Delete 2 payments?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('activity_bulk_delete_confirm')));
      await app.settle(8);
      expect(await reload(app, txs[0].id), isNull);
      expect(await reload(app, txs[2].id), isNull);
      expect(await reload(app, txs[1].id), isNotNull);
      expect(find.text('2 payments deleted'), findsOneWidget);
      // Back to the plain list.
      expect(find.byKey(const Key('activity_bulk_delete')), findsNothing);

      await tapUndo(tester, app);
      expect(await reload(app, txs[0].id), isNotNull);
      expect(await reload(app, txs[2].id), isNotNull);
    });
    await shutDown(tester);
  });

  testWidgets('many payments: Select, pick two, change category, then Undo', (
    tester,
  ) async {
    final (app, txs) = await open(tester);
    await qaGuard(app, () async {
      await app.go('/activity');
      await tester.tap(find.byKey(const Key('activity_pick_toggle')));
      await app.settle();
      await tester.tap(find.text('Example Cafe'));
      await tester.tap(find.text('Example Fuel'));
      await app.settle();
      await tester.tap(find.byKey(const Key('activity_bulk_category')));
      await app.settle();
      final dining = find.text(SpendCategory.dining.label).last;
      await tester.ensureVisible(dining);
      await tester.tap(dining);
      await app.settle(8);
      expect((await reload(app, txs[1].id))!.category, SpendCategory.dining);
      expect((await reload(app, txs[2].id))!.category, SpendCategory.dining);
      expect((await reload(app, txs[0].id))!.category, SpendCategory.groceries);
      expect(
        find.text('2 payments now in ${SpendCategory.dining.label}'),
        findsOneWidget,
      );

      await tapUndo(tester, app);
      expect((await reload(app, txs[1].id))!.category, SpendCategory.groceries);
      expect((await reload(app, txs[2].id))!.category, SpendCategory.groceries);
    });
    await shutDown(tester);
  });
}
