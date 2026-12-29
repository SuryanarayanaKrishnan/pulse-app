import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/features/cards/card_widgets.dart';
import 'package:pulse/data/card_util.dart';
import 'package:pulse/data/models.dart';

import '../../qa/harness.dart';
import '../../qa/seed.dart';

CreditCard _card({double total = 1250, double min = 0, bool bill = true}) =>
    CreditCard(
      id: 'k1',
      issuer: 'Mashreq',
      name: 'Cashback',
      last4: '6601',
      network: CardNetwork.visa,
      gradient: const [Color(0xFF000000), Color(0xFF111111)],
      limit: 20000,
      balance: total,
      dueDate: DateTime(2027, 1, 5),
      minDue: min,
      statementBalance: bill ? total : null,
      rewardsLabel: 'Cashback this cycle',
      rewardPoints: 0,
      rewardValueAed: 0,
      categoryRates: const {},
    );

void main() {
  group('minimum due', () {
    test('a balance with a zero minimum is unknown, not AED 0', () {
      expect(dueInfo(_card()).minKnown, isFalse);
      expect(dueInfo(_card(min: 63)).minKnown, isTrue);
      expect(dueInfo(_card(total: 0)).minKnown, isTrue);
      expect(dueInfo(_card(total: 0, bill: false)).minKnown, isFalse);
    });

    Future<void> show(WidgetTester tester, CreditCard card) async {
      PulseTheme.useGoogleFonts = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: PulseTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(child: PaymentDetails(card)),
          ),
        ),
      );
    }

    testWidgets('payment details say the minimum is not known yet', (
      tester,
    ) async {
      await show(tester, _card());
      final row = find.byKey(const Key('payment_minimum'));
      expect(
        find.descendant(of: row, matching: find.text('Not known yet')),
        findsOneWidget,
      );
      expect(find.text('Shows once your statement arrives'), findsOneWidget);

      await show(tester, _card(min: 63));
      expect(
        find.descendant(of: row, matching: find.text('AED 63.00')),
        findsOneWidget,
      );
    });
  });

  group('Home', () {
    setUp(() => AppClock.source = () => DateTime(2026, 12, 11, 10));
    tearDown(() => AppClock.source = DateTime.now);

    testWidgets(
      'card payments show cashback beside the due, never "min AED 0", '
      'and the hero says when the next card bill lands',
      (tester) async {
        final app = await launchApp(
          tester,
          data: QaData.empty,
          location: '/home',
          size: const Size(1170, 5200),
        );
        await seedTypical(app);
        await app.settle(10);

        // Three cards owe money, all due on 5 Jan, after this period.
        final note = find.byKey(const Key('hero_later_dues'));
        expect(note, findsOneWidget);
        expect(
          tester.widget<Text>(note).data,
          'Card bills fall on 5 Jan, after this period. AED 15,250 on them '
          'so far, not all bills are in yet.',
        );
        // Nothing comes off this period, so one sentence replaces three
        // grey "AED 0" figures.
        expect(find.byKey(const Key('hero_nothing_promised')), findsOneWidget);
        expect(find.text('Card dues'), findsNothing);
        // The card payments section sits further down Home, under the
        // day's list: bring it into view (the list builds lazily).
        final section = find.byKey(const Key('home_card_payments'));
        await tester.scrollUntilVisible(
          section,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(section, findsOneWidget);
        expect(
          find.descendant(of: section, matching: find.text('Card payments')),
          findsOneWidget,
        );
        expect(find.textContaining('min AED 0'), findsNothing);
        await shutDown(tester);
      },
    );
  });
}
