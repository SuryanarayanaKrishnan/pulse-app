import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/cap_tracker.dart';
import 'package:pulse/core/engine/catalog.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/rewards.dart';
import 'package:pulse/core/engine/which_card.dart';

final _catalog = CardCatalog.fromJson(
  jsonDecode(File('assets/catalog/cards.json').readAsStringSync())
      as Map<String, Object?>,
);

const _today = CalDate(2026, 11, 20);

/// One owned card from the real bundled catalog with [spends] already on it.
({RankableCard card, CardCapStatus status}) own(
  String catalogId,
  List<Spend> spends, {
  String? id,
  int order = 0,
  List<String> sharedWith = const [],
}) {
  final c = _catalog.byId(catalogId)!;
  final spec = c.spec;
  final (a, b, basis) = resolveCycle(spec, _today, null);
  final cardId = id ?? catalogId;
  final title = '${c.issuer} ${c.name}';
  return (
    card: RankableCard(
      id: cardId,
      title: title,
      spec: spec,
      state: computeCycle(spec, spends),
      createdOrder: order,
    ),
    status: cardCapStatus(
      cardId: cardId,
      catalogId: catalogId,
      title: title,
      spec: spec,
      spends: spends,
      cycleStart: a,
      cycleEnd: b,
      basis: basis,
      sharedWith: sharedWith,
    ),
  );
}

CheckoutAdvice advise(
  List<({RankableCard card, CardCapStatus status})> cards, {
  String? category,
  String? merchant,
  int amountMinor = 0,
  PayChannel channel = PayChannel.wallet,
  List<ChainSpec> chains = const [],
}) => adviseCheckout(
  held: [for (final c in cards) c.card],
  statuses: [for (final c in cards) c.status],
  category: category,
  merchant: merchant,
  amountMinor: amountMinor,
  channel: channel,
  chains: chains,
);

const tabbySib = ChainSpec(
  spendCatalogId: 'tabby-card',
  repayCatalogId: 'sib-cashback',
  rule: 'Online and wallet spend',
  feeRate: 0.01,
  confidence: 'reported',
  confidenceLabel: 'Based on community reports, not confirmed by the bank',
);

void main() {
  group('merchant lookup', () {
    test('a typed merchant resolves to the ledger category', () {
      expect(resolveMerchant('Carrefour')?.category, 'groceries');
      expect(resolveMerchant('zzzz nothing here'), isNull);
    });

    test('search puts names that start with the text first', () {
      final r = searchMerchants('car');
      expect(r, isNotEmpty);
      expect(r.first.name.toLowerCase().startsWith('car'), isTrue);
    });

    test('income and card payments are never offered as a purchase', () {
      expect(resolveMerchant('SALARY'), isNull);
      expect(searchMerchants('salary'), isEmpty);
    });
  });

  group('direct cards and caps', () {
    test('SIB online earns 10% in a wallet, 1% base on a physical card', () {
      final sib = own('sib-cashback', const []);
      final wallet = advise([sib], category: 'shopping', amountMinor: 100000);
      expect(wallet.best!.valueMinor, 10000);
      expect(wallet.best!.ratePct, closeTo(10, 0.001));
      final card = advise(
        [sib],
        category: 'shopping',
        amountMinor: 100000,
        channel: PayChannel.card,
      );
      expect(card.best!.valueMinor, 1000);
      expect(card.best!.rule, 'Base');
    });

    test('remaining cap is read from the ledger and said in AED', () {
      // AED 2,500 already spent online = AED 250 of the AED 300 cap used.
      final sib = own('sib-cashback', [const Spend(250000, 'shopping')]);
      final a = advise([sib], category: 'dining', amountMinor: 10000);
      expect(a.best!.valueMinor, 1000);
      expect(a.best!.capLeftMinor, 4000); // AED 40 left after this AED 10.
      expect(a.best!.reason, contains('AED 40 of cap left'));
    });

    test('a purchase that uses the last of the cap says so', () {
      final sib = own('sib-cashback', [const Spend(290000, 'shopping')]);
      final a = advise([sib], category: 'shopping', amountMinor: 50000);
      expect(a.best!.valueMinor, 1000); // only AED 10 of the AED 50 is left.
      expect(a.best!.hitsCap, isTrue);
      expect(a.best!.capLeftMinor, 0);
      expect(a.best!.reason, contains('last of the monthly cap'));
    });

    test('a card at its cap loses to the next card', () {
      final sib = own('sib-cashback', [const Spend(400000, 'shopping')]);
      final other = own('mashreq-cashback', const [], order: 1);
      final a = advise([sib, other], category: 'shopping', amountMinor: 10000);
      expect(a.options.length, 2);
      final sibOpt = a.options.firstWhere((o) => o.cardId == 'sib-cashback');
      expect(sibOpt.capReached, isTrue);
      expect(sibOpt.valueMinor, 0);
      expect(sibOpt.reason, contains('cap reached'));
      expect(a.best!.cardId, isNot('sib-cashback'));
    });

    test('no amount means per AED 100 and says so', () {
      final sib = own('sib-cashback', const []);
      final a = advise([sib], category: 'shopping');
      expect(a.amountAssumed, isTrue);
      expect(a.amountMinor, 10000);
      expect(a.best!.valueMinor, 1000);
    });

    test('no cards, no advice', () {
      expect(advise(const [], category: 'shopping').best, isNull);
    });

    test('ties go to the older card', () {
      final a = own('sib-cashback', const [], id: 'a', order: 0);
      final b = own('sib-cashback', const [], id: 'b', order: 1);
      final r = advise([b, a], category: 'shopping', amountMinor: 10000);
      expect(r.best!.cardId, 'a');
    });
  });

  group('shared caps', () {
    test('a primary and supplementary card show as one, with its cap', () {
      final lead = own(
        'sib-cashback',
        [const Spend(250000, 'shopping')],
        id: 'a-primary',
        sharedWith: const ['a-primary', 'b-supp'],
      );
      final supp = own(
        'sib-cashback',
        [const Spend(250000, 'shopping')],
        id: 'b-supp',
        order: 1,
        sharedWith: const ['a-primary', 'b-supp'],
      );
      final a = advise([lead, supp], category: 'shopping', amountMinor: 10000);
      expect(a.options, hasLength(1));
      expect(a.best!.cardId, 'a-primary');
      expect(a.best!.sharedWith, ['SIB Cashback Credit Card']);
      expect(a.best!.reason, contains('one cap shared with your other SIB'));
    });
  });

  group('chains', () {
    test('Tabby repaid by SIB beats SIB direct on groceries', () {
      final sib = own('sib-cashback', const []);
      final tabby = own('tabby-card', const [], order: 1);
      final a = advise(
        [sib, tabby],
        category: 'groceries',
        amountMinor: 100000,
        chains: const [tabbySib],
      );
      // 10% of AED 1,000 = AED 100, less the 1% repayment fee (AED 10).
      expect(a.best!.cardId, 'tabby-card');
      expect(a.best!.isChain, isTrue);
      expect(a.best!.valueMinor, 9000);
      expect(a.best!.chain!.repayCardId, 'sib-cashback');
      expect(a.best!.chain!.repayAmountMinor, 100000);
      expect(a.best!.chain!.feeMinor, 1000);
      expect(a.best!.chain!.confidenceLabel, contains('community'));
      // SIB direct on groceries is the 0.5% rule.
      final direct = a.options.firstWhere((o) => o.cardId == 'sib-cashback');
      expect(direct.valueMinor, 500);
    });

    test('only what the cap still pays for is repaid, and fee follows', () {
      // AED 250 of the AED 300 cap used: AED 50 of reward = AED 500 of spend.
      final sib = own('sib-cashback', [const Spend(250000, 'shopping')]);
      final tabby = own('tabby-card', const [], order: 1);
      final a = advise(
        [sib, tabby],
        category: 'groceries',
        amountMinor: 100000,
        chains: const [tabbySib],
      );
      final chain = a.options.firstWhere((o) => o.isChain);
      expect(chain.chain!.repayAmountMinor, 50000);
      expect(chain.chain!.earnedMinor, 5000);
      expect(chain.chain!.feeMinor, 500);
      expect(chain.valueMinor, 4500);
      expect(chain.hitsCap, isTrue);
    });

    test('no chain once the repaying card is at its cap', () {
      final sib = own('sib-cashback', [const Spend(400000, 'shopping')]);
      final tabby = own('tabby-card', const [], order: 1);
      final a = advise(
        [sib, tabby],
        category: 'groceries',
        amountMinor: 100000,
        chains: const [tabbySib],
      );
      expect(a.options.where((o) => o.isChain), isEmpty);
    });

    test('no chain unless both cards are held', () {
      final tabby = own('tabby-card', const []);
      final onlyTabby = advise(
        [tabby],
        category: 'groceries',
        amountMinor: 100000,
        chains: const [tabbySib],
      );
      expect(onlyTabby.options.where((o) => o.isChain), isEmpty);
      final sib = own('sib-cashback', const []);
      final onlySib = advise(
        [sib],
        category: 'groceries',
        amountMinor: 100000,
        chains: const [tabbySib],
      );
      expect(onlySib.options.where((o) => o.isChain), isEmpty);
    });

    test('a rule the repaying card does not have yields no chain', () {
      final sib = own('sib-cashback', const []);
      final tabby = own('tabby-card', const [], order: 1);
      const wrong = ChainSpec(
        spendCatalogId: 'tabby-card',
        repayCatalogId: 'sib-cashback',
        rule: 'No such rule',
        feeRate: 0,
        confidence: 'reported',
        confidenceLabel: '',
      );
      final a = advise(
        [sib, tabby],
        category: 'groceries',
        amountMinor: 100000,
        chains: const [wrong],
      );
      expect(a.options.where((o) => o.isChain), isEmpty);
    });
  });

  group('chain data from the bundled combos', () {
    test('the Tabby to SIB combo carries a structured chain', () {
      final j = jsonDecode(
        File('assets/catalog/combos.json').readAsStringSync(),
      ) as Map<String, Object?>;
      final combo = (j['items']! as List)
          .cast<Map<String, Object?>>()
          .firstWhere((i) => i['id'] == 'reddit-tabby-sib-chain');
      final chains = [
        for (final c in (combo['chains']! as List))
          ChainSpec.fromJson(Map<String, Object?>.from(c as Map)),
      ];
      expect(chains, hasLength(1));
      expect(chains.single.spendCatalogId, 'tabby-card');
      expect(chains.single.repayCatalogId, 'sib-cashback');
      expect(chains.single.feeRate, 0.01);
      // The rule it names exists on the repaying card in the same catalog.
      final rules = _catalog
          .byId('sib-cashback')!
          .spec
          .rules
          .map((r) => r.name);
      expect(rules, contains(chains.single.rule));
    });
  });
}
