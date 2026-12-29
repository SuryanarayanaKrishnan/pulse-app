import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/found_missed.dart';
import 'package:pulse/core/engine/month_review.dart';
import 'package:pulse/core/engine/next_best.dart';
import 'package:pulse/core/engine/rewards.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/cap_providers.dart';
import 'package:pulse/data/cap_snapshot.dart';
import 'package:pulse/data/card_combos.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/cards/card_planner_section.dart';
import 'package:pulse/features/cards/card_widgets.dart' show WhichCardRow;
import 'package:pulse/features/cards/checkout_view.dart';
import 'package:pulse/features/onboarding/found_missed_tile.dart';

/// #733 on screen, on a small phone at normal and double text size.
/// Synthetic cards only.
CardSpec _spec(double groceries, {int min = 0}) => CardSpec(
  unit: 'cashback',
  pointValueAed: 1,
  baseRate: 0.01,
  minMonthlySpendMinor: min,
  rules: [
    RuleSpec(
      name: 'Groceries',
      rate: groceries,
      categories: const {'groceries'},
    ),
  ],
);

RankableCard _held(String id, CardSpec spec, {int order = 0}) => RankableCard(
  id: id,
  title: 'Sample $id',
  spec: spec,
  state: CycleResult(),
  createdOrder: order,
);

CreditCard _shown(String id) => CreditCard(
  id: id,
  issuer: 'Sample Bank',
  name: id,
  last4: '0000',
  network: CardNetwork.visa,
  gradient: const [Color(0xFF123456), Color(0xFF654321)],
  limit: 10000,
  balance: 0,
  dueDate: DateTime(2027, 1, 5),
  minDue: 0,
  rewardsLabel: '',
  rewardPoints: 0,
  rewardValueAed: 0,
  categoryRates: const {},
);

const _today = CalDate(2026, 12, 11);

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  required double scale,
  required List<RankableCard> held,
  Map<String, int> spend = const {},
  ForecastBasis basis = ForecastBasis.history,
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(750, 1334);
  tester.view.devicePixelRatio = 2;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        myCardsProvider.overrideWith(
          (ref) async => [for (final h in held) _shown(h.id)],
        ),
        capSnapshotProvider.overrideWith(
          (ref) async => CapSnapshot(today: _today, held: held),
        ),
        cardCombosProvider.overrideWith((ref) async => const <CardCombo>[]),
        bestByCategoryProvider.overrideWith(
          (ref) async => [(SpendCategory.groceries, 'Groceries', null)],
        ),
        nextBestProvider.overrideWith(
          (ref) async => rankNextBest(
            forecast: SpendForecast(
              remainingMinor: spend,
              basis: basis,
              cycles: 3,
              volatile: false,
              confidence: ForecastConfidence.medium,
              note: 'Based on your last 3 months of spending',
            ),
            held: held,
            catalog: const [],
          ),
        ),
      ],
      child: MaterialApp(
        theme: PulseTheme.light,
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// "AED 1,234" in the row with [key].
int _amount(WidgetTester tester, Key key) {
  final texts = tester.widgetList<Text>(
    find.descendant(of: find.byKey(key), matching: find.byType(Text)),
  );
  final t = texts.map((x) => x.data ?? '').lastWhere((x) => x.contains('AED'));
  return int.parse(t.replaceAll(RegExp('[^0-9]'), ''));
}

void main() {
  final gated = _held('Gated', _spec(0.05, min: 300000));
  final plain = _held('Plain', _spec(0.02), order: 1);

  for (final scale in [1.0, 2.0]) {
    testWidgets('the split names the card to push, x$scale', (tester) async {
      await _pump(
        tester,
        const MonthSplitSection(),
        scale: scale,
        held: [gated, plain],
        spend: const {'groceries': 250000, 'dining': 100000},
      );
      expect(find.text('Your cards this month'), findsOneWidget);
      expect(find.textContaining('Use for Groceries'), findsOneWidget);
      expect(
        find.textContaining(
          'Spend AED 3,000 more on it to reach its AED 3,000 minimum',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the split leaves out a card out of reach, x$scale', (
      tester,
    ) async {
      await _pump(
        tester,
        const MonthSplitSection(),
        scale: scale,
        held: [gated, plain],
        spend: const {'groceries': 60000},
      );
      expect(find.byKey(const Key('month_split_Plain')), findsOneWidget);
      expect(find.byKey(const Key('month_split_skip_Gated')), findsOneWidget);
      expect(find.textContaining('Leave it out this month'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a pick short of its minimum says so, x$scale', (tester) async {
      await _pump(tester, const WhichCardRow(), scale: scale, held: [gated]);
      expect(
        find.text('Nothing until you spend AED 3,000 more'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await _pump(tester, const CheckoutView(), scale: scale, held: [gated]);
      expect(find.text('Only if you reach its minimum'), findsOneWidget);
      expect(find.text('Use'), findsNothing);
      expect(
        find.textContaining('Earns nothing this month until you spend'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('missed cashback lines add up to the total, x$scale', (
      tester,
    ) async {
      MissedCategory m(String id, int minor) => MissedCategory(
        categoryId: id,
        categoryLabel: id,
        missedMinor: minor,
        payments: 1,
        bestTitle: 'Sample Plain',
      );
      final missed = FoundMissed(
        totalMinor: 7980,
        checked: 9,
        categories: [
          m('groceries', 4040),
          m('dining', 2040),
          m('transport', 740),
          m('shopping', 700),
          m('travel', 460),
        ],
      );
      await _pump(
        tester,
        SizedBox(
          height: 600,
          child: MissedCashbackSheet(missed: missed, lookbackDays: 30),
        ),
        scale: scale,
        held: [plain],
      );
      expect(find.textContaining('AED 80 more'), findsOneWidget);
      expect(find.text('2 more categories'), findsOneWidget);
      final sum = [
        for (final id in ['groceries', 'dining', 'transport', 'rest'])
          _amount(tester, Key('found-missed-$id')),
      ].fold(0, (a, b) => a + b);
      expect(sum, 80);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('no split from a made-up month, or with one card', (
    tester,
  ) async {
    await _pump(
      tester,
      const MonthSplitSection(),
      scale: 1,
      held: [gated, plain],
      spend: const {'groceries': 60000},
      basis: ForecastBasis.typical,
    );
    expect(find.byKey(const Key('month_split')), findsNothing);
    await _pump(
      tester,
      const MonthSplitSection(),
      scale: 1,
      held: [plain],
      spend: const {'groceries': 60000},
    );
    expect(find.byKey(const Key('month_split')), findsNothing);
  });

  test('the monthly review keeps every miss it totals', () {
    final r = reviewMonth(
      cards: [
        ReviewCard(id: 'Gated', title: 'Gated', spec: gated.spec),
        ReviewCard(id: 'Plain', title: 'Plain', spec: plain.spec, order: 1),
      ],
      spends: [
        for (var d = 1; d <= 7; d++)
          ReviewSpend(
            cardId: 'Gated',
            date: CalDate(2026, 12, d),
            merchant: 'Shop $d',
            spend: const Spend(10000, 'groceries'),
          ),
      ],
    );
    expect(r.missed.fold(0, (a, m) => a + m.missedMinor), r.missedMinor);
  });
}
