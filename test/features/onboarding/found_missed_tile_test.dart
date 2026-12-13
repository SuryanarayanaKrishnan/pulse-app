import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show BottomSheet;
import 'package:pulse/core/engine/found_missed.dart';
import 'package:pulse/data/everything_found_providers.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/recurring_providers.dart';

import '../../qa/harness.dart';
import 'found_fixture.dart';

/// Synthetic only. "AED X left on the table" beside where-you-spent-most
/// on "Everything found" (#337).
Future<QaApp> _open(
  WidgetTester tester, {
  FoundMissed? missed,
  List<Transaction>? txs,
  bool dark = false,
  double textScale = 1,
}) => launchApp(
  tester,
  data: QaData.empty,
  location: '/everything-found',
  size: const Size(393, 2600),
  dpr: 1,
  dark: dark,
  textScale: textScale,
  overrides: [
    transactionsProvider.overrideWith((ref) async => txs ?? foundFixture()),
    recurringTodayProvider.overrideWithValue(foundToday),
    foundRenewalsProvider.overrideWith((ref) async => const []),
    if (missed != null) foundMissedProvider.overrideWith((ref) async => missed),
  ],
);

const _missed = FoundMissed(
  totalMinor: 4200,
  checked: 9,
  estimated: true,
  categories: [
    MissedCategory(
      categoryId: 'groceries',
      categoryLabel: 'Groceries',
      missedMinor: 2500,
      payments: 3,
      bestTitle: 'Test Grocer Card',
    ),
    MissedCategory(
      categoryId: 'dining',
      categoryLabel: 'Dining & Delivery',
      missedMinor: 1000,
      payments: 2,
      bestTitle: 'Test Dining Card',
    ),
    MissedCategory(
      categoryId: 'transport',
      categoryLabel: 'Transport & Fuel',
      missedMinor: 500,
      payments: 1,
      bestTitle: 'Test Fuel Card',
    ),
    MissedCategory(
      categoryId: 'shopping',
      categoryLabel: 'Shopping',
      missedMinor: 200,
      payments: 1,
      bestTitle: 'Test Grocer Card',
    ),
  ],
);

void main() {
  testWidgets('the tile sits under where-you-spent-most and tap explains '
      'the top three categories', (tester) async {
    final app = await _open(tester, missed: _missed);
    await qaGuard(app, () async {
      final tile = find.byKey(const Key('found-missed'));
      expect(tile, findsOneWidget);
      expect(find.text('AED 42 left on the table'), findsOneWidget);
      expect(
        find.textContaining(
          'Another card of yours earns more on Groceries, Dining & Delivery '
          'and Transport & Fuel.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Estimate from card terms'), findsOneWidget);
      // Right after the top-merchant tiles, before the weeks.
      final topBottom = tester
          .getBottomLeft(find.byKey(const Key('found-top')))
          .dy;
      expect(tester.getTopLeft(tile).dy, greaterThanOrEqualTo(topBottom));
      expect(
        tester.getTopLeft(tile).dy,
        lessThan(
          tester.getTopLeft(find.byKey(const Key('week-2026-12-07'))).dy,
        ),
      );

      await tester.tap(tile);
      await app.settle(6);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.text('Where the cashback went'), findsOneWidget);
      for (final id in ['groceries', 'dining', 'transport']) {
        expect(find.byKey(Key('found-missed-$id')), findsOneWidget, reason: id);
      }
      expect(
        find.byKey(const Key('found-missed-shopping')),
        findsNothing,
        reason: 'only the top three',
      );
      expect(
        find.text('3 payments · Test Grocer Card earns more'),
        findsOneWidget,
      );
      expect(find.text('AED 25'), findsOneWidget);
      expect(find.textContaining('not checked with the bank'), findsOneWidget);
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('nothing left on the table: no tile, never a zero', (
    tester,
  ) async {
    final app = await _open(tester, missed: FoundMissed.none);
    await qaGuard(app, () async {
      expect(find.byKey(const Key('found-top')), findsOneWidget);
      expect(find.byKey(const Key('found-missed')), findsNothing);
      expect(find.textContaining('left on the table'), findsNothing);
    });
    await shutDown(tester);
  });

  testWidgets('without two cards on the device the tile never shows', (
    tester,
  ) async {
    // The real provider: the empty on-device ledger has no cards.
    final app = await _open(tester);
    await qaGuard(app, () async {
      expect(find.byKey(const Key('found-top')), findsOneWidget);
      expect(find.byKey(const Key('found-missed')), findsNothing);
    });
    await shutDown(tester);
  });

  testWidgets('large text and dark mode: the tile wraps, nothing overflows', (
    tester,
  ) async {
    final app = await _open(tester, missed: _missed, dark: true, textScale: 2);
    await qaGuard(app, () async {
      await tester.dragUntilVisible(
        find.byKey(const Key('found-missed')),
        find.byKey(const Key('found-list')),
        const Offset(0, -300),
      );
      await app.settle(2);
      expect(find.text('AED 42 left on the table'), findsOneWidget);
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });
}
