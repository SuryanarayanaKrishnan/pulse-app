import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/benefits_wallet.dart';
import 'package:pulse/core/engine/catalog.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/benefits_providers.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/cards/benefits_wallet_screen.dart';
import 'package:pulse/features/cards/benefits_wallet_section.dart';

/// #393: spend-to-unlock perks read their threshold from the catalog's own
/// words and their progress from this cycle's spend on the held card; the
/// wallet has its own screen with Ready to use, Close to unlocking and
/// Vouchers. Synthetic cards only.
CatalogCard synthetic(
  Map<String, Object?> benefits, {
  DateTime? checked,
  String id = 'example-gold',
}) => CatalogCard(
  id: id,
  issuer: 'Example Bank',
  name: 'Gold',
  network: 'visa',
  annualFeeMinor: 0,
  minSalaryMinor: null,
  rewardStructure: const {'unit': 'cashback', 'base_rate': 0.01, 'rules': []},
  perks: {'benefits': benefits},
  verifiedOn: checked,
);

void main() {
  final now = DateTime(2026, 12, 16, 10);
  final cycleEnd = DateTime(2026, 12, 31);

  group('spendThreshold reads only the catalog words', () {
    test('monthly spend in text or conditions', () {
      expect(
        spendThreshold('4 sessions a month, needs AED 8,000 monthly spend'),
        (minor: 800000, previousCycle: false),
      );
      expect(spendThreshold('2 rounds a month', 'AED 5,000 spend in month'), (
        minor: 500000,
        previousCycle: false,
      ));
      expect(
        spendThreshold('Golf', 'AED 10,000 retail spend in the calendar month'),
        (minor: 1000000, previousCycle: false),
      );
      expect(
        spendThreshold(
          '2 per month at 18 sites, needs AED 5,000 monthly '
          'retail spend',
        ),
        (minor: 500000, previousCycle: false),
      );
    });

    test('the spend amount, not a cashback ceiling before it', () {
      expect(
        spendThreshold(
          '10% back up to AED 50/month after AED 4,000 monthly '
          'spend',
        ),
        (minor: 400000, previousCycle: false),
      );
    });

    test('previous-cycle spend unlocks the next cycle', () {
      expect(
        spendThreshold(
          'Lounge access',
          'Previous statement cycle retail spend of AED 7,000 or more',
        ),
        (minor: 700000, previousCycle: true),
      );
    });

    test('a second clause about a guest is not the perk threshold', () {
      expect(
        spendThreshold(
          '14 visits/yr after USD 1 international spend (3-month '
          'activation); second guest 6 visits after AED 5,000 monthly spend',
        ),
        isNull,
      );
    });

    test('no period, USD only or no amount: nothing claimed', () {
      expect(spendThreshold('Free golf with AED 5,000 spend'), isNull);
      expect(spendThreshold('8 visits a year; USD 1 foreign spend'), isNull);
      expect(spendThreshold('4 VOX BOGO a month'), isNull);
    });
  });

  test('cycle spend fills progress, unlock line names card and date', () {
    final items = catalogBenefits(
      synthetic({
        'valet': {
          'text': '2 per month, needs AED 5,000 monthly spend',
          'count_per_month': 2,
        },
        'golf': {
          'text': '2 rounds a month',
          'conditions':
              'AED 2,000 spend '
              'in month',
        },
        'lounge': {'text': '4 visits/yr', 'count_per_year': 4},
      }),
      cycleSpendMinor: 350000,
      cycleEnd: cycleEnd,
    );
    final valet = items.firstWhere((b) => b.kind == BenefitKind.valet);
    expect(valet.spendTargetMinor, 500000);
    expect(valet.progress, closeTo(0.7, 1e-9));
    expect(valet.state(now), BenefitState.close);
    expect(valet.unlockLine(), 'AED 1,500 more on Example Bank Gold by 31 Dec');
    expect(
      benefitStatus(valet, now),
      startsWith('AED 1,500 more on Example Bank Gold by 31 Dec'),
    );
    final golf = items.firstWhere((b) => b.kind == BenefitKind.golf);
    expect(golf.state(now), BenefitState.ready);
    expect(golf.unlockLine(), 'unlocked this cycle');
    final lounge = items.firstWhere((b) => b.kind == BenefitKind.lounge);
    expect(lounge.spendTargetMinor, isNull, reason: 'no spend words');

    final wallet = benefitsWallet(items, now: now);
    expect(wallet.close.map((b) => b.id), ['example-gold:valet']);
    expect(wallet.ready.map((b) => b.id), contains('example-gold:golf'));
    expect(
      benefitsTileSummary(wallet),
      '2 ready to use · 1 close to unlocking',
    );
    expect(
      benefitAnswer(items, kind: BenefitKind.valet, now: now),
      contains('AED 1,500 more by 31 Dec'),
    );
  });

  test('a welcome target with unknown progress is not ready', () {
    final w = catalogBenefits(
      CatalogCard(
        id: 'example-gold',
        issuer: 'Example Bank',
        name: 'Gold',
        network: 'visa',
        annualFeeMinor: 0,
        minSalaryMinor: null,
        rewardStructure: const {'unit': 'cashback', 'base_rate': 0.01},
        perks: const {
          'welcome_offer': {
            'text': 'AED 300 for AED 5,000 in 45 days',
            'min_spend_minor': 500000,
          },
        },
      ),
    ).single;
    expect(w.state(now), BenefitState.unknown);
    expect(benefitsWallet([w], now: now).ready, isEmpty);
  });

  test('without cycle spend no target is claimed', () {
    final items = catalogBenefits(
      synthetic({
        'valet': {'text': '2 per month, needs AED 5,000 monthly spend'},
      }),
    );
    expect(items.single.spendTargetMinor, isNull);
    expect(items.single.unlockLine(), isNull);
    expect(items.single.state(now), BenefitState.ready);
  });

  test('close to unlocking lists the nearest first', () {
    final items = [
      ...catalogBenefits(
        synthetic({
          'valet': {'text': '1 a month, needs AED 10,000 monthly spend'},
        }, id: 'a'),
        cycleSpendMinor: 100000,
        cycleEnd: cycleEnd,
      ),
      ...catalogBenefits(
        synthetic({
          'cinema': {'text': '2 tickets a month after AED 3,000 monthly spend'},
        }, id: 'b'),
        cycleSpendMinor: 250000,
        cycleEnd: cycleEnd,
      ),
    ];
    final close = benefitsWallet(items, now: now).close;
    expect(close.map((b) => b.id), ['b:cinema', 'a:valet']);
  });

  test('bundled catalog: spend thresholds parse on many cards', () {
    final doc = jsonDecode(
      File('assets/catalog/cards.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final cat = CardCatalog.fromJson(doc).cards;
    var withThreshold = 0;
    for (final c in cat) {
      final items = catalogBenefits(c, cycleSpendMinor: 0, cycleEnd: cycleEnd);
      if (items.any((b) => b.unlockBy != null)) withThreshold++;
      for (final b in items) {
        if (b.unlockBy == null) continue;
        final t = b.spendTargetMinor!;
        // Every threshold is a plausible monthly spend, never a fee.
        expect(t, inInclusiveRange(100000, 2000000), reason: b.id);
      }
    }
    expect(withThreshold, greaterThanOrEqualTo(30));
  });

  test('as-of note: newest check date and unchecked count', () {
    final items = [
      ...catalogBenefits(
        synthetic(
          {
            'lounge': {'text': '4 visits/yr'},
          },
          checked: DateTime(2026, 11, 28),
          id: 'a',
        ),
      ),
      ...catalogBenefits(
        synthetic({
          'golf': {'text': '1 round a month'},
        }, id: 'b'),
      ),
    ];
    final note = catalogAsOfNote(items)!;
    expect(note, contains('Checked as of 28 Nov 2026'));
    expect(note, contains('1 of 2 cards not checked yet'));
    expect(catalogAsOfNote(const []), isNull);
  });

  group('screen', () {
    setUp(() => AppClock.source = () => now);
    tearDown(() => AppClock.source = DateTime.now);

    List<BenefitItem> seed() => [
      ...catalogBenefits(
        synthetic({
          'valet': {
            'text': '2 per month, needs AED 5,000 monthly spend',
            'count_per_month': 2,
          },
          'lounge': {'text': '4 visits/yr; guests USD 32', 'count_per_year': 4},
        }, checked: DateTime(2026, 11, 28)),
        cycleSpendMinor: 350000,
        cycleEnd: cycleEnd,
      ),
    ];

    Future<void> pump(
      WidgetTester tester, {
      bool dark = false,
      Size size = const Size(393, 852),
      double textScale = 1,
      List<BenefitItem>? items,
      List<CreditCard> cards = const [],
    }) async {
      PulseTheme.useGoogleFonts = false;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            benefitsItemsProvider.overrideWith((ref) async => items ?? seed()),
            myCardsProvider.overrideWith((ref) async => cards),
          ],
          child: MaterialApp(
            theme: dark ? PulseTheme.dark : PulseTheme.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: const BenefitsWalletScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('ready, close with AED line, empty vouchers, as-of', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('Benefits wallet'), findsOneWidget);
      expect(find.text('Ready to use'), findsOneWidget);
      expect(find.text('Close to unlocking'), findsOneWidget);
      expect(
        find.textContaining('AED 1,500 more on Example Bank Gold by 31 Dec'),
        findsOneWidget,
      );
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text('Vouchers'), findsOneWidget);
      expect(find.byKey(const Key('benefits_vouchers_empty')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('benefits_as_of')),
        200,
      );
      expect(find.textContaining('Checked as of 28 Nov 2026'), findsOneWidget);
      // Each benefit once across the lead shelves.
      expect(find.text('Valet parking'), findsOneWidget);
      expect(find.text('Airport lounge'), findsOneWidget);
    });

    testWidgets('a voucher shows under Vouchers, not the empty line', (
      tester,
    ) async {
      await pump(
        tester,
        items: [
          const BenefitItem(
            id: 'user:1',
            cardKey: 'example-gold',
            cardLabel: 'Example Bank Gold',
            kind: BenefitKind.voucher,
            title: 'Synthetic AED 50 voucher',
            detail: 'synthetic',
            code: 'TEST-CODE',
            source: BenefitSource.user,
          ),
        ],
      );
      expect(find.text('Synthetic AED 50 voucher'), findsOneWidget);
      expect(find.byKey(const Key('benefits_vouchers_empty')), findsNothing);
      expect(find.byKey(const Key('benefits_as_of')), findsNothing);
    });

    testWidgets('dark, small phone, large text: no overflow', (tester) async {
      await pump(
        tester,
        dark: true,
        size: const Size(375, 667),
        textScale: 1.3,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Close to unlocking'), findsOneWidget);
    });

    testWidgets('Add voucher opens the form', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('benefits_add_voucher')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('benefit-title')), findsOneWidget);
    });

    testWidgets('two cards of one product: picker lists it once', (
      tester,
    ) async {
      CreditCard held(String id, String last4) => CreditCard(
        id: id,
        issuer: 'Example Bank',
        name: 'Gold',
        last4: last4,
        network: CardNetwork.visa,
        gradient: const [Colors.black, Colors.black],
        limit: 10000,
        balance: 0,
        dueDate: DateTime(2027, 1, 5),
        minDue: 0,
        rewardsLabel: '',
        rewardPoints: 0,
        rewardValueAed: 0,
        categoryRates: const {},
      );
      await pump(
        tester,
        cards: [held('a', '1111'), held('b', '2222'), held('c', '3333')],
      );
      await tester.tap(find.byKey(const Key('benefits_add_voucher')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('benefit-title')), findsOneWidget);
    });
  });
}
