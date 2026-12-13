import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/activity_kind.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/models.dart';

import '../qa/harness.dart';

// Synthetic payments only.
Transaction _tx(
  SpendCategory category, {
  bool income = false,
  String? transfer,
  String merchant = 'Sample Shop',
  double amount = 100,
  bool excluded = false,
  bool refund = false,
  bool pendingHold = false,
  String currency = 'AED',
  double othersShare = 0,
}) => Transaction(
  id: '${category.id}-$income-$transfer-$amount-$excluded-$refund',
  merchant: merchant,
  amount: amount,
  excluded: excluded,
  refund: refund,
  pendingHold: pendingHold,
  currency: currency,
  othersShare: othersShare,
  category: category,
  date: DateTime(2026, 11, 20),
  source: TxSource.sms,
  cardId: 'c',
  accountLabel: 'Test card',
  isIncome: income,
  transferKind: transfer,
);

void main() {
  group('every payment is exactly one kind', () {
    test('spent', () {
      for (final c in [
        SpendCategory.groceries,
        SpendCategory.dining,
        SpendCategory.shopping,
        SpendCategory.fees,
        SpendCategory.other,
      ]) {
        expect(activityKindOf(_tx(c)), ActivityKind.spent, reason: c.id);
      }
    });
    test('bills', () {
      for (final c in [
        SpendCategory.rent,
        SpendCategory.utilities,
        SpendCategory.telecom,
        SpendCategory.carLoan,
        SpendCategory.homeLoan,
        SpendCategory.education,
        SpendCategory.fixedExpenses,
      ]) {
        expect(activityKindOf(_tx(c)), ActivityKind.bills, reason: c.id);
      }
    });
    test('moved: card bills, own transfers, savings', () {
      expect(
        activityKindOf(_tx(SpendCategory.cardPayments)),
        ActivityKind.moved,
      );
      expect(activityKindOf(_tx(SpendCategory.savings)), ActivityKind.moved);
      expect(
        activityKindOf(_tx(SpendCategory.other, transfer: 'own')),
        ActivityKind.moved,
      );
      // Money arriving from your own other account is a move, not income.
      expect(
        activityKindOf(
          _tx(SpendCategory.salary, income: true, transfer: 'own'),
        ),
        ActivityKind.moved,
      );
    });
    test('money in: salary and refunds', () {
      expect(
        activityKindOf(_tx(SpendCategory.salary, income: true)),
        ActivityKind.moneyIn,
      );
      expect(
        activityKindOf(_tx(SpendCategory.shopping, income: true)),
        ActivityKind.moneyIn,
      );
    });
    test('route names round-trip', () {
      for (final k in ActivityKind.values) {
        expect(ActivityKind.byName(k.name), k);
      }
      expect(ActivityKind.byName('nope'), isNull);
    });
  });

  group('activityNet day total', () {
    test('spending day is negative, payday positive, refund nets back', () {
      expect(
        activityNet([
          _tx(SpendCategory.groceries, amount: 50),
          _tx(SpendCategory.dining, amount: 30),
        ]),
        -80,
      );
      expect(
        activityNet([
          _tx(SpendCategory.salary, income: true, amount: 5000),
          _tx(SpendCategory.groceries, amount: 50),
        ]),
        4950,
      );
      expect(
        activityNet([
          _tx(SpendCategory.shopping, amount: 100),
          _tx(SpendCategory.shopping, amount: 40, refund: true),
        ]),
        -60,
      );
    });

    test('excluded, own moves, holds and non-AED never count', () {
      expect(
        activityNet([
          _tx(SpendCategory.groceries, amount: 50),
          _tx(SpendCategory.shopping, amount: 999, excluded: true),
          _tx(SpendCategory.other, amount: 2000, transfer: 'own'),
          _tx(SpendCategory.dining, amount: 70, pendingHold: true),
          _tx(SpendCategory.shopping, amount: 80, currency: 'USD'),
        ]),
        -50,
      );
    });

    test('a split counts only your share', () {
      expect(
        activityNet([
          _tx(SpendCategory.dining, amount: 200, othersShare: 150),
        ]),
        -50,
      );
    });
  });

  group('Activity filters', () {
    setUp(() => AppClock.source = () => DateTime(2026, 11, 20, 10));
    tearDown(() => AppClock.source = DateTime.now);

    testWidgets('Spent and Money in split the list; All brings it back', (
      tester,
    ) async {
      final app = await launchApp(
        tester,
        data: QaData.demo,
        location: '/activity',
      );
      await app.settle(6);
      expect(find.byKey(const Key('activity_kind_spent')), findsOneWidget);
      // Each day is headed by its net total (designer gap vs
      // Monzo/Revolut/Copilot), keyed by the day label.
      expect(
        find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith(
                'activity_day_total_',
              ),
        ),
        findsWidgets,
      );
      final rows = find.byType(ListTile).evaluate().length;

      await tester.tap(find.byKey(const Key('activity_kind_moneyIn')));
      await app.settle(4);
      // Money in shows income only; a dining payment is gone.
      expect(find.textContaining('Dining & Delivery'), findsNothing);

      await tester.tap(find.byKey(const Key('activity_kind_spent')));
      await app.settle(4);
      expect(find.textContaining('Dining & Delivery'), findsWidgets);
      expect(find.textContaining('Salary ·'), findsNothing);

      await tester.tap(find.text('All'));
      await app.settle(4);
      expect(find.byType(ListTile).evaluate().length, rows);
      expect(app.errors.drain(), isEmpty);
      await shutDown(tester);
    });

    testWidgets('the route can open on one kind', (tester) async {
      final app = await launchApp(
        tester,
        data: QaData.demo,
        location: '/activity?kind=bills',
      );
      await app.settle(6);
      expect(find.textContaining('Dining & Delivery'), findsNothing);
      expect(find.textContaining('Utilities'), findsWidgets);
      expect(app.errors.drain(), isEmpty);
      await shutDown(tester);
    });
  });

  group('Where you spent most', () {
    setUp(() => AppClock.source = () => DateTime(2026, 11, 20, 10));
    tearDown(() => AppClock.source = DateTime.now);

    testWidgets('top merchants show on Home and open their payments', (
      tester,
    ) async {
      // A tall phone so the whole Home is built without scrolling.
      final app = await launchApp(
        tester,
        data: QaData.demo,
        location: '/home',
        size: const Size(1179, 9000),
      );
      await app.settle(8);
      final section = find.byKey(const Key('top_merchants'));
      expect(section, findsOneWidget);
      final tiles = find.descendant(
        of: section,
        matching: find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('top_merchant_'),
        ),
      );
      expect(tiles.evaluate().length, inInclusiveRange(2, 3));
      final key =
          (tiles.evaluate().first.widget.key! as ValueKey<String>).value;
      final name = key.substring('top_merchant_'.length);
      await tester.tap(tiles.first);
      await app.settle(6);
      expect(find.text('Activity'), findsWidgets);
      // The search is filled with that merchant.
      expect(find.widgetWithText(TextField, name), findsOneWidget);
      expect(app.errors.drain(), isEmpty);
      await shutDown(tester);
    });
  });
}
