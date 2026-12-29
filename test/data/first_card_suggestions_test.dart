import 'dart:convert';
import 'dart:io';

import 'package:flutter/painting.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/catalog.dart';
import 'package:pulse/core/engine/welcome_offers.dart' show bankPageOf;
import 'package:pulse/data/card_suggestions.dart';
import 'package:pulse/data/models.dart';

/// #732: a suggestion shows what the bank asks for and how its yearly figure
/// is made, and never promises what the card's own rules would not pay.
CatalogCard _entry(
  String id, {
  double groceries = 0.05,
  double base = 0,
  double? cap,
  double? totalCap,
  int minSpend = 0,
  int fee = 0,
  int? salary,
  String? source,
  String status = 'active',
}) => CatalogCard(
  id: id,
  issuer: 'Sample Bank',
  name: id,
  network: 'visa',
  annualFeeMinor: fee,
  minSalaryMinor: salary,
  source: source,
  rewardStructure: {
    'unit': 'cashback',
    'base_rate': base,
    if (minSpend > 0) 'min_monthly_spend_minor': minSpend,
    'monthly_total_cap_units': ?totalCap,
    'rules': [
      {
        'name': 'Groceries',
        'categories': ['groceries'],
        'rate': groceries,
        'monthly_cap_units': ?cap,
      },
    ],
  },
  perks: {'status': status},
);

CreditCard _card(CatalogCard e) => CreditCard(
  id: e.id,
  catalogId: e.id,
  issuer: e.issuer,
  name: e.name,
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
  annualFee: e.annualFeeMinor / 100,
  categoryRates: const {},
);

List<CardSuggestion> _suggest(
  List<CatalogCard> entries, {
  List<CatalogCard> owned = const [],
  int? salary,
}) => suggestCards(
  catalog: [for (final e in entries) _card(e)],
  owned: [for (final e in owned) _card(e)],
  entries: [...entries, ...owned],
  txs: const [],
  now: DateTime(2026, 12, 11),
  salaryMinor: salary,
);

void main() {
  test('the yearly figure is its lines times 12, less the fee', () {
    final s = _suggest([_entry('a', fee: 10000, base: 0.01)]).single;
    final month = s.lines.fold(0.0, (a, l) => a + l.gain);
    expect(s.annualGain, closeTo(month * 12 - 100, 0.001));
    expect(s.hasCards, isFalse);
    expect(s.lines.every((l) => l.have == 0), isTrue);
    expect(s.spend, typicalMonthlySpend);
  });

  test('caps count, the card-wide one too', () {
    // 5% of 1,500 groceries is 75; the rule stops at 40.
    final one = _suggest([_entry('a', cap: 40)]).single;
    expect(one.annualGain, 480);
    expect(one.caps, [(on: 'Groceries', aed: 40.0)]);
    // 75 + 1% of the other 2,850 = 103.50; the whole card stops at 50.
    final all = _suggest([_entry('b', base: 0.01, totalCap: 50)]).single;
    expect(all.annualGain, 600);
    expect(all.caps.first, (on: null, aed: 50.0));
  });

  test('a minimum spend out of reach is not suggested', () {
    // The typical month is AED 4,350 in all.
    expect(_suggest([_entry('a', minSpend: 500000)]), isEmpty);
    final near = _suggest([_entry('b', minSpend: 400000)]).single;
    expect(near.minMonthlySpend, 4000);
    // Every category goes on it, as that is what reaches the minimum.
    expect(near.lines, hasLength(typicalMonthlySpend.length));
  });

  test('cards above the known salary are apart, unknown ones are not', () {
    final entries = [
      _entry('rich', groceries: 0.1, salary: 2000000),
      _entry('ok', salary: 500000),
      _entry('unknown'),
    ];
    final known = _suggest(entries, salary: 1000000);
    expect(known.map((s) => s.card.id), ['ok', 'unknown', 'rich']);
    expect(known.map((s) => s.overSalary), [false, false, true]);
    expect(known[1].minSalary, isNull);
    // Salary not known: nothing is called out of reach.
    expect(_suggest(entries).any((s) => s.overSalary), isFalse);
  });

  test('the gain is over the best card already held', () {
    final s = _suggest(
      [_entry('new')],
      owned: [_entry('old', groceries: 0.02)],
    ).single;
    expect(s.hasCards, isTrue);
    expect(s.lines.single.have, 30);
    expect(s.annualGain, (75 - 30) * 12);
  });

  test('a card closed to new customers is not suggested', () {
    expect(_suggest([_entry('a', status: 'closed_to_new')]), isEmpty);
  });

  test('only the bank\'s own https page is offered', () {
    String? page(String? source) => bankPageOf(_entry('a', source: source));
    expect(page('https://www.bank.example/card'), isNotNull);
    expect(page('https://kredit.ae/credit-cards/x'), isNull);
    expect(page('http://www.bank.example/card'), isNull);
    expect(page('notes'), isNull);
    expect(page(null), isNull);
  });

  test('a rate for one shop is not promised on a whole category', () {
    final entries = CardCatalog.fromJson(
      jsonDecode(File('assets/catalog/cards.json').readAsStringSync())
          as Map<String, Object?>,
    );
    // 35% at talabat only: other dining earns the card's 1.25%.
    final s = _suggest([entries.byId('adcb-talabat')!]).single;
    final dining = s.lines.firstWhere(
      (l) => l.category == SpendCategory.dining,
    );
    expect(dining.earns, closeTo(900 * 0.0125, 0.01));
    expect(s.shopRatesLeftOut, isTrue);
    expect(s.reason, isNot(contains('35%')));
  });

  test('every card in the bundled catalog adds up', () {
    final entries = CardCatalog.fromJson(
      jsonDecode(File('assets/catalog/cards.json').readAsStringSync())
          as Map<String, Object?>,
    ).cards;
    final out = suggestCards(
      catalog: [for (final e in entries) _card(e)],
      owned: const [],
      entries: entries,
      txs: const [],
      now: DateTime(2026, 12, 11),
      limit: 500,
    );
    expect(out.length, greaterThan(20));
    for (final s in out) {
      final month = s.lines.fold(0.0, (a, l) => a + l.gain);
      expect(
        s.annualGain,
        closeTo(month * 12 - s.card.annualFee, 0.01),
        reason: s.card.id,
      );
      for (final cap in s.caps.where((c) => c.on == null)) {
        expect(month, lessThanOrEqualTo(cap.aed + 0.01), reason: s.card.id);
      }
      expect(s.bankPage ?? 'https://x', isNot(contains('kredit')));
    }
  });
}
