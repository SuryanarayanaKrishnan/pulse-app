import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/benefits_wallet.dart';
import 'package:pulse/core/engine/catalog.dart';

CatalogCard card(Map<String, Object?> perks, {DateTime? checked}) =>
    CatalogCard(
      id: 'bank-travel',
      issuer: 'Bank',
      name: 'Travel',
      network: 'visa',
      annualFeeMinor: 0,
      minSalaryMinor: null,
      rewardStructure: const {
        'unit': 'cashback',
        'base_rate': 0.01,
        'rules': [],
      },
      perks: perks,
      verifiedOn: checked ?? DateTime(2026, 12, 1),
      source: 'https://bank.example/card',
    );

void main() {
  final now = DateTime(2026, 12, 13, 12);

  test('catalog benefits map parses lounge/cinema with counts', () {
    final items = catalogBenefits(
      card({
        'benefits': {
          'lounge': {'text': '4 visits/yr; guests USD 32', 'count_per_year': 4},
          'cinema': {'text': '2 BOGO a month', 'count_per_month': 2},
          'insurance': {'text': 'Travel cover'},
        },
        'deals': [
          {'name': 'Streaming', 'conditions': 'up to AED 50/month'},
        ],
        'welcome_offer': {
          'text': 'AED 400 for AED 5,000 in 45 days',
          'min_spend_minor': 500000,
          'value_aed_est': 400,
        },
      }),
      welcomeSpendSoFarMinor: 420000,
    );
    expect(items.length, 5);
    final lounge = items.firstWhere((b) => b.kind == BenefitKind.lounge);
    expect(lounge.countTotal, 4);
    expect(lounge.countPeriod, 'year');
    expect(lounge.countLeft, isNull, reason: 'used not tracked: no claim');
    expect(lounge.state(now), BenefitState.ready);
    final welcome = items.firstWhere((b) => b.kind == BenefitKind.welcome);
    expect(welcome.state(now), BenefitState.close);
    expect(welcome.spendLeftMinor, 80000);
  });

  test('legacy benefits list still parses', () {
    final items = catalogBenefits(
      card({
        'benefits': [
          {'name': 'Airport lounge', 'value_aed_year': 600},
        ],
      }),
    );
    expect(items.single.valueMinor, 60000);
  });

  test('bundled catalog: most cards carry benefits, lounge leads', () {
    final catalog = CardCatalog.fromJson(
      jsonDecode(File('assets/catalog/cards.json').readAsStringSync())
          as Map<String, Object?>,
    );
    var withBenefits = 0, lounge = 0;
    for (final c in catalog.cards) {
      final items = catalogBenefits(c);
      if (items.isNotEmpty) withBenefits++;
      lounge += items.where((b) => b.kind == BenefitKind.lounge).length;
    }
    expect(catalog.cards.length, greaterThan(150));
    expect(withBenefits, greaterThan(120));
    expect(lounge, greaterThan(100));
  });

  test('wallet shelves: ready, close, lounge, vouchers; expired sinks', () {
    BenefitItem b(
      String id,
      BenefitKind kind, {
      DateTime? expires,
      int? target,
      int? soFar,
      int? total,
      int? used,
    }) => BenefitItem(
      id: id,
      cardKey: 'k',
      cardLabel: 'Bank Travel',
      kind: kind,
      title: id,
      detail: 'x',
      source: BenefitSource.user,
      expiresOn: expires,
      spendTargetMinor: target,
      spendSoFarMinor: soFar,
      countTotal: total,
      countUsed: used,
    );
    final wallet = benefitsWallet([
      b('lounge', BenefitKind.lounge, total: 4, used: 3),
      b('voucher-soon', BenefitKind.voucher, expires: DateTime(2026, 12, 20)),
      b('voucher-old', BenefitKind.voucher, expires: DateTime(2026, 12, 1)),
      b('welcome', BenefitKind.welcome, target: 500000, soFar: 450000),
      b('used-up', BenefitKind.cinema, total: 2, used: 2),
    ], now: now);
    expect(
      wallet.ready.map((x) => x.id),
      containsAll(['lounge', 'voucher-soon']),
    );
    expect(wallet.close.single.id, 'welcome');
    expect(wallet.lounge.single.countLeft, 1);
    expect(wallet.vouchers.single.id, 'voucher-soon');
    expect(wallet.byCard['Bank Travel']!.last.id, 'voucher-old');
  });

  test('user edit overrides catalog, hide removes, json round-trips', () {
    final catalog = catalogBenefits(
      card({
        'benefits': {
          'lounge': {'text': '4 visits/yr', 'count_per_year': 4},
          'golf': {'text': '2 rounds a month'},
        },
      }),
    );
    final edited = BenefitItem.fromJson({
      ...catalog.first.toJson(),
      'detail': '6 visits/yr on my variant',
      'count_used': 2,
    })!;
    final hidden = BenefitItem.fromJson({
      ...catalog.last.toJson(),
      'hidden': true,
    })!;
    final merged = mergeBenefits(catalog, [edited, hidden]);
    expect(merged.single.detail, '6 visits/yr on my variant');
    expect(merged.single.countLeft, 2);
    final voucher = BenefitItem.fromJson({
      'id': 'user-1',
      'card_label': 'Bank Travel',
      'kind': 'voucher',
      'title': 'AED 100 dining',
      'code': 'SYNTHETIC',
      'expires_on': '2026-12-20',
    })!;
    expect(voucher.daysLeft(now), 7);
    expect(benefitReminderTimes(voucher, now).length, 1);
    expect(
      benefitAnswer([voucher], kind: BenefitKind.voucher, now: now),
      contains('7 days left'),
    );
  });

  test('stale catalog entries are flagged, fresh ones are not', () {
    final fresh = catalogBenefits(
      card({
        'benefits': {
          'lounge': {'text': 'x'},
        },
      }),
    ).single;
    expect(fresh.isStale(now), isFalse);
    final stale = catalogBenefits(
      card({
        'benefits': {
          'lounge': {'text': 'x'},
        },
      }, checked: DateTime(2026, 9, 1)),
    ).single;
    expect(stale.isStale(now), isTrue);
  });
}
