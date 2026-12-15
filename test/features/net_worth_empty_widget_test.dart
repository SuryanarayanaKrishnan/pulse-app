import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/recurring_providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/net_worth/wealth_screen.dart';

Future<void> openWealth(
  WidgetTester tester,
  List<Asset> assets, {
  NetWorth? netWorth,
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(
          MockPulseRepository(latency: Duration.zero),
        ),
        analyticsProvider.overrideWithValue(NoopAnalytics()),
        kvStoreProvider.overrideWithValue(MemoryKvStore()),
        sessionProvider.overrideWith(
          (ref) => SessionController(
            onboarded: true,
            signedIn: true,
            connected: true,
          ),
        ),
        recurringTodayProvider.overrideWithValue(const CalDate(2026, 11, 24)),
        assetsProvider.overrideWith((ref) async => assets),
        if (netWorth != null)
          netWorthProvider.overrideWith((ref) async => netWorth),
      ],
      child: const PulseApp(initialLocation: '/wealth'),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(seconds: 3));
}

/// Scrolls the Wealth list until [f] sits mid-screen, clear of the tab bar
/// and the floating button. Jumps the list rather than dragging it, since a
/// drag that starts on the chart scrubs the chart instead of scrolling, and
/// tries again if content loading above moved it away.
Future<void> _reveal(WidgetTester tester, Finder f) async {
  final pos = tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.byType(WealthScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position;
  final mid =
      tester.view.physicalSize.height / tester.view.devicePixelRatio / 2;
  for (var attempt = 0; attempt < 5; attempt++) {
    pos.jumpTo(0);
    await tester.pump();
    while (f.evaluate().isEmpty && pos.pixels < pos.maxScrollExtent) {
      pos.jumpTo(math.min(pos.pixels + 200, pos.maxScrollExtent));
      await tester.pump();
    }
    final y = tester.getCenter(f).dy;
    pos.jumpTo((pos.pixels + y - mid).clamp(0, pos.maxScrollExtent));
    await tester.pump(const Duration(milliseconds: 300));
    if (f.hitTestable().evaluate().isNotEmpty) return;
  }
}

void main() {
  // Open or closed is remembered for the run; start each test closed.
  setUp(DisclosureSection.forgetAll);

  testWidgets('Wealth with no assets shows a calm empty state, no exception', (
    tester,
  ) async {
    await openWealth(tester, const []);
    expect(tester.takeException(), isNull);
    expect(find.text('Nothing here yet'), findsOneWidget);
    expect(find.text('Add to Wealth'), findsOneWidget);
  });

  testWidgets('Wealth with assets worth zero does not divide by zero', (
    tester,
  ) async {
    await openWealth(tester, const [
      Asset(id: 'a1', name: 'Empty account', kind: AssetKind.cash, value: 0),
      Asset(id: 'a2', name: 'Spare', kind: AssetKind.other, value: 0),
    ]);
    expect(tester.takeException(), isNull);
    expect(find.text('Allocation'), findsOneWidget);
    expect(find.text('Nothing to split yet'), findsOneWidget);
    // Behind its summary row (#399); open it to read the hint.
    await _reveal(tester, find.text('Allocation'));
    await tester.tap(find.text('Allocation'));
    await tester.pump(const Duration(seconds: 1));
    // No 0% rows: with nothing to split there is a hint instead.
    expect(find.text('0%'), findsNothing);
    expect(
      find.textContaining('to see how your money is split'),
      findsOneWidget,
    );
    expect(find.textContaining('NaN'), findsNothing);
    expect(find.textContaining('Infinity'), findsNothing);
  });

  testWidgets('Wealth with only liabilities does not throw', (tester) async {
    await openWealth(tester, const [
      Asset(id: 'l1', name: 'Loan', kind: AssetKind.liability, value: 5000),
    ]);
    expect(tester.takeException(), isNull);
  });

  group('disclosure pass (#399)', () {
    testWidgets('empty Wealth: goals stay out, the rest is one tap away', (
      tester,
    ) async {
      await openWealth(tester, const []);
      // Primary actions stay on the surface: Add to Wealth, and goals with
      // their own action.
      expect(find.text('Add to Wealth'), findsOneWidget);
      await _reveal(tester, find.widgetWithText(SectionHeader, 'Goals'));
      expect(find.widgetWithText(SectionHeader, 'Goals'), findsOneWidget);
      // One summary row says what is inside.
      await _reveal(tester, find.text('More you can track'));
      expect(
        find.textContaining('Gold, funds, stocks, investing plan'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(SectionHeader, 'Gold and jewellery'),
        findsNothing,
      );
      final header = find.byKey(const Key('wealth_more_sections'));
      expect(
        tester
            .getSize(
              find
                  .descendant(of: header, matching: find.byType(ConstrainedBox))
                  .first,
            )
            .height,
        greaterThanOrEqualTo(44),
      );
      await tester.tap(find.text('More you can track'));
      await tester.pump(const Duration(seconds: 1));
      // Every section and its own Add is there after one tap.
      for (final title in [
        'Gold and jewellery',
        'Mutual funds',
        'Investing plan',
        'Documents',
      ]) {
        await _reveal(tester, find.widgetWithText(SectionHeader, title));
        expect(find.widgetWithText(SectionHeader, title), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('allocation and live values open in one tap each', (
      tester,
    ) async {
      final now = DateTime.now();
      await openWealth(
        tester,
        const [
          Asset(id: 'a1', name: 'Savings', kind: AssetKind.cash, value: 6000),
          Asset(id: 'a2', name: 'Gold bar', kind: AssetKind.gold, value: 4000),
        ],
        netWorth: NetWorth(
          total: 10000,
          series: const [9000, 10000],
          labels: const ['Oct', 'Nov'],
          changePct: 1,
          changeAed: 1000,
          prices: [
            PriceInput(
              name: 'Gold 22K',
              value: 'AED 348.25 / g',
              source: 'Dubai gold rate',
              updatedAt: now.subtract(const Duration(hours: 5)),
            ),
            PriceInput(
              name: 'USD / AED',
              value: '3.6725',
              source: 'Central Bank peg',
              updatedAt: now.subtract(const Duration(hours: 3)),
            ),
            PriceInput(
              name: 'Dubai property',
              value: 'AED 1,450 / sq ft',
              source: 'Index',
              updatedAt: now.subtract(const Duration(days: 2)),
            ),
          ],
        ),
      );
      await _reveal(tester, find.text('Allocation'));
      // The summary carries the split, so nothing needs opening to read it.
      // Exact summary text: the 'Where it sits' legend above also reads
      // 'Bank and cash 60%' on its own.
      expect(find.text('Bank and cash 60% · Gold 40%'), findsOneWidget);
      expect(find.byKey(const Key('allocation_legend')), findsNothing);
      await tester.tap(find.text('Allocation'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const Key('allocation_legend')), findsOneWidget);

      await _reveal(tester, find.text('Live values'));
      // Names the prices and how fresh the newest is.
      expect(
        find.text('Gold 22K, USD / AED and 1 more · updated 3 h ago'),
        findsOneWidget,
      );
      expect(find.text('AED 348.25 / g'), findsNothing);
      await tester.tap(find.text('Live values'));
      await tester.pump(const Duration(seconds: 1));
      await _reveal(tester, find.text('AED 348.25 / g'));
      expect(find.text('AED 348.25 / g'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
