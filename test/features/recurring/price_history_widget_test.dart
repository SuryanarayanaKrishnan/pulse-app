import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/recurring_overrides.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/recurring_providers.dart';

import 'recurring_widget_test.dart' show Rec, open, reveal;

/// A subscription's price history and where each detail came from (#340).
/// Every name and amount is made up.
Transaction _charge(int i, int month, double amount) => Transaction(
  id: 'p$i',
  merchant: 'Example Stream',
  amount: amount,
  category: SpendCategory.entertainment,
  date: DateTime(2026, month, 5, 9),
  source: TxSource.sms,
  sources: const ['sms'],
  cardId: 'fixture',
  accountLabel: 'Test account',
);

/// Monthly from March to November 2026 ("today" is 14 November): 39 three
/// times, then 45, 49 and 55 twice each.
List<Transaction> _ledger() {
  const amounts = [39.0, 39.0, 39.0, 45.0, 45.0, 49.0, 49.0, 55.0, 55.0];
  return [
    for (var i = 0; i < amounts.length; i++) _charge(i, 3 + i, amounts[i]),
  ];
}

void main() {
  ProviderContainer container(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));

  Future<void> openStream(WidgetTester tester) async {
    await open(tester, Rec(), ledger: _ledger());
    await reveal(tester, find.text('Example Stream').last);
    await tester.tap(find.text('Example Stream').last);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
  }

  testWidgets('price history: newest three, the rest behind Earlier prices', (
    tester,
  ) async {
    await openStream(tester);
    final list = find.byKey(const Key('rec_price_history'));
    await reveal(tester, list);
    expect(find.text('Price history'), findsOneWidget);
    // Newest first, each with the change from the one before.
    final latest = find.byKey(const Key('rec_price_2026_10_5'));
    expect(
      find.descendant(of: latest, matching: find.text('Since 5 Oct 2026')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: latest, matching: find.text('Up AED 6 · 12.2%')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('rec_price_2026_8_5')), findsOneWidget);
    expect(find.byKey(const Key('rec_price_2026_6_5')), findsOneWidget);
    // The first price folds away until asked for.
    expect(find.byKey(const Key('rec_price_2026_3_5')), findsNothing);
    final more = find.byKey(const Key('rec_price_more'));
    expect(find.text('Earlier prices'), findsOneWidget);
    expect(find.text('1 more'), findsOneWidget);
    await reveal(tester, more);
    await tester.tap(find.text('Earlier prices'));
    await tester.pump(const Duration(milliseconds: 600));
    final first = find.byKey(const Key('rec_price_2026_3_5'));
    expect(first, findsOneWidget);
    expect(
      find.descendant(of: first, matching: find.text('First seen')),
      findsOneWidget,
    );
  });

  testWidgets('where each detail came from, and "You set this" after an edit', (
    tester,
  ) async {
    await openStream(tester);
    final origin = find.byKey(const Key('rec_origin'));
    await reveal(tester, origin);
    expect(find.text('Where this came from'), findsOneWidget);
    expect(find.text('From a bank text · fairly sure'), findsOneWidget);
    await tester.tap(find.text('Where this came from'));
    await tester.pump(const Duration(milliseconds: 600));
    final price = find.byKey(const Key('rec_origin_price'));
    expect(
      find.descendant(
        of: price,
        matching: find.text('From a bank text · fairly sure'),
      ),
      findsOneWidget,
    );
    // The person sets the price: theirs from now on, over what was found.
    final s = (await container(tester).read(recurringSeriesProvider.future))
        .singleWhere((x) => x.merchant == 'Example Stream');
    await tester.runAsync(
      () =>
          container(tester)
              .read(recurringOverridesProvider.notifier)
              .save(RecOverride(key: s.key, amountMinor: 5000)),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      find.descendant(of: price, matching: find.text('You set this')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('rec_origin_cadence')),
        matching: find.text('From a bank text · fairly sure'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('some set by you'), findsOneWidget);
  });

  testWidgets('a bill that moves every month shows no price history', (
    tester,
  ) async {
    await open(tester, Rec());
    expect(find.text('Powergrid'), findsOneWidget);
    await tester.tap(find.text('Powergrid'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const Key('rec_history')), findsOneWidget);
    expect(find.text('Price history'), findsNothing);
  });

  testWidgets('a steady price says so in one line', (tester) async {
    await open(tester, Rec());
    await reveal(tester, find.text('Streamly').last);
    await tester.tap(find.text('Streamly').last);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    final same = find.byKey(const Key('rec_price_same'));
    await reveal(tester, same);
    expect(find.textContaining('Same price, AED 39, since'), findsOneWidget);
    // Typed in by hand in the fixture ledger: the person's own.
    await reveal(tester, find.byKey(const Key('rec_origin')));
    expect(find.text('Added by you'), findsWidgets);
  });
}
