import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart'
    show SpendCategory, Transaction, TxSource;
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/recurring_providers.dart';
import 'package:pulse/features/auth/session.dart';

import '../../support/recurring_fixtures.dart';

class Rec extends NoopAnalytics {
  final events = <AnalyticsEvent>[];
  @override
  void track(AnalyticsEvent event) => events.add(event);
}

List<Override> overrides(Rec rec, {List<Transaction>? ledger}) => [
  repositoryProvider.overrideWithValue(
    MockPulseRepository(latency: Duration.zero),
  ),
  transactionsProvider.overrideWith((ref) async => ledger ?? syntheticLedger()),
  myCardsProvider.overrideWith((ref) async => []),
  recurringTodayProvider.overrideWithValue(fixtureToday),
  analyticsProvider.overrideWithValue(rec),
  kvStoreProvider.overrideWithValue(MemoryKvStore()),
  sessionProvider.overrideWith(
    (ref) =>
        SessionController(onboarded: true, signedIn: true, connected: true),
  ),
];

Future<void> open(
  WidgetTester tester,
  Rec rec, {
  String at = '/recurring',
  List<Transaction>? ledger,
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides(rec, ledger: ledger),
      child: PulseApp(initialLocation: at),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(seconds: 3));
}

Future<void> reveal(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(
    f,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await Scrollable.ensureVisible(tester.element(f), alignment: 0.4);
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('groups by status and shows what is committed this month', (
    tester,
  ) async {
    await open(tester, Rec());
    expect(find.text('Recurring'), findsWidgets);
    expect(find.text('Committed this month'), findsOneWidget);
    expect(find.text('Overdue'), findsOneWidget);
    expect(find.text('Upcoming'), findsOneWidget);
    expect(find.text('Paid'), findsOneWidget);
    expect(find.text('Powergrid'), findsOneWidget); // overdue
    await reveal(tester, find.text('FitBox Gym'));
    expect(find.text('FitBox Gym'), findsOneWidget);
    // One-offs are not in the list.
    expect(find.text('Corner Cafe'), findsNothing);
    expect(find.text('Gadget Shop'), findsNothing);
  });

  testWidgets('price rises are called out', (tester) async {
    await open(tester, Rec());
    expect(find.text('Price rises'), findsOneWidget);
    expect(find.textContaining('Cloudbox Storage went up 25%'), findsOneWidget);
    expect(find.textContaining('36 more a year'), findsOneWidget);
  });

  testWidgets('the Subscriptions view is one flat list with totals', (
    tester,
  ) async {
    await open(tester, Rec());
    await tester.tap(find.text('Subscriptions'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('subs_list')), findsOneWidget);
    expect(find.text('Subscriptions a month'), findsOneWidget);
    expect(find.text('Committed this month'), findsNothing);
    expect(find.text('FitBox Gym'), findsOneWidget);
    // Rent and bills are not subscriptions.
    expect(find.text('Powergrid'), findsNothing);
  });

  testWidgets('each subscription says which account it is billed to', (
    tester,
  ) async {
    await open(tester, Rec());
    await tester.tap(find.text('Subscriptions'));
    await tester.pump(const Duration(milliseconds: 500));
    // The fixture ledger pays everything from "Test account".
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('· Test account'), findsWidgets);
    await tester.tap(find.text('FitBox Gym'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const Key('rec_billed_to')), findsOneWidget);
    expect(find.text('Billed to Test account'), findsOneWidget);
  });

  testWidgets('a subscription says what it costs a year and how to stop it', (
    tester,
  ) async {
    await open(tester, Rec());
    await tester.tap(find.text('Subscriptions'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('FitBox Gym'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const Key('rec_yearly')), findsOneWidget);
    expect(find.textContaining(' a year.'), findsOneWidget);
    expect(find.text('How to stop it'), findsOneWidget);
    expect(find.textContaining('cancel with FitBox Gym'), findsOneWidget);
  });

  testWidgets('the calendar shows a dot on due days and the day list below', (
    tester,
  ) async {
    await open(tester, Rec());
    await tester.tap(find.text('Calendar'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('recurring_calendar')), findsOneWidget);
    expect(find.byKey(const Key('cal_dot')), findsWidgets);
    // Today is the 14th; nothing is due. Tap the 28th: the gym. The
    // taller Segmented pushes the last row below the fold on this
    // screen, so scroll to it first, as a person would (#301); the
    // calendar then scrolls its day list into view on the tap.
    await reveal(tester, find.byKey(const Key('cal_day_28')));
    await tester.tap(find.byKey(const Key('cal_day_28')));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('FitBox Gym'), findsOneWidget);
    await reveal(tester, find.byKey(const Key('cal_day_10')));
    await tester.tap(find.byKey(const Key('cal_day_10')));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Powergrid'), findsOneWidget);
  });

  testWidgets(
    'the detail sheet shows history and next date; confirming is remembered and counted',
    (tester) async {
      final rec = Rec();
      await open(tester, rec);
      await reveal(tester, find.text('Cloudbox Storage').last);
      await tester.tap(find.text('Cloudbox Storage').last);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const Key('rec_next')), findsOneWidget);
      expect(find.textContaining('Next expected 22 Nov'), findsOneWidget);
      expect(find.byKey(const Key('rec_history')), findsOneWidget);
      await tester.tap(find.text('Yes, this is recurring'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(rec.events.map((e) => e.name), contains('recurring_confirmed'));
      expect(
        rec.events
            .firstWhere((e) => e.name == 'recurring_confirmed')
            .properties,
        {'cadence': 'monthly'},
      );
      expect(find.textContaining('confirmed'), findsWidgets);
    },
  );

  testWidgets(
    'not recurring hides the series and totals shrink; it can be shown again',
    (tester) async {
      await open(tester, Rec());
      expect(find.text('Powergrid'), findsOneWidget);
      await tester.tap(find.text('Powergrid'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('Not recurring'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Powergrid'), findsNothing);
      expect(find.text('Overdue'), findsNothing);
      await reveal(tester, find.byKey(const Key('rec_hidden')));
      expect(find.text('1 hidden'), findsOneWidget);
      await tester.tap(find.byKey(const Key('rec_hidden')));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('Show'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tapAt(const Offset(10, 10)); // close the sheet
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Powergrid'), findsOneWidget);
    },
  );

  testWidgets('months can be browsed: the next month projects the same bills', (
    tester,
  ) async {
    await open(tester, Rec());
    await tester.tap(find.bySemanticsLabel('Next month'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('December 2026'), findsOneWidget);
    expect(find.text('Paid'), findsNothing);
    expect(find.text('Upcoming'), findsOneWidget);
  });

  testWidgets('with no history it explains itself instead of showing nothing', (
    tester,
  ) async {
    await open(tester, Rec(), ledger: []);
    expect(find.text('Nothing recurring yet'), findsOneWidget);
  });

  testWidgets('Budget links to Recurring and Reports', (tester) async {
    await open(tester, Rec(), at: '/budget');
    await reveal(tester, find.byKey(const Key('manage_more')));
    await tester.tap(find.byKey(const Key('manage_more')));
    await tester.pump(const Duration(milliseconds: 400));
    await reveal(tester, find.byKey(const Key('manage_reports')));
    expect(find.byKey(const Key('manage_reports')), findsOneWidget);
    await reveal(tester, find.byKey(const Key('manage_recurring')));
    await tester.tap(find.byKey(const Key('manage_recurring')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Committed this month'), findsOneWidget);
  });

  testWidgets('Subscriptions show the upcoming renewals and the card (#285)', (
    tester,
  ) async {
    await open(tester, Rec());
    await tester.tap(find.text('Subscriptions'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('subs_upcoming')), findsOneWidget);
    expect(find.text('Upcoming renewals'), findsOneWidget);
    expect(find.text('FitBox Gym · renews 28 Nov'), findsOneWidget);
    expect(find.textContaining('3 days before each renewal'), findsOneWidget);
  });

  testWidgets('two music plans: a calm "You pay for both" card, put away '
      'with Keep both (#285)', (tester) async {
    Transaction tx(String id, String merchant, double amount, int month) =>
        Transaction(
          id: id,
          merchant: merchant,
          amount: amount,
          category: SpendCategory.entertainment,
          date: DateTime(2026, month, 5, 9),
          source: TxSource.manual,
          cardId: 'fixture',
          accountLabel: 'Test account',
        );
    final ledger = [
      ...syntheticLedger(),
      for (var m = 8; m <= 11; m++) ...[
        tx('s$m', 'Spotify', 21.99, m),
        tx('a$m', 'Anghami', 19.99, m),
      ],
    ];
    await open(tester, Rec(), ledger: ledger);
    await tester.tap(find.text('Subscriptions'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('You pay for both'), findsOneWidget);
    expect(
      find.textContaining('Two music plans, AED 504 a year together'),
      findsOneWidget,
    );
    // The list row says it too, until the person answers.
    expect(find.textContaining('You also pay for'), findsNWidgets(2));
    await tester.tap(find.text('Keep both'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('You pay for both'), findsNothing);
    expect(find.textContaining('You also pay for'), findsNothing);
  });
}
