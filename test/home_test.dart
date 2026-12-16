import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/subscriptions.dart' show SubRadar;
import 'package:pulse/data/recurring_providers.dart' show subRadarProvider;
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';

Future<void> _pump(WidgetTester tester, {String? location}) async {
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
        // A set-up person: every setup step handled, so Home shows its
        // everyday cards (setup has its own test in test/flows).
        kvStoreProvider.overrideWithValue(
          MemoryKvStore()
            ..data['setup.skipped'] =
                'voice,walletTaps,bankTexts,salary,budget,cards,history',
        ),
        subRadarProvider.overrideWith((ref) async => const SubRadar([])),
        sessionProvider.overrideWith(
          (ref) => SessionController(
            onboarded: true,
            signedIn: true,
            connected: true,
          ),
        ),
      ],
      child: PulseApp(initialLocation: location),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(seconds: 3));
}

void main() {
  testWidgets(
    'home is never empty: a default set shows, and the rest is opt-in',
    (tester) async {
      await _pump(tester);
      expect(find.text('Safe pace per day'), findsOneWidget);
      expect(find.text('Which card should I use?'), findsOneWidget);
      // Today: yesterday in one sentence, then at most one card under it.
      // It sits below Which card now, so scroll it into view first.
      await tester.scrollUntilVisible(
        find.byKey(const Key('today_slot')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('today_slot')), findsOneWidget);
      expect(find.byKey(const Key('daily_recap')), findsOneWidget);
      expect(find.byKey(const Key('nudge_card')), findsNothing);
      // Back up to the number: it says, in words, that it can be opened.
      await tester.scrollUntilVisible(
        find.text('How is this worked out'),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      // One Home: no dashboard switcher.
      expect(find.text('Everyday'), findsNothing);
      expect(find.text('Month end'), findsNothing);
      expect(find.text('How is this worked out'), findsWidgets);
      // The default set: what to review, the latest payments, the month so far.
      expect(
        find.textContaining('to review', skipOffstage: false),
        findsWidgets,
      );
      // The payments card is headed "Today" when something was paid today
      // and "Recent" otherwise, so the test does not hang on the clock.
      await tester.scrollUntilVisible(
        find.byKey(const Key('home_today_card')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('home_today_card')),
          matching: find.byWidgetPredicate(
            (w) => w is Text && (w.data == 'Recent' || w.data == 'Today'),
          ),
        ),
        findsOneWidget,
      );
      // Everything else is opt-in.
      expect(find.textContaining('Financial health'), findsNothing);
      expect(find.text('Best moves'), findsNothing);
      expect(find.text('Family'), findsNothing);
      expect(find.text('Household'), findsNothing);
      expect(find.text('Check my statements'), findsNothing);
      expect(find.byKey(const Key('capture_nudge')), findsNothing);
      // At most one insight card sits under the card advice, and each kind is
      // drawn once.
      expect(
        find.byKey(const Key('cap_watch')).evaluate().length,
        lessThanOrEqualTo(1),
      );
      expect(
        find.byKey(const Key('overrun_home_line')).evaluate().length,
        lessThanOrEqualTo(1),
      );
      // The way to more is one obvious button.
      await tester.scrollUntilVisible(
        find.byKey(const Key('home-add-widget')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('home-add-widget')), findsOneWidget);
    },
  );

  testWidgets('which card sheet recommends a card for a category', (
    tester,
  ) async {
    await _pump(tester);
    // The fixed Review row sits above it now: lift it clear of the tab bar.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Which card should I use?'));
    await tester.pumpAndSettle();
    expect(find.text('Live rates, after this month\'s caps'), findsOneWidget);
    await tester.tap(find.text('Dining & Delivery').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Next best'), findsOneWidget);
  });

  testWidgets('budget tab shows status, automatic share and cashflow', (
    tester,
  ) async {
    await _pump(tester, location: '/budget');
    expect(find.byKey(const Key('budget_summary')), findsOneWidget);
    expect(
      find.textContaining(RegExp('Left to spend|Over budget by')),
      findsOneWidget,
    );
    // The automatic share and every chart live one tap away.
    await tester.pumpWidget(const SizedBox());
    await _pump(tester, location: '/budget-plan');
    expect(find.textContaining('automatic'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await _pump(tester, location: '/budget');
    // The cash-flow forecast is one labelled chip away.
    final chip = find.byKey(const Key('chart-chip-forecast'));
    await tester.dragUntilVisible(
      chip,
      find.byType(ListView).first,
      const Offset(0, -300),
    );
    await Scrollable.ensureVisible(tester.element(chip), alignment: 0.4);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(chip);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Cash-flow forecast'), findsOneWidget);
    expect(find.textContaining('Projected on'), findsOneWidget);
  });

  testWidgets('wallet stack opens card detail, swipes and returns', (
    tester,
  ) async {
    await _pump(tester, location: '/cards');
    expect(find.text('Total due'), findsOneWidget);
    expect(find.text('Your cards'), findsOneWidget);
    // Total due sits in its own card now: lift the wallet stack clear of
    // the floating Add button before tapping a card face.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -150));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Emirates NBD').first);
    await tester.pumpAndSettle();
    expect(find.byType(PageView), findsOneWidget);
    expect(find.text('Emirates NBD Skywards Infinite'), findsOneWidget);
    expect(find.text('Earned this month'), findsOneWidget);
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1200);
    await tester.pumpAndSettle();
    expect(find.text('Mashreq Cashback Card'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(PageView), findsNothing);
    expect(find.text('Your cards'), findsOneWidget);
  });

  testWidgets('Bank and cash shows total balance and opens an account', (
    tester,
  ) async {
    await _pump(tester, location: '/wealth-section/cash');
    expect(find.text('Bank and cash'), findsOneWidget);
    expect(find.text('Total balance'), findsOneWidget);
    await tester.tap(find.text('Emirates NBD').first);
    await tester.pumpAndSettle();
    expect(find.text('Emirates NBD Current'), findsWidgets);
    expect(find.text('In this month'), findsOneWidget);
  });

  testWidgets('ranked page sorts and shows best card per category', (
    tester,
  ) async {
    await _pump(tester, location: '/cards-ranked');
    expect(find.text('Best card for each category'), findsOneWidget);
    await tester.tap(find.text('Return'));
    await tester.pumpAndSettle();
    expect(find.textContaining('a month of the annual fee'), findsOneWidget);
  });

  testWidgets('simulated card tap shows the rewards moment', (tester) async {
    await _pump(tester, location: '/settings/help');
    await tester.dragUntilVisible(
      find.text('Simulate a card tap'),
      find.byType(ListView).first,
      const Offset(0, -300),
    );
    await tester.ensureVisible(find.text('Simulate a card tap'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Simulate a card tap'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('at Talabat'), findsOneWidget);
    await tester.tap(find.textContaining('at Talabat'));
    await tester.pumpAndSettle();
    expect(find.text('Rewards earned'), findsOneWidget);
    expect(find.textContaining('Cap reached'), findsWidgets);
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('the old Family link lands on Household, with no demo people', (
    tester,
  ) async {
    await _pump(tester, location: '/family');
    expect(find.text('Start a household'), findsOneWidget);
    expect(find.text('Khalid'), findsNothing);
  });
}
