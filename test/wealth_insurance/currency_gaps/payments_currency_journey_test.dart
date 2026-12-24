import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/utils/money.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/transactions/edit_tx_sheet.dart';
import 'package:pulse/features/transactions/tx_detail_sheet.dart';
import 'package:pulse/features/transactions/tx_tile.dart';

import '../../flows/flow_harness.dart' show dubai;
import '../../qa/harness.dart';
import '../journeys/journey_kit.dart';

/// #635 through the real app over a real (in-memory) database: a payment
/// made in rupees reads in rupees on every screen that shows one payment
/// (the Activity row, a search result, its sheet, the edit sheet before and
/// after saving, Review), with home currency INR. A dollar payment reads in
/// dollars and an AED card payment in AED. With home currency AED every
/// payment reads exactly as before, at its AED figure. Synthetic data.
/// [text] on a payment row (not a day total or a chart).
Finder _onRow(String text) =>
    find.descendant(of: find.byType(TxTile), matching: find.text(text));

void main() {
  Future<void> seed(Journey j) async {
    final c = j.app.container;
    final repo = c.read(repositoryProvider);
    final card = await j.app.real(
      () => repo.addCard(catalogId: 'adcb-365-cashback', last4: '4321'),
    );
    final paid = dubai(2026, 12, 20, 12);
    for (final (id, minor, ccy, name) in [
      ('inr-1', 100000, 'INR', 'Example Bazaar'),
      ('usd-1', 2000, 'USD', 'Example Cloud'),
      ('aed-1', 21450, 'AED', 'Example Mart'),
    ]) {
      await j.app.real(
        () => j.app.db!
            .into(j.app.db!.transactions)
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
    }
    invalidateLedgerIn(c);
    await j.settle(4);
  }

  Future<void> setHome(Journey j, HomeCurrency h) async {
    await j.app.real(
      () => j.app.container.read(homeCurrencyProvider.notifier).set(h),
    );
    invalidateLedgerIn(j.app.container);
    await j.settle(4);
  }

  Future<void> openRow(Journey j, String merchant) async {
    final row = find.descendant(
      of: find.byType(TxTile),
      matching: find.text(merchant),
    );
    await j.tester.ensureVisible(row);
    await j.settle(1);
    await j.tester.tap(row);
    await j.settle(4);
    expect(find.byType(TxDetailSheet), findsOneWidget);
  }

  Future<void> openEdit(Journey j) async {
    final edit = find.byKey(const Key('tx_edit'));
    await j.tester.ensureVisible(edit);
    await j.settle(1);
    await j.tester.tap(edit);
    await j.settle(4);
    expect(find.byType(EditTxSheet), findsOneWidget);
  }

  Future<void> closeSheets(Journey j) async {
    for (var i = 0; i < 3; i++) {
      final nav = find.byType(Navigator).evaluate();
      if (find.byType(EditTxSheet).evaluate().isEmpty &&
          find.byType(TxDetailSheet).evaluate().isEmpty) {
        break;
      }
      Navigator.of(nav.last).pop();
      await j.settle(3);
    }
  }

  testWidgets('INR home: a rupee payment reads ₹ on every payment screen', (
    tester,
  ) async {
    final j = await Journey.open(tester);
    await qaGuard(j.app, () async {
      await setHome(j, HomeCurrency.inr);
      await seed(j);
      final book = await j.app.real(
        () => j.app.container.read(priceBookProvider.future),
      );
      final inrAsAed = Money.aed(-(100000 * book.fxTo('INR', 'AED')!) / 100);

      await j.app.go('/activity');
      expect(_onRow('-₹1,000.00'), findsOneWidget);
      expect(_onRow('-USD 20.00'), findsOneWidget);
      expect(_onRow('-AED 214.50'), findsOneWidget);
      expect(
        find.text(inrAsAed),
        findsNothing,
        reason: 'the rupee payment never shows its AED figure',
      );

      // A search result is the same row.
      await tester.enterText(
        find.widgetWithText(TextField, 'Search'),
        'Bazaar',
      );
      await j.settle(3);
      expect(_onRow('Example Cloud'), findsNothing);
      expect(_onRow('-₹1,000.00'), findsOneWidget);

      // Its sheet.
      await openRow(j, 'Example Bazaar');
      expect(
        find.descendant(
          of: find.byType(TxDetailSheet),
          matching: find.textContaining('₹1,000.00'),
        ),
        findsOneWidget,
      );

      // The edit sheet: the amount in rupees, no "charged as" note (the
      // field already says ₹).
      await openEdit(j);
      final field = tester.widget<TextField>(
        find.byKey(const Key('tx_edit_amount')),
      );
      expect(field.controller!.text, '1000');
      expect(
        find.descendant(of: find.byType(EditTxSheet), matching: find.text('₹')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('tx_edit_fx_note')), findsNothing);
      await tester.enterText(find.byKey(const Key('tx_edit_amount')), '1200');
      await j.settle(1);
      await tester.tap(find.byKey(const Key('tx_edit_save')));
      await j.settle(8);
      expect(find.byType(EditTxSheet), findsNothing);
      expect(find.byType(TxDetailSheet), findsNothing);

      // Saved in rupees, and read back in rupees.
      final row = await j.app.real(
        () => (j.app.db!.select(
          j.app.db!.transactions,
        )..where((t) => t.id.equals('inr-1'))).getSingle(),
      );
      expect(row.currency, 'INR');
      expect(row.amountMinor, 120000);
      expect(_onRow('-₹1,200.00'), findsOneWidget);
      expect(_onRow('-₹1,000.00'), findsNothing);
      expect(find.textContaining('AED 1,200'), findsNothing);

      // The dollar payment: the edit sheet says what was charged.
      await tester.enterText(find.widgetWithText(TextField, 'Search'), '');
      await j.settle(3);
      await openRow(j, 'Example Cloud');
      expect(
        find.descendant(
          of: find.byType(TxDetailSheet),
          matching: find.textContaining('USD 20.00'),
        ),
        findsOneWidget,
      );
      await openEdit(j);
      expect(
        find.text('Charged as USD 20.00. A new amount here is in INR.'),
        findsOneWidget,
      );
      await closeSheets(j);

      // Review lists each new payment in its own currency.
      await j.app.go('/review');
      expect(
        find.text('-USD 20.00'),
        findsWidgets,
        reason: '${j.app.visibleText}',
      );
      expect(find.text('-AED 214.50'), findsWidgets);
      // The edited one was looked at, so it is not asked about again.
      expect(find.text('-₹1,200.00'), findsNothing);
      expect(find.text(inrAsAed), findsNothing);
      expect(j.app.errors.drain(), isEmpty);
    });
  });

  testWidgets('AED home: every payment reads as before, at its AED figure', (
    tester,
  ) async {
    final j = await Journey.open(tester);
    await qaGuard(j.app, () async {
      await seed(j);
      final book = await j.app.real(
        () => j.app.container.read(priceBookProvider.future),
      );
      final inrAed = (100000 * book.fxTo('INR', 'AED')!).round();
      final usdAed = (2000 * book.fxTo('USD', 'AED')!).round();

      await j.app.go('/activity');
      expect(_onRow(Money.aed(-inrAed / 100, sign: true)), findsOneWidget);
      expect(_onRow(Money.aed(-usdAed / 100, sign: true)), findsOneWidget);
      expect(_onRow('-AED 214.50'), findsOneWidget);
      // The only ₹ is what the rupee payment, kept in rupees, was paid
      // (#633). A USD payment reads at its AED figure alone, as before.
      expect(find.textContaining('₹'), findsOneWidget);
      expect(find.textContaining('Paid ₹1,000.00'), findsOneWidget);
      expect(find.textContaining('USD'), findsNothing);

      await openRow(j, 'Example Bazaar');
      await openEdit(j);
      final field = tester.widget<TextField>(
        find.byKey(const Key('tx_edit_amount')),
      );
      final aed = inrAed / 100;
      expect(
        field.controller!.text,
        aed == aed.roundToDouble() ? '${aed.round()}' : aed.toStringAsFixed(2),
      );
      expect(
        find.text('Charged as ₹1,000.00. A new amount here is in AED.'),
        findsOneWidget,
      );
      await tester.enterText(find.byKey(const Key('tx_edit_amount')), '50');
      await j.settle(1);
      await tester.tap(find.byKey(const Key('tx_edit_save')));
      await j.settle(8);
      final row = await j.app.real(
        () => (j.app.db!.select(
          j.app.db!.transactions,
        )..where((t) => t.id.equals('inr-1'))).getSingle(),
      );
      expect(row.currency, 'AED');
      expect(row.amountMinor, 5000);
      expect(_onRow('-AED 50.00'), findsOneWidget);
      expect(j.app.errors.drain(), isEmpty);
    });
  });
}
