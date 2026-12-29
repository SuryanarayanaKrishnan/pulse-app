import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/ai/answer_card.dart';
import 'package:pulse/core/ai/assistant_quick.dart';
import 'package:pulse/core/ai/assistant_services.dart' show SubLine;
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/widgets.dart' show CategoryIcon;
import 'package:pulse/data/insights.dart' show SafeToSpend;
import 'package:pulse/data/models.dart';
import 'package:pulse/features/assistant/answers/answer_view.dart';

/// Widget proof for each structured answer card (#501, #503): lead, hero,
/// list with filters and total, verdict, bars, provenance, "How I worked
/// this out", follow-ups. Synthetic data only.
void main() {
  final now = DateTime(2026, 12, 16, 10);
  late List<String> picked;
  late int corrected;

  Future<void> pump(
    WidgetTester t,
    AnswerCard card, {
    bool dark = false,
  }) async {
    PulseTheme.useGoogleFonts = false;
    picked = [];
    corrected = 0;
    t.view.physicalSize = const Size(393 * 3, 1600 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: dark ? PulseTheme.dark : PulseTheme.light,
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: AnswerView(
              card: card,
              checks: const ['Checking your cards'],
              elapsed: const Duration(milliseconds: 1200),
              onPick: picked.add,
              onCorrect: () => corrected++,
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  String richText(WidgetTester t, Key key) => t
      .widget<RichText>(
        find
            .descendant(of: find.byKey(key), matching: find.byType(RichText))
            .first,
      )
      .text
      .toPlainText();

  testWidgets('due: lead, hero, list, filter, total, provenance, workings', (
    t,
  ) async {
    final card = dueSoonCard(
      [
        (what: 'Streamly', amount: 74, on: DateTime(2026, 12, 17)),
        (what: 'Example Card ••1234', amount: 59, on: DateTime(2026, 12, 17)),
        (what: 'Musicly', amount: 25, on: DateTime(2026, 12, 28)),
      ],
      now,
      days: 14,
      payday: DateTime(2026, 12, 25),
      reservedMinor: 50000,
      reservedUntil: DateTime(2026, 12, 25),
      cardsRead: 1,
      subsRead: 2,
    )!;
    await pump(t, card);
    expect(
      richText(t, const Key('answer_lead')),
      '3 payments, from 17 Dec to 28 Dec. Next payday 25 Dec.',
    );
    expect(find.text('DUE · 16–30 DEC'), findsOneWidget);
    expect(find.text('AED 158'), findsNWidgets(2)); // hero + total row
    expect(
      find.text('Already set aside in your plan'),
      findsNothing,
      reason: 'Musicly falls after payday',
    );
    expect(find.text('Coming up'), findsOneWidget);
    expect(find.text('TOTAL · 3 PAYMENTS'), findsOneWidget);
    expect(
      find.text('FROM YOUR CARD BILLS + SUBSCRIPTIONS · 16–30 DEC'),
      findsOneWidget,
    );

    await t.tap(find.text('Due this week 2'));
    await t.pumpAndSettle();
    expect(find.text('Musicly'), findsNothing);
    expect(find.text('TOTAL · 2 PAYMENTS'), findsOneWidget);
    expect(find.text('AED 133'), findsOneWidget);
    expect(find.text('AED 158'), findsOneWidget, reason: 'hero stays whole');

    // Folded until tapped; open, it lists the real checks with counts.
    expect(find.byKey(const Key('answer_how_worked_steps')), findsNothing);
    await t.tap(find.byKey(const Key('answer_how_worked')));
    await t.pumpAndSettle();
    expect(
      find.text('Read 1 card with a balance and a due date'),
      findsOneWidget,
    );
    expect(find.text('Added them up: AED 158'), findsOneWidget);

    await t.tap(find.text('When is payday?'));
    expect(picked, ['When is payday?']);
    await t.tap(find.text('That’s not right'));
    expect(corrected, 1);
  });

  testWidgets('set aside shows only when true; fils show decimals', (t) async {
    final card = dueSoonCard(
      [(what: 'Streamly', amount: 74.5, on: DateTime(2026, 12, 17))],
      now,
      days: 14,
      reservedMinor: 50000,
      reservedUntil: DateTime(2026, 12, 25),
    )!;
    await pump(t, card, dark: true);
    expect(find.text('Already set aside in your plan'), findsOneWidget);
    expect(find.text('AED 74.50'), findsWidgets);
  });

  testWidgets('afford: verdict first, numbers behind it, card to pay with', (
    t,
  ) async {
    await pump(
      t,
      affordCard(
        amount: 800,
        s: const SafeToSpend(
          today: 120,
          available: 1240,
          bills: 300,
          cardDues: 0,
          goals: 0,
          daysLeft: 9,
        ),
        now: now,
        card: const BestCardPick(name: 'Example Cashback', ratePct: 5),
        cardBack: 40,
      ),
    );
    expect(find.byKey(const Key('answer_verdict')), findsOneWidget);
    expect(find.text('Almost'), findsOneWidget);
    expect(find.text('The numbers behind it'), findsOneWidget);
    expect(find.text('Left until month end after it'), findsOneWidget);
    expect(find.text('AED 440'), findsOneWidget);
    expect(find.text('Card dues before month end'), findsNothing);
    expect(find.text('Example Cashback'), findsOneWidget);
    expect(find.text('about AED 40 back'), findsOneWidget);
    expect(find.byKey(const Key('answer_list_card')), findsNothing);
  });

  testWidgets('compare: three bars, the hero is this month', (t) async {
    await pump(
      t,
      monthCompareCard(
        thisMonth: 1200,
        lastToSameDay: 1000,
        lastWhole: 2500,
        start: DateTime(2026, 12, 1),
        today: DateTime(2026, 12, 16),
        lastStart: DateTime(2026, 11, 1),
        lastSameDay: DateTime(2026, 11, 16),
        lastEnd: DateTime(2026, 11, 30),
        now: now,
      ),
    );
    expect(find.byKey(const Key('answer_facts_card')), findsOneWidget);
    expect(find.text('AED 1,200'), findsNWidgets(2));
    expect(find.text('This month, 1–16 Dec'), findsOneWidget);
    expect(find.text('All of last month, 1–30 Nov'), findsOneWidget);
    expect(find.byType(LayoutBuilder), findsNWidgets(3));
  });

  testWidgets('spend by category: category marks and over-budget filter', (
    t,
  ) async {
    await pump(
      t,
      spendByCategoryCard(
        const [
          BudgetLine(
            category: SpendCategory.groceries,
            planned: 1500,
            spent: 920,
          ),
          BudgetLine(category: SpendCategory.dining, planned: 600, spent: 710),
        ],
        now,
        from: DateTime(2026, 12, 1),
      )!,
    );
    expect(find.byType(CategoryIcon), findsNWidgets(2));
    await t.tap(find.text('Over budget 1'));
    await t.pumpAndSettle();
    expect(find.text(SpendCategory.groceries.label), findsNothing);
    expect(find.text('TOTAL · 1 CATEGORY'), findsOneWidget);
  });

  testWidgets('subscriptions: flagged filter and monthly total', (t) async {
    await pump(
      t,
      subscriptionsCard(const [
        SubLine(
          key: 'a',
          merchant: 'Streamly',
          cadence: 'monthly',
          amountMinor: 5900,
          nextOn: '2026-12-17',
        ),
        SubLine(
          key: 'b',
          merchant: 'Gymly',
          cadence: 'monthly',
          amountMinor: 3000,
          nextOn: '2026-12-29',
          flags: ['unused'],
        ),
      ], now)!,
    );
    expect(find.text('PER MONTH · 2 SUBSCRIPTIONS'), findsOneWidget);
    await t.ensureVisible(find.text('To look at 1'));
    await t.pumpAndSettle();
    await t.tap(find.text('To look at 1'));
    await t.pumpAndSettle();
    expect(find.text('Streamly'), findsNothing);
    expect(find.text('AED 30 monthly · not used lately'), findsOneWidget);
  });

  testWidgets('balances, transaction and latest payments', (t) async {
    final c = CreditCard(
      id: 'x',
      issuer: 'Example Bank',
      name: 'Example Card',
      last4: '1234',
      network: CardNetwork.visa,
      gradient: const [Color(0xFF123456), Color(0xFF654321)],
      limit: 10000,
      balance: 1200,
      dueDate: DateTime(2026, 12, 18),
      minDue: 0,
      statementBalance: 1200,
      rewardsLabel: '',
      rewardPoints: 0,
      rewardValueAed: 0,
      categoryRates: const {},
    );
    await pump(t, balancesCard([c], now)!);
    expect(find.text('YOU OWE · 1 CARD'), findsOneWidget);
    expect(find.text('due 18 Dec · 12% of limit'), findsOneWidget);
    expect(find.text('Example Card ••1234'), findsOneWidget);

    Transaction tx(double a, DateTime d) => Transaction(
      id: '$d',
      merchant: 'Example Market',
      amount: a,
      category: SpendCategory.groceries,
      date: d,
      source: TxSource.sms,
      cardId: 'c',
      accountLabel: '',
    );
    final txs = [
      tx(230.5, DateTime(2026, 12, 14)),
      tx(96, DateTime(2026, 12, 9)),
    ];
    await pump(t, transactionCard(txs, now)!);
    expect(find.text('LAST PAYMENT · 14 DEC'), findsOneWidget);
    expect(find.text('Recent at Example Market'), findsOneWidget);
    expect(find.byKey(const Key('answer_total')), findsNothing);

    await pump(
      t,
      paymentsCard(
        txs,
        now,
        from: DateTime(2026, 12, 9),
        periodLabel: 'lately',
        recent: true,
      )!,
    );
    expect(find.byKey(const Key('answer_hero')), findsNothing);
    expect(find.text('LATEST PAYMENTS'), findsNothing);
    expect(find.text('Example Market'), findsNWidgets(2));
  });

  testWidgets('large text does not overflow on a small phone', (t) async {
    PulseTheme.useGoogleFonts = false;
    t.view.physicalSize = const Size(375 * 2, 2400 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final card = dueSoonCard(
      [
        (
          what: 'A very long subscription name indeed',
          amount: 1234567.89,
          on: DateTime(2026, 12, 17),
        ),
        (what: 'Example Card ••1234', amount: 59, on: DateTime(2026, 12, 18)),
      ],
      now,
      days: 14,
    )!;
    await t.pumpWidget(
      MaterialApp(
        theme: PulseTheme.light,
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(375, 2400),
            textScaler: TextScaler.linear(1.3),
          ),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: AnswerView(card: card, onPick: (_) {}, onCorrect: () {}),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
