import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/category_icon.dart';
import 'package:pulse/data/budget_plan_service.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/budgets/budget_simple.dart';

BudgetOverview _overview({
  double planned = 7000,
  double spent = 4340,
  int daysLeft = 17,
  int daysInMonth = 31,
  List<BudgetLine> lines = const [],
}) => BudgetOverview(
  planned: planned,
  spent: spent,
  daysLeft: daysLeft,
  daysInMonth: daysInMonth,
  lines: lines,
  trend: const [],
  topMerchants: const [],
  byCard: const {},
  byAccount: const {},
  autoCaptured: 0,
  manual: 0,
);

Widget _host(Widget child, {bool dark = false, double textScale = 1}) =>
    MaterialApp(
      theme: dark ? PulseTheme.dark : PulseTheme.light,
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(body: ListView(children: [child])),
      ),
    );

// The hero reads the home currency from Riverpod since #579, as it does
// under the app's own ProviderScope (#599).
Widget _hero(Widget child, {bool dark = false, double textScale = 1}) =>
    ProviderScope(
      overrides: [kvStoreProvider.overrideWithValue(MemoryKvStore())],
      child: _host(child, dark: dark, textScale: textScale),
    );

void main() {
  group('Budget rollout hero', () {
    testWidgets('one hero on tinted surface, pace in words and tick', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_hero(BudgetSummaryCard(_overview())));
      expect(find.byKey(const Key('budget_hero_surface')), findsOneWidget);
      expect(find.byKey(const Key('budget_summary')), findsOneWidget);
      // On its own the card knows the plan only, and says so (#724).
      expect(find.text('Left in your plan'), findsOneWidget);
      // 4340/7000 = 62% spent; 14 of 31 days gone = 45%.
      expect(find.byKey(const Key('budget_pace_tick')), findsOneWidget);
      expect(find.text('62% spent · 45% of the month gone'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          '62 percent of budget spent, 45 percent of the month gone',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('budget_verdict')), findsOneWidget);
      expect(find.byKey(const Key('budget_per_day')), findsOneWidget);
      handle.dispose();
    });

    testWidgets('over budget still says over, pace words honest', (
      tester,
    ) async {
      await tester.pumpWidget(
        _hero(BudgetSummaryCard(_overview(spent: 7280)), dark: true),
      );
      expect(find.text('Over budget by'), findsOneWidget);
      expect(find.text('104% spent · 45% of the month gone'), findsOneWidget);
    });

    testWidgets('no budget keeps build/import, no pace meter', (tester) async {
      await tester.pumpWidget(
        _hero(BudgetSummaryCard(_overview(planned: 0, spent: 1393))),
      );
      expect(find.text('Spent this month'), findsOneWidget);
      expect(find.byKey(const Key('budget_set_one')), findsOneWidget);
      expect(find.byKey(const Key('budget_import_top')), findsOneWidget);
      expect(find.byKey(const Key('budget_pace_words')), findsNothing);
    });

    testWidgets('large text and narrow width do not overflow', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _hero(
          BudgetSummaryCard(
            _overview(planned: 1234567, spent: 765432, daysLeft: 3),
          ),
          textScale: 1.6,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('budget_pace_words')), findsOneWidget);
    });
  });

  group('Budget category marks', () {
    for (final dark in [false, true]) {
      testWidgets(
        'glyph/monogram in colour, not empty circles (${dark ? 'dark' : 'light'})',
        (tester) async {
          tester.view.physicalSize = const Size(320, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final overview = _overview(
            lines: const [
              BudgetLine(
                category: SpendCategory.groceries,
                planned: 1000,
                spent: 1100,
              ),
              BudgetLine(
                category: SpendCategory.dining,
                planned: 400,
                spent: 380,
              ),
              BudgetLine(
                category: SpendCategory.transport,
                planned: 600,
                spent: 100,
              ),
              BudgetLine(
                category: SpendCategory.custom('c_pets', 'Pets'),
                planned: 200,
                spent: 50,
              ),
            ],
          );
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                categoriesProvider.overrideWith(
                  (ref) async => SpendCategory.defaults,
                ),
                // Plan still loading: rows render, none is a bill.
                budgetPlanProvider.overrideWith(
                  (ref) => Completer<BudgetPlanView>().future,
                ),
              ],
              child: _host(BudgetCategoryList(overview), dark: dark),
            ),
          );
          await tester.pump();
          for (final id in ['groceries', 'dining', 'transport', 'c_pets']) {
            final mark = find.byKey(ValueKey('budget_category_mark_$id'));
            expect(mark, findsOneWidget, reason: id);
            expect(tester.getSize(mark), const Size(40, 40), reason: id);
            final box = tester.widget<Container>(mark);
            final deco = box.decoration! as BoxDecoration;
            // Tinted disc + coloured border, never a bare pale circle.
            expect(deco.color, isNotNull, reason: id);
            expect(deco.color!.a, greaterThan(0.1), reason: id);
            expect(deco.border, isNotNull, reason: id);
          }
          // Known categories wear their filled glyph in colour...
          final icons = tester
              .widgetList<CategoryIcon>(find.byType(CategoryIcon))
              .toList();
          expect(icons, hasLength(3));
          for (final icon in icons) {
            expect(icon.filled, isTrue);
            expect(icon.size, 24);
            expect(icon.color, isNotNull);
          }
          // ...and a custom category with no glyph wears its monogram.
          expect(find.text('P'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('line amount fits 360px at 1.5x text beside the mark', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final overview = _overview(
        lines: const [
          BudgetLine(
            category: SpendCategory.groceries,
            planned: 1000,
            spent: 12345,
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            categoriesProvider.overrideWith(
              (ref) async => SpendCategory.defaults,
            ),
            budgetPlanProvider.overrideWith(
              (ref) => Completer<BudgetPlanView>().future,
            ),
          ],
          child: _host(
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: BudgetCategoryList(overview),
            ),
            textScale: 1.5,
          ),
        ),
      );
      await tester.pump();
      expect(find.textContaining('over'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}
