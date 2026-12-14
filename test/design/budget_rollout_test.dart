import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/features/budgets/budget_simple.dart';

BudgetOverview _overview({
  double planned = 7000,
  double spent = 4340,
  int daysLeft = 17,
  int daysInMonth = 31,
}) => BudgetOverview(
  planned: planned,
  spent: spent,
  daysLeft: daysLeft,
  daysInMonth: daysInMonth,
  lines: const [],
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

void main() {
  group('Budget rollout hero', () {
    testWidgets('one hero on tinted surface, pace in words and tick', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_host(BudgetSummaryCard(_overview())));
      expect(find.byKey(const Key('budget_hero_surface')), findsOneWidget);
      expect(find.byKey(const Key('budget_summary')), findsOneWidget);
      expect(find.text('Left to spend'), findsOneWidget);
      // 4340/7000 = 62% spent; 14 of 31 days gone = 45%.
      expect(find.byKey(const Key('budget_pace_tick')), findsOneWidget);
      expect(
        find.text('62% spent · 45% of the month gone'),
        findsOneWidget,
      );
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
        _host(BudgetSummaryCard(_overview(spent: 7280)), dark: true),
      );
      expect(find.text('Over budget by'), findsOneWidget);
      expect(
        find.text('104% spent · 45% of the month gone'),
        findsOneWidget,
      );
    });

    testWidgets('no budget keeps build/import, no pace meter', (tester) async {
      await tester.pumpWidget(
        _host(BudgetSummaryCard(_overview(planned: 0, spent: 1393))),
      );
      expect(find.text('Spent this month'), findsOneWidget);
      expect(find.byKey(const Key('budget_set_one')), findsOneWidget);
      expect(find.byKey(const Key('budget_import_top')), findsOneWidget);
      expect(find.byKey(const Key('budget_pace_words')), findsNothing);
    });

    testWidgets('large text and narrow width do not overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _host(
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
}
