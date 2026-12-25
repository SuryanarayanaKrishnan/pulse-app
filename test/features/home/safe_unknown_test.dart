import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/router/router.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/insights.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/safe_reason.dart';
import 'package:pulse/features/home/dashboard/dashboard_tiles.dart';

const _unknown = double.infinity;

SafeToSpend safe({
  double cash = _unknown,
  double budget = _unknown,
  double bills = 0,
  double dues = 0,
  double goals = 0,
}) => computeSafeToSpend(
  cash: cash,
  budgetLeft: budget,
  bills: bills,
  cardDues: dues,
  goals: goals,
  daysLeft: 10,
);

BudgetOverview overview({double spentToday = 0}) => BudgetOverview(
  planned: 0,
  spent: 0,
  daysLeft: 10,
  daysInMonth: 30,
  lines: const [],
  trend: const [],
  topMerchants: const [],
  byCard: const {},
  byAccount: const {},
  autoCaptured: 0,
  manual: 0,
  spentToday: spentToday,
  paymentsToday: spentToday > 0 ? 1 : 0,
);

/// #728: AED 0 is never shown with "the full amount is yours", and a number
/// Pulse cannot know is asked for, not shown as 0.
void main() {
  Future<void> pump(
    WidgetTester tester,
    SafeToSpend v, {
    double scale = 1,
    bool compact = false,
    ManualSalary? salary,
    BudgetOverview? budget,
    ThemeMode mode = ThemeMode.light,
  }) async {
    await tester.binding.setSurfaceSize(const Size(375, 667));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: SingleChildScrollView(
              child: SafeToSpendTile(compact: compact),
            ),
          ),
        ),
        GoRoute(
          path: Routes.setupMoney,
          builder: (_, _) => const Text('salary step'),
        ),
        GoRoute(
          path: Routes.budgetSetup,
          builder: (_, _) => const Text('budget step'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          safeToSpendProvider.overrideWith((_) async => v),
          budgetProvider.overrideWith((_) async => budget ?? overview()),
          transactionsProvider.overrideWith((_) async => const []),
          myCardsProvider.overrideWith((_) async => const []),
          manualSalaryProvider.overrideWith((_) async => salary),
        ],
        child: MaterialApp.router(
          theme: PulseTheme.light,
          darkTheme: PulseTheme.dark,
          themeMode: mode,
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  for (final compact in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('nothing known: one line, one way to the salary step '
          '(compact $compact, text $scale)', (tester) async {
        await pump(tester, safe(), compact: compact, scale: scale);
        expect(find.textContaining('AED'), findsNothing);
        expect(find.textContaining('yours'), findsNothing);
        expect(
          find.text('Add your salary to see a daily amount'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('safe_add_salary')));
        await tester.pumpAndSettle();
        expect(find.text('salary step'), findsOneWidget);
      });
    }
  }

  testWidgets('salary known but no balance or budget: asks for a budget', (
    tester,
  ) async {
    await pump(
      tester,
      safe(),
      salary: const ManualSalary(amountMinor: 1000000, day: 25),
      mode: ThemeMode.dark,
    );
    expect(find.text('Build a budget to see a daily amount'), findsOneWidget);
    await tester.tap(find.byKey(const Key('safe_add_salary')));
    await tester.pumpAndSettle();
    expect(find.text('budget step'), findsOneWidget);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('a real zero says what used it up (text $scale)', (
      tester,
    ) async {
      await pump(tester, safe(cash: 500, bills: 900), scale: scale);
      expect(find.textContaining('yours'), findsNothing);
      expect(
        find.text('Bills still to come need everything in your account.'),
        findsOneWidget,
      );
    });
  }

  testWidgets('a zero on a day with spending keeps the reason', (tester) async {
    await pump(
      tester,
      safe(cash: 0, budget: 400),
      budget: overview(spentToday: 80),
    );
    expect(find.textContaining('Spent today: AED 80'), findsOneWidget);
    expect(
      find.textContaining('Your account balance is used up.'),
      findsOneWidget,
    );
  });

  testWidgets('less than a dirham a day is not "the full amount"', (
    tester,
  ) async {
    await pump(tester, safe(cash: 3));
    expect(find.textContaining('yours'), findsNothing);
    expect(find.textContaining('Less than AED 1 a day'), findsOneWidget);
  });

  testWidgets('money left and nothing spent: the full amount is yours', (
    tester,
  ) async {
    await pump(tester, safe(cash: 1000));
    expect(
      find.text('Nothing spent yet today. The full amount is yours.'),
      findsOneWidget,
    );
  });

  test('the reason names only what is really there', () {
    expect(
      safeUsedUpLine(safe(cash: 500, dues: 300, goals: 300)),
      'Card dues and goals need everything in your account.',
    );
    expect(
      safeUsedUpLine(safe(cash: 9000, budget: 0, bills: 200)),
      'This month\'s budget is used up.',
    );
    expect(
      safeUsedUpLine(safe(cash: 9000, budget: 100, bills: 200, dues: 50)),
      'Bills still to come need everything left in your budget.',
    );
    expect(
      safeUsedUpLine(safe(cash: 900, bills: 400, dues: 400, goals: 400)),
      'Bills still to come, card dues and goals need everything in your '
      'account.',
    );
    expect(safeUsedUpLine(safe(cash: 100)), isNull);
    expect(safeUsedUpLine(safe()), isNull);
  });

  test('neither cash nor a budget: not known, and not infinite', () {
    final v = safe();
    expect(v.known, isFalse);
    expect(v.available, 0);
    expect(v.today, 0);
    expect(safe(budget: 200).known, isTrue);
    expect(safe(budget: 200).available, 200);
    expect(safe(cash: 0).known, isTrue);
  });
}
