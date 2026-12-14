import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/ai/ai_memory.dart';
import 'package:pulse/core/ai/assistant_quick.dart'
    show benefitKindFor, benefitsCard, quickAnswer;
import 'package:pulse/core/ai/assistant_tools.dart';
import 'package:pulse/core/ai/sms_fallback.dart';
import 'package:pulse/core/engine/benefits_wallet.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/data/mock_repository.dart';

import 'assistant_test.dart' show FakeServices;

/// #393 remainder: Ask home advertised "Do I have any lounge visits
/// left?" but no route answered it, and expiring benefits were buried
/// in a ready list. Synthetic items only.
void main() {
  final now = DateTime(2026, 12, 13, 10);

  BenefitItem item(
    String id,
    BenefitKind kind, {
    String title = 'Benefit',
    String card = 'Example Bank Travel',
    DateTime? expires,
    int? total,
    int? used,
    String? period,
    int? valueMinor,
    int? target,
    int? soFar,
  }) => BenefitItem(
    id: id,
    cardKey: 'k',
    cardLabel: card,
    kind: kind,
    title: title,
    detail: 'synthetic',
    source: BenefitSource.user,
    expiresOn: expires,
    countTotal: total,
    countUsed: used,
    countPeriod: period,
    valueMinor: valueMinor,
    spendTargetMinor: target,
    spendSoFarMinor: soFar,
  );

  final items = [
    item(
      'lounge',
      BenefitKind.lounge,
      title: 'Airport lounge',
      total: 4,
      used: 3,
      period: 'year',
    ),
    item(
      'lounge-untracked',
      BenefitKind.lounge,
      title: 'Airport lounge',
      card: 'Sample Bank Cashback',
      total: 8,
      period: 'year',
    ),
    item(
      'voucher',
      BenefitKind.voucher,
      title: 'AED 100 dining voucher',
      expires: DateTime(2026, 12, 18),
      valueMinor: 10000,
    ),
    item(
      'voucher-old',
      BenefitKind.voucher,
      title: 'Expired voucher',
      expires: DateTime(2026, 12, 1),
      valueMinor: 5000,
    ),
    item(
      'welcome',
      BenefitKind.welcome,
      title: 'Welcome offer',
      target: 500000,
      soFar: 450000,
      expires: DateTime(2027, 2, 1),
    ),
  ];

  AssistantEnv env() => AssistantEnv(
    repo: MockPulseRepository(latency: Duration.zero),
    learned: LearnedTemplateStore(MemoryKvStore()),
    registry: ParserRegistry(fallback: GenericParser()),
    navigate: (_) {},
    services: FakeServices(benefitItems: items),
    memory: AiMemory(MemoryKvStore()),
  );

  test('kind words route; spend categories do not', () {
    expect(
      benefitKindFor('do i have any lounge visits left'),
      BenefitKind.lounge,
    );
    expect(benefitKindFor('any vouchers expiring'), BenefitKind.voucher);
    expect(benefitKindFor('what perks do my cards give'), BenefitKind.other);
    expect(
      benefitKindFor('how much cashback cap is left'),
      BenefitKind.cashback,
    );
    // Best-card questions stay best-card questions.
    expect(benefitKindFor('which card should i use for dining'), isNull);
    expect(benefitKindFor('how much cashback did i earn'), isNull);
  });

  test('Ask lounge: tracked left and untracked allowance, honestly', () async {
    final turn = await quickAnswer(
      'Do I have any lounge visits left?',
      env(),
      now: now,
    );
    expect(turn, isNotNull);
    expect(turn!.say, contains('1 of 4 left'));
    expect(turn.say, contains('8 per year (used not tracked yet)'));
    expect(turn.card, isNotNull);
    expect(turn.card!.showTotal, isFalse);
    expect(
      turn.card!.rows.map((r) => r.trailingLabel),
      containsAll(['1 left', '8 per year']),
    );
  });

  test('Ask expiring: use-it-or-lose-it first, expired never shown', () async {
    final turn = await quickAnswer('Any vouchers expiring?', env(), now: now);
    expect(turn!.say, startsWith('Use it or lose it:'));
    expect(turn.say, contains('5 days left'));
    expect(turn.say, isNot(contains('Expired voucher')));
    expect(turn.card!.headline, contains('at least AED 100 at risk'));
    expect(turn.card!.rows.single.trailingUrgent, isTrue);
    // Follow-ups must route by rules too.
    for (final f in turn.card!.followUps) {
      expect(await quickAnswer(f, env(), now: now), isNotNull, reason: f);
    }
  });

  test('Ask all benefits: soonest expiry leads the card', () async {
    final turn = await quickAnswer(
      'What benefits do my cards give?',
      env(),
      now: now,
    );
    expect(turn!.card!.rows.first.name, 'AED 100 dining voucher');
    expect(turn.card!.rows.first.trailingLabel, 'expires in 5d');
  });

  test('changes are not answered as questions', () async {
    expect(
      await quickAnswer('hide my lounge benefit', env(), now: now),
      isNull,
    );
    expect(await quickAnswer('add a voucher', env(), now: now), isNull);
  });

  test('empty benefits: plain sentence, no empty card', () {
    expect(benefitsCard(const [], now: now), isNull);
    expect(
      benefitAnswer(const [], kind: BenefitKind.lounge, now: now),
      contains('No airport lounge benefit on file'),
    );
    expect(
      benefitAnswer(items, expiringOnly: true, now: DateTime(2027, 6, 1)),
      contains('Nothing is expiring'),
    );
  });

  test('wallet expiring shelf: 30d window, soonest first, value floor', () {
    final wallet = benefitsWallet(items, now: now);
    expect(wallet.expiringSoon.map((b) => b.id), ['voucher']);
    expect(wallet.valueAtRiskMinor, 10000);
    // Ready semantics unchanged; the section dedupes for display.
    expect(wallet.ready.map((b) => b.id), contains('voucher'));
  });
}
