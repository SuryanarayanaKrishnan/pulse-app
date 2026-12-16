import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/recurring_plan.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/features/home/dashboard/top_merchants.dart';
import 'package:pulse/features/recurring/recurring_screen.dart';
import 'package:pulse/features/transactions/tx_tile.dart';

import '../qa/harness.dart';

// #338: one merchant mark everywhere, and "Where you spent most" on
// Activity. Synthetic merchants only.

Finder _keyedFrom(Finder within, String prefix) => find.descendant(
  of: within,
  matching: find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith(prefix),
  ),
);

Widget _host(Widget child, {double textScale = 1}) => MaterialApp(
  theme: PulseTheme.light,
  home: MediaQuery(
    data: MediaQueryData(
      size: const Size(393, 852),
      textScaler: TextScaler.linear(textScale),
    ),
    child: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

const _merchants = [
  MerchantTotal('Sample Grocer', SpendCategory.groceries, 900, 6),
  MerchantTotal('Sample Fuel', SpendCategory.transport, 600, 4),
  MerchantTotal('Sample Cafe', SpendCategory.dining, 300, 9),
  MerchantTotal('Sample Gym', SpendCategory.other, 250, 1),
  MerchantTotal('Sample Books', SpendCategory.shopping, 120, 2),
  MerchantTotal('Sample Florist', SpendCategory.shopping, 80, 1),
  MerchantTotal('Sample Seventh', SpendCategory.shopping, 40, 1),
];

void main() {
  setUp(() => PulseTheme.useGoogleFonts = false);

  group('Where you spent most tiles', () {
    testWidgets('a sideways row holds up to six, each with its mark', (
      tester,
    ) async {
      MerchantTotal? tapped;
      await tester.pumpWidget(
        _host(
          TopMerchantTiles(
            _merchants,
            count: 6,
            selected: 'sample fuel',
            keyPrefix: 'row_',
            sectionKey: const Key('row_section'),
            onTap: (m) => tapped = m,
          ),
        ),
      );
      final tiles = _keyedFrom(find.byKey(const Key('row_section')), 'row_');
      expect(tiles, findsNWidgets(6));
      expect(find.text('Sample Seventh'), findsNothing);
      expect(find.byKey(const Key('merchant_tiles_row')), findsOneWidget);
      // Every tile leads with the merchant's own mark.
      for (final e in tiles.evaluate()) {
        expect(
          find.descendant(
            of: find.byWidget(e.widget),
            matching: find.byType(MerchantMark),
          ),
          findsOneWidget,
        );
      }
      // Amount and count, in words, on each tile.
      expect(find.text('9 payments'), findsOneWidget);
      expect(find.text('1 payment'), findsWidgets);
      await tester.tap(find.byKey(const Key('row_Sample Grocer')));
      expect(tapped?.merchant, 'Sample Grocer');
      // The picked one says so to a screen reader.
      expect(
        tester.getSemantics(find.byKey(const Key('row_Sample Fuel'))),
        matchesSemantics(
          label: 'Sample Fuel, AED 600, 4 payments',
          isButton: true,
          isSelected: true,
          hasSelectedState: true,
          hasTapAction: true,
        ),
      );
    });

    testWidgets('large text keeps the sideways row without overflow', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(TopMerchantTiles(_merchants, count: 6), textScale: 1.6),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('merchant_tiles_row')), findsOneWidget);
    });

    testWidgets('one merchant alone shows nothing', (tester) async {
      await tester.pumpWidget(
        _host(TopMerchantTiles(_merchants.take(1).toList(), count: 6)),
      );
      expect(find.byKey(const Key('top_merchants')), findsNothing);
    });
  });

  group('Activity', () {
    setUp(() => AppClock.source = () => DateTime(2026, 11, 20, 10));
    tearDown(() => AppClock.source = DateTime.now);

    testWidgets('tiles filter the list to a merchant and back', (tester) async {
      final app = await launchApp(
        tester,
        data: QaData.demo,
        location: '/activity',
        size: const Size(1179, 9000),
      );
      await app.settle(8);
      final section = find.byKey(const Key('activity_top_merchants'));
      expect(section, findsOneWidget);
      final tiles = _keyedFrom(section, 'activity_top_merchant_');
      expect(tiles.evaluate().length, inInclusiveRange(4, 6));
      final key =
          (tiles.evaluate().first.widget.key! as ValueKey<String>).value;
      final name = key.substring('activity_top_merchant_'.length);
      await tester.tap(tiles.first);
      await app.settle(4);
      // Searched to that merchant, and every row left is theirs.
      expect(find.widgetWithText(TextField, name), findsOneWidget);
      final rows = find.byType(TxTile);
      expect(rows, findsWidgets);
      for (final e in rows.evaluate()) {
        expect(
          (e.widget as TxTile).tx.merchant.toLowerCase(),
          contains(name.toLowerCase()),
        );
      }
      // A second tap on the picked tile clears the search.
      await tester.tap(find.byKey(Key(key)));
      await app.settle(4);
      expect(find.widgetWithText(TextField, name), findsNothing);
      expect(app.errors.drain(), isEmpty);
      await shutDown(tester);
    });

    testWidgets('a search for something else hides the tiles', (tester) async {
      final app = await launchApp(
        tester,
        data: QaData.demo,
        location: '/activity?q=zzz-not-a-shop',
        size: const Size(1179, 9000),
      );
      await app.settle(8);
      expect(find.byKey(const Key('activity_top_merchants')), findsNothing);
      expect(app.errors.drain(), isEmpty);
      await shutDown(tester);
    });
  });

  group('Recurring rows lead with the merchant mark', () {
    RecItem item(RecKind kind, String title) => RecItem(
      id: '${kind.name}:$title',
      title: title,
      kind: kind,
      state: RecState.upcoming,
      dueOn: const CalDate(2026, 11, 28),
      amountMinor: 5500,
    );

    testWidgets('bills and subscriptions get the mark, card dues do not', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          Column(
            children: [
              RecMark(item(RecKind.subscription, 'Sample Stream')),
              RecMark(item(RecKind.bill, 'Sample Power')),
              RecMark(item(RecKind.cardDue, 'Sample Card')),
              RecMark(item(RecKind.payment, '***')),
            ],
          ),
        ),
      );
      expect(find.byType(MerchantMark), findsNWidgets(2));
      expect(find.byType(IconWell), findsNWidgets(2));
    });

    testWidgets('the Recurring screen uses them', (tester) async {
      final app = await launchApp(
        tester,
        data: QaData.demo,
        location: '/recurring',
        size: const Size(1179, 9000),
      );
      await app.settle(8);
      final rows = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('rec_item_'),
      );
      expect(rows, findsWidgets);
      expect(
        find.descendant(of: rows, matching: find.byType(MerchantMark)),
        findsWidgets,
      );
      expect(app.errors.drain(), isEmpty);
      await shutDown(tester);
    });
  });
}
