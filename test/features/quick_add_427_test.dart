import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/ai/ask_prompts.dart';
import 'package:pulse/core/engine/receipts/receipt_parsers.dart';
import 'package:pulse/core/router/router.dart' show rootNavigatorKey;
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/widgets.dart' show showPulseSheet;
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/assistant/assistant_sheet.dart';
import 'package:pulse/features/assistant/quick_button.dart';
import 'package:pulse/features/tour/intro/intro_marks.dart';
import 'package:pulse/features/transactions/paid_with.dart';
import 'package:pulse/features/transactions/scan_receipt_sheet.dart';
import 'package:pulse/features/transactions/tx_detail_sheet.dart';

/// #427: Scan in the one expandable pill (review-before-save, never
/// auto-book), merchant-first Type-it with a named preselected card, and
/// a contextual first Ask prompt. Synthetic data only.
CreditCard _card(
  String id, {
  DateTime? due,
  double dueAmount = 0,
  Map<SpendCategory, double> rates = const {},
  Map<SpendCategory, RewardCap> caps = const {},
  bool hasDueDate = true,
}) => CreditCard(
  id: id,
  issuer: 'Example Bank',
  name: id,
  last4: '4242',
  network: CardNetwork.visa,
  gradient: const [Color(0xFF000000), Color(0xFF111111)],
  limit: 10000,
  balance: dueAmount,
  dueDate: due ?? DateTime(2027, 1, 1),
  minDue: 0,
  rewardsLabel: 'Cashback',
  rewardPoints: 0,
  rewardValueAed: 0,
  categoryRates: rates,
  caps: caps,
  hasDueDate: hasDueDate,
);

Transaction _tx(String cardId, DateTime date) => Transaction(
  id: '$cardId-${date.day}',
  merchant: 'Example Shop',
  amount: 10,
  category: SpendCategory.groceries,
  date: date,
  source: TxSource.manual,
  cardId: cardId,
  accountLabel: 'x',
);

void main() {
  group('paper receipt parse (pure)', () {
    test('merchant, bare total, date and card last4', () {
      final r = parsePaperReceipt(
        'CARREFOUR MOE\nTax Invoice\n12/12/2026\n'
        'Milk 12.00\nBread 8.50\nTOTAL 45.00\n'
        'Card ****4242\nThank you',
        now: DateTime(2026, 12, 13),
      );
      expect(r.merchantName, 'CARREFOUR MOE');
      expect(r.totalMinor, 4500);
      expect(r.cardLast4, '4242');
      expect(r.when, DateTime(2026, 12, 12, 12));
    });

    test('currency total wins; cash tendered is not the total', () {
      final r = parsePaperReceipt(
        'Example Cafe\nTOTAL AED 32.50\nCASH AED 50.00\nCHANGE AED 17.50',
      );
      expect(r.totalMinor, 3250);
    });

    test('no total line: total stays missing, never guessed', () {
      final r = parsePaperReceipt('Example Cafe\nLatte 18.00\nCroissant 14.00');
      expect(r.totalMinor, isNull);
      expect(r.merchantName, 'Example Cafe');
    });
  });

  group('preselected paid-with (pure)', () {
    final a = _card('a', rates: {SpendCategory.dining: 5});
    final b = _card('b', rates: {SpendCategory.dining: 1});

    test('last-used card wins over best rate', () {
      expect(
        preselectedPaidWith(
          [a, b],
          [_tx('a', DateTime(2026, 12, 1)), _tx('b', DateTime(2026, 12, 10))],
          SpendCategory.dining,
        ),
        'b',
      );
    });

    test('no history: best cashback card for the category', () {
      expect(preselectedPaidWith([b, a], const [], SpendCategory.dining), 'a');
    });

    test('no cards: null, so Cash is shown honestly', () {
      expect(
        preselectedPaidWith(const [], const [], SpendCategory.dining),
        isNull,
      );
    });
  });

  group('contextual Ask prompt (pure)', () {
    final now = DateTime(2026, 12, 13, 10);

    test('bill due soon is first, with the reason named', () {
      final p = contextualAskPrompt([
        _card('Travel', due: DateTime(2026, 12, 15), dueAmount: 900),
      ], now);
      expect(p?.why, 'Due in 2 days');
      expect(p?.prompt, contains('Travel'));
    });

    test('cap nearly hit when nothing is due soon', () {
      final p = contextualAskPrompt([
        _card(
          'Dining',
          caps: {SpendCategory.dining: const RewardCap(limit: 100, used: 85)},
        ),
      ], now);
      expect(p?.why, 'Cap nearly hit');
      expect(p?.prompt, contains('dining & delivery cashback'));
    });

    test('nothing pressing, or no due day set: generic prompts stay', () {
      expect(contextualAskPrompt([_card('Calm')], now), isNull);
      expect(
        contextualAskPrompt([
          _card(
            'NoDay',
            due: DateTime(2026, 12, 14),
            dueAmount: 500,
            hasDueDate: false,
          ),
        ], now),
        isNull,
      );
    });
  });

  group('widgets', () {
    setUp(() {
      PulseTheme.useGoogleFonts = false;
      quickButtonPersist = false;
      quickButtonState.value = const QuickButtonState(
        loaded: true,
        coachSeen: true,
      );
      quickMenuOpen.value = false;
    });
    tearDown(() {
      quickButtonPersist = true;
      quickButtonState.value = const QuickButtonState();
      quickMenuOpen.value = false;
    });

    Future<void> host(WidgetTester t, Widget child, {double scale = 1}) async {
      t.view.physicalSize = const Size(1170, 2532);
      t.view.devicePixelRatio = 3;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(
              MockPulseRepository(latency: Duration.zero),
            ),
          ],
          child: MaterialApp(
            navigatorKey: rootNavigatorKey,
            theme: PulseTheme.light,
            home: Scaffold(body: child),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 400));
    }

    testWidgets('chevron choices include Scan, all >=44 tall', (t) async {
      await host(
        t,
        const Align(
          alignment: Alignment.bottomRight,
          child: QuickActionButtons(),
        ),
      );
      await t.tap(find.byKey(const Key('quick_add')));
      await t.pumpAndSettle();
      for (final key in [
        'assistant_button',
        'quick_scan',
        'quick_voice',
        'quick_add_manual',
      ]) {
        final f = find.byKey(Key(key));
        expect(f, findsOneWidget, reason: key);
        expect(t.getSize(f).height, greaterThanOrEqualTo(44), reason: key);
      }
      expect(find.text('Scan'), findsOneWidget);
      // Scan can be the 1-tap shortcut too.
      quickButtonState.value = quickButtonState.value.copyWith(
        shortcut: QuickShortcut.scan,
        explicit: true,
      );
      await t.pump();
      expect(find.text('Scan'), findsWidgets);
      expect(t.takeException(), isNull);
    });

    testWidgets('scan review prefills Type-it; nothing saves before Save', (
      t,
    ) async {
      // Presented as a real sheet route, as in the app: review pops it
      // and opens Type-it on the root navigator.
      await host(
        t,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showPulseSheet<void>(
              context,
              builder: (_) => const ScanReceiptSheet(
                initialText:
                    'CARREFOUR MOE\n12/12/2026\nTOTAL 45.00\nCard ****4242',
              ),
            ),
            child: const Text('open scan'),
          ),
        ),
      );
      await t.tap(find.text('open scan'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('scan_found')), findsOneWidget);
      expect(find.text('AED 45.00'), findsOneWidget);
      await t.tap(find.byKey(const Key('scan_review')));
      await t.pumpAndSettle();
      expect(find.byType(AddManualTxSheet), findsOneWidget);
      final merchant = t.widget<TextField>(
        find.byKey(const Key('manual_merchant')),
      );
      expect(merchant.controller?.text, 'CARREFOUR MOE');
      final amount = t.widget<TextField>(
        find.byKey(const Key('manual_amount')),
      );
      expect(amount.controller?.text, '45');
      // Groceries suggested from the merchant, chip selected.
      final chip = t.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'Groceries'),
      );
      expect(chip.selected, isTrue);
      expect(t.takeException(), isNull);
    });

    testWidgets('saving a scanned receipt tells the intros (#662)', (t) async {
      await host(
        t,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showPulseSheet<void>(
              context,
              builder: (_) => const ScanReceiptSheet(
                initialText: 'EXAMPLE CAFE\n12/12/2026\nTOTAL 32.50',
              ),
            ),
            child: const Text('open scan'),
          ),
        ),
      );
      final c = ProviderScope.containerOf(t.element(find.text('open scan')));
      await t.tap(find.text('open scan'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('scan_review')));
      await t.pumpAndSettle();
      // Reviewing is not saving.
      expect(c.read(introMarksProvider), isEmpty);
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(c.read(introMarksProvider), {IntroFact.scannedReceipt});
    });

    testWidgets('a payment typed in by hand is not a scanned receipt', (
      t,
    ) async {
      await host(t, const AddManualTxSheet());
      final c = ProviderScope.containerOf(
        t.element(find.byType(AddManualTxSheet)),
      );
      await t.enterText(find.byKey(const Key('manual_amount')), '12');
      await t.pump();
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(c.read(introMarksProvider), isEmpty);
    });

    testWidgets('merchant-first: typing a known shop sets category + mark', (
      t,
    ) async {
      await host(t, const AddManualTxSheet());
      // Merchant field sits above the amount hero.
      expect(
        t.getTopLeft(find.byKey(const Key('manual_merchant'))).dy,
        lessThan(t.getTopLeft(find.byKey(const Key('manual_amount'))).dy),
      );
      await t.enterText(find.byKey(const Key('manual_merchant')), 'Carrefour');
      await t.pump();
      final chip = t.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'Groceries'),
      );
      expect(chip.selected, isTrue, reason: 'category follows merchant');
      // Paid with names a card, never silent Cash, for a card holder.
      await t.ensureVisible(find.byKey(const Key('manual_paid_with')));
      await t.pump();
      expect(
        find.descendant(
          of: find.byKey(const Key('manual_paid_with')),
          matching: find.text('Cash'),
        ),
        findsNothing,
      );
      expect(t.takeException(), isNull);
    });

    testWidgets('large text: scan + type-it sheets do not overflow', (t) async {
      await host(
        t,
        const ScanReceiptSheet(initialText: 'Example Cafe\nTOTAL AED 32.50'),
        scale: 2,
      );
      expect(t.takeException(), isNull);
      await host(t, const AddManualTxSheet(), scale: 2);
      expect(t.takeException(), isNull);
    });
  });
}
