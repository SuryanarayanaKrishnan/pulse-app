import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/features/cards/card_pick_parts.dart';

import '../../qa/harness.dart';

CreditCard _card(
  String id,
  String issuer, {
  double fee = 0,
  double base = 1,
  Map<SpendCategory, double> rates = const {},
  String highlight = '',
}) => CreditCard(
  id: id,
  issuer: issuer,
  name: id,
  last4: '',
  network: CardNetwork.visa,
  gradient: const [Colors.black, Colors.black],
  limit: 0,
  balance: 0,
  dueDate: DateTime(2027),
  minDue: 0,
  rewardsLabel: '',
  rewardPoints: 0,
  rewardValueAed: 0,
  categoryRates: rates,
  annualFee: fee,
  owned: false,
  baseRate: base,
  highlight: highlight,
);

void main() {
  group('pick lines', () {
    test('best rate and no fee', () {
      final k = _card('a', 'ADCB', rates: {SpendCategory.dining: 6});
      expect(cardPickLine(k), 'Up to 6% · No fee');
    });

    test('a fee reads as a yearly amount', () {
      final k = _card('a', 'ADCB', fee: 383.25, base: 0.5);
      expect(cardPickLine(k), 'Up to 0.5% · AED 383 a year');
    });

    test('list detail leads with where the rate applies', () {
      final k = _card(
        'a',
        'ADCB',
        fee: 300,
        rates: {SpendCategory.dining: 6},
        highlight: '6% on dining',
      );
      expect(cardPickDetail(k), '6% on dining · AED 300 a year');
    });

    test('a card that earns nothing shows only its fee', () {
      expect(cardPickLine(_card('a', 'X', base: 0)), 'No fee');
    });
  });

  test('banks with the most cards come first, ties by name', () {
    final cards = [
      _card('1', 'FAB'),
      _card('2', 'ENBD'),
      _card('3', 'FAB'),
      _card('4', 'ADCB'),
      _card('5', 'ENBD'),
      _card('6', 'Mashreq'),
    ];
    expect(issuersByCount(cards), ['ENBD', 'FAB', 'ADCB', 'Mashreq']);
    expect(filterCatalog(cards, query: '', issuer: 'FAB').map((k) => k.id), [
      '1',
      '3',
    ]);
    expect(filterCatalog(cards, query: 'mash', issuer: null).map((k) => k.id), [
      '6',
    ]);
  });

  testWidgets('setup card step: a bank chip narrows the grid to that bank', (
    tester,
  ) async {
    AppClock.source = () => DateTime(2026, 12, 11, 10);
    addTearDown(() => AppClock.source = DateTime.now);
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/setup/cards',
      size: const Size(786, 1704),
      dpr: 2,
    );
    await app.settle(6);
    expect(find.byKey(const Key('issuer-chips')), findsOneWidget);
    expect(find.byKey(const Key('issuer-chip-all')), findsOneWidget);

    // The first bank chip is the bank with the most cards.
    final chips = tester
        .widgetList<ChoiceChip>(find.byType(ChoiceChip))
        .toList();
    final firstBank = chips[1].key! as ValueKey<String>;
    final bank = firstBank.value.substring('issuer-chip-'.length);
    await tester.tap(find.byKey(firstBank));
    await app.settle(4);

    final names = tester
        .widgetList<Text>(
          find.byWidgetPredicate(
            (w) =>
                w is Text &&
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith('setup-name-'),
          ),
        )
        .map((t) => t.data!)
        .toList();
    expect(names, isNotEmpty);
    for (final n in names) {
      expect(n, startsWith(bank));
    }
    // Every tile says its best rate and its fee.
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Text &&
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('setup-line-') &&
            (w.data!.contains('fee') || w.data!.contains('a year')),
      ),
      findsWidgets,
    );

    // Tapping the chosen chip again shows every bank.
    await tester.tap(find.byKey(firstBank));
    await app.settle(4);
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const Key('issuer-chip-all')))
          .selected,
      isTrue,
    );
    await shutDown(tester);
  });
}
