import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/card_suggestions.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/cards/suggestion_widgets.dart';
import 'package:pulse/features/onboarding/setup_steps.dart';

import '../../qa/harness.dart';

/// #732 on a small phone, at normal and double text size.
CardSuggestion _s({
  bool hasCards = false,
  double? minSalary = 5000,
  String? page = 'https://www.bank.example/card',
}) => CardSuggestion(
  card: CreditCard(
    id: 'sample',
    issuer: 'Sample Bank',
    name: 'Cashback',
    last4: '0000',
    network: CardNetwork.visa,
    gradient: const [Color(0xFF123456), Color(0xFF654321)],
    limit: 0,
    balance: 0,
    dueDate: DateTime(2027),
    minDue: 0,
    rewardsLabel: '',
    rewardPoints: 0,
    rewardValueAed: 0,
    annualFee: 100,
    categoryRates: {SpendCategory.groceries: 5},
  ),
  annualGain: 800,
  topCategory: SpendCategory.groceries,
  typical: true,
  lines: const [
    SuggestionLine(
      category: SpendCategory.groceries,
      spend: 1500,
      earns: 75,
      have: 0,
    ),
  ],
  spend: typicalMonthlySpend,
  hasCards: hasCards,
  minSalary: minSalary,
  minMonthlySpend: 3000,
  caps: const [(on: null, aed: 500)],
  bankPage: page,
);

Future<void> _pump(WidgetTester tester, Widget child, double scale) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(750, 1334);
  tester.view.devicePixelRatio = 2;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(
    MaterialApp(
      theme: PulseTheme.light,
      home: Scaffold(body: child),
    ),
  );
  await tester.pump();
}

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets('a suggestion shows its working, x$scale', (tester) async {
      await _pump(tester, SuggestionSheet(_s()), scale);
      String fact(String k) => tester
          .widgetList<Text>(
            find.descendant(
              of: find.byKey(Key('suggestion_$k')),
              matching: find.byType(Text),
            ),
          )
          .last
          .data!;
      expect(fact('min_salary'), 'AED 5,000 a month');
      expect(fact('fee'), 'AED 100');
      expect(fact('cap'), 'Whole card AED 500');
      expect(fact('min_spend'), 'AED 3,000, or it pays nothing');
      expect(fact('spend'), contains('Groceries AED 1,500'));
      expect(
        find.text(
          'AED 75.00 a month x 12, less the AED 100.00 fee = AED 800 a year.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('your current cards'), findsNothing);
      expect(find.byKey(const Key('suggestion_bank_page')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('unknown facts say so, x$scale', (tester) async {
      await _pump(
        tester,
        SuggestionSheet(_s(minSalary: null, page: null, hasCards: true)),
        scale,
      );
      expect(find.text('Unknown. Ask the bank'), findsOneWidget);
      expect(find.byKey(const Key('suggestion_bank_page')), findsNothing);
      expect(find.byKey(const Key('suggestion_no_bank_page')), findsOneWidget);
      expect(find.textContaining('more than your current cards'), findsOne);
      expect(tester.takeException(), isNull);
    });

    testWidgets('setup: no card yet leads to suggestions, x$scale', (
      tester,
    ) async {
      final app = await launchApp(
        tester,
        data: QaData.empty,
        session: SessionController(
          onboarded: true,
          requireSignIn: false,
          store: MemoryKvStore(),
        ),
        location: '/connect',
        size: const Size(750, 1334),
        dpr: 2,
        textScale: scale,
        overrides: [
          iosCaptureProvider.overrideWithValue(true),
          // A salary Pulse knows, so cards out of reach stand apart.
          manualSalaryProvider.overrideWith(
            (ref) async => const ManualSalary(amountMinor: 600000, day: 25),
          ),
        ],
      );
      Future<void> tap(String key) async {
        await tester.ensureVisible(find.byKey(Key(key)));
        await app.settle(2);
        await tester.tap(find.byKey(Key(key)));
        await app.settle(8);
      }

      await tap('setup-skip'); // past months
      await tap('setup-next');
      expect(find.text('Which cards do you hold?'), findsOneWidget);
      await tap('setup-no-card');
      expect(find.text('Your first card'), findsOneWidget);
      expect(find.text('Cards worth having'), findsOneWidget);
      expect(find.textContaining('Minimum salary'), findsWidgets);
      expect(find.textContaining('current cards'), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const Key('suggestions_higher_salary')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('first_card_list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('Needs a higher salary'), findsOneWidget);
      await tap('first_card_done');
      expect(find.text('Set up Pulse'), findsOneWidget);
      final p = await app.container.read(setupProgressProvider.future);
      expect(p.stateOf(SetupStep.cards), SetupState.skipped);
      expect(find.text('Start: Your cards'), findsNothing);
      expect(tester.takeException(), isNull);
      expect(app.errors.drain(), isEmpty);
      await shutDown(tester);
    });
  }

  testWidgets('the bank\'s page opens outside the app', (tester) async {
    final calls = <MethodCall>[];
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      c,
    ) async {
      calls.add(c);
      return true;
    });
    await _pump(tester, SuggestionSheet(_s()), 1);
    final b = find.byKey(const Key('suggestion_bank_page'));
    await tester.ensureVisible(b);
    await tester.tap(b);
    await tester.pump();
    final launch = calls.singleWhere((c) => c.method == 'launch');
    final args = launch.arguments as Map;
    expect(args['url'], 'https://www.bank.example/card');
    expect(args['useWebView'], isFalse, reason: 'the phone\'s own browser');
  });
}
