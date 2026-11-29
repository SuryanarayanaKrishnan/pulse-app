import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/card_planner.dart';
import 'package:pulse/core/engine/catalog.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/dbr.dart';
import 'package:pulse/core/engine/next_best.dart' show LedgerSpend;
import 'package:pulse/core/engine/welcome_offers.dart';

WelcomeOffer offer(
  String id, {
  double? value,
  int? minSpend,
  int? window,
  String text = 'Bonus',
  String? until,
  int fee = 0,
  int? minSalary,
  Map<String, Object?> perks = const {},
  Map<String, Object?> extraOffer = const {},
  bool feePay = false,
}) {
  final o = <String, Object?>{
    'text': text,
    'value_aed_est': ?value,
    'min_spend_minor': ?minSpend,
    'window_days': ?window,
    'valid_until': ?until,
    'requires_fee_payment': feePay,
    'source_url': 'https://bank.example/$id',
    'verified_on': '2026-11-28',
    ...extraOffer,
  };
  final card = CatalogCard(
    id: id,
    issuer: 'Bank',
    name: id,
    network: 'visa',
    annualFeeMinor: fee,
    minSalaryMinor: minSalary,
    rewardStructure: const {'unit': 'cashback', 'base_rate': 0.01, 'rules': []},
    perks: {'welcome_offer': o, ...perks},
    verifiedOn: DateTime(2026, 11, 28),
    source: 'https://bank.example/$id',
  );
  return welcomeOffers([card], now: DateTime(2026, 11, 29)).single;
}

void main() {
  guardBundled();
  final now = DateTime(2026, 11, 29, 10);
  // AED 6,000 a month = AED 200 a day.
  const monthly = 600000;

  test('days to qualify come from minimum spend over daily spend', () {
    final p = planChurn(
      offers: [offer('a', value: 500, minSpend: 500000, window: 60)],
      monthlySpendMinor: monthly,
      now: now,
    );
    final s = p.steps.single;
    expect(s.daysToQualify, 25); // 5,000 / 200
    expect(s.spendDoneBy, DateTime(2026, 12, 24));
  });

  test('spend that cannot reach the minimum inside the window is skipped', () {
    final p = planChurn(
      offers: [offer('a', value: 500, minSpend: 1200000, window: 30)],
      monthlySpendMinor: monthly,
      now: now,
    );
    expect(p.steps, isEmpty);
    expect(p.skipped.single.blocker, ChurnBlocker.spendUnreachable);
  });

  test('the next card starts when the previous minimum spend is met', () {
    final p = planChurn(
      offers: [
        offer('big', value: 900, minSpend: 400000, window: 60),
        offer('small', value: 300, minSpend: 200000, window: 60),
      ],
      monthlySpendMinor: monthly,
      now: now,
    );
    expect(p.steps.map((s) => s.offer.card.id), ['big', 'small']);
    expect(p.steps[0].applyOn, DateTime(2026, 11, 29));
    expect(p.steps[1].applyOn, DateTime(2026, 12, 19)); // 20 days of spend
  });

  test(
    'an offer that ends before the spend is free is skipped, not dropped',
    () {
      final p = planChurn(
        offers: [
          offer('big', value: 900, minSpend: 600000, window: 60), // 30 days
          offer(
            'soon',
            value: 300,
            minSpend: 100000,
            window: 60,
            until: '2026-12-10',
          ),
        ],
        monthlySpendMinor: monthly,
        now: now,
      );
      expect(p.steps.map((s) => s.offer.card.id), ['big']);
      expect(p.skipped.single.blocker, ChurnBlocker.endsBeforeStart);
    },
  );

  test('first-year fee is netted off; waived first year costs nothing', () {
    final p = planChurn(
      offers: [
        offer('fee', value: 1000, minSpend: 100000, window: 60, fee: 31500),
        offer(
          'free',
          value: 800,
          minSpend: 100000,
          window: 60,
          fee: 31500,
          perks: {
            'fee_waiver': {'first_year_free': true},
          },
        ),
        offer(
          'mustpay',
          value: 700,
          minSpend: 100000,
          window: 60,
          fee: 31500,
          feePay: true,
          perks: {
            'fee_waiver': {'first_year_free': true},
          },
        ),
      ],
      monthlySpendMinor: monthly,
      now: now,
      maxSteps: 5,
    );
    final by = {for (final s in p.steps) s.offer.card.id: s};
    expect(by['fee']!.netValueAed, 685);
    expect(by['free']!.netValueAed, 800);
    expect(by['mustpay']!.netValueAed, 385);
    // Year two fee is flagged for the card whose first year was free.
    expect(by['free']!.feeAnniversary, isNotNull);
    expect(by['fee']!.feeAnniversary, isNull);
    // Best net value first.
    expect(p.steps.first.offer.card.id, 'free');
  });

  test('bonus date needs both the window and the stated credit delay', () {
    final p = planChurn(
      offers: [
        offer(
          'a',
          value: 365,
          minSpend: 500000,
          window: 45,
          text: 'AED 365 for AED 5,000 spend; credited within 90 days of issue',
        ),
        offer('b', value: 100, minSpend: 100000, window: 45),
      ],
      monthlySpendMinor: monthly,
      now: now,
    );
    final a = p.steps.firstWhere((s) => s.offer.card.id == 'a');
    expect(a.bonusLandsBy, DateTime(2027, 4, 13)); // 29 Nov + 45 + 90
    final b = p.steps.firstWhere((s) => s.offer.card.id == 'b');
    expect(b.bonusLandsBy, isNull);
    expect(
      b.caveats,
      contains('The bank does not publish when the bonus is credited.'),
    );
  });

  test('no cancel date without a sourced hold rule; never guessed', () {
    final p = planChurn(
      offers: [offer('a', value: 100, minSpend: 100000, window: 30)],
      monthlySpendMinor: monthly,
      now: now,
    );
    final c = p.steps.single.cancel;
    expect(c.earliest, isNull);
    expect(c.sourced, isFalse);
    expect(c.text, contains('does not publish'));
  });

  test('a sourced hold rule gives the earliest safe cancel date', () {
    final p = planChurn(
      offers: [
        offer(
          'a',
          value: 100,
          minSpend: 100000,
          window: 30,
          text: 'Bonus credited within 30 days',
          extraOffer: {
            'cancel_rule': {
              'min_hold_days': 180,
              'source_url': 'https://bank.example/terms',
              'text': 'Keep the card 180 days after the bonus.',
            },
          },
        ),
      ],
      monthlySpendMinor: monthly,
      now: now,
    );
    final c = p.steps.single.cancel;
    expect(c.sourced, isTrue);
    expect(c.earliest, DateTime(2027, 7, 27)); // 29 Nov + 60 + 180
    expect(c.sourceUrl, 'https://bank.example/terms');
  });

  test('a hold rule without a source url is ignored', () {
    final p = planChurn(
      offers: [
        offer(
          'a',
          value: 100,
          minSpend: 100000,
          window: 30,
          extraOffer: {
            'cancel_rule': {'min_hold_days': 180},
          },
        ),
      ],
      monthlySpendMinor: monthly,
      now: now,
    );
    expect(p.steps.single.cancel.sourced, isFalse);
  });

  test(
    'salary below the card minimum blocks it; unknown salary only warns',
    () {
      final offers = [
        offer(
          'hi',
          value: 900,
          minSpend: 100000,
          window: 30,
          minSalary: 1500000,
        ),
      ];
      final blocked = planChurn(
        offers: offers,
        monthlySpendMinor: monthly,
        now: now,
        salaryMinor: 1000000,
      );
      expect(blocked.skipped.single.blocker, ChurnBlocker.salaryTooLow);
      final unknown = planChurn(
        offers: offers,
        monthlySpendMinor: monthly,
        now: now,
      );
      expect(unknown.steps, hasLength(1));
      expect(unknown.steps.single.caveats.join(), contains('add yours'));
    },
  );

  test('a full DBR blocks every new card', () {
    final dbr = computeDbr(
      cards: const [DbrCard(name: 'x', limitMinor: 20000000)],
      salaryMinor: 1000000,
    );
    expect(dbr.headroomMinor! <= 0, isTrue);
    final p = planChurn(
      offers: [offer('a', value: 100, minSpend: 100000, window: 30)],
      monthlySpendMinor: monthly,
      now: now,
      dbr: dbr,
    );
    expect(p.steps, isEmpty);
    expect(p.skipped.single.blocker, ChurnBlocker.dbrFull);
  });

  test('no spend history: offers with a minimum spend are skipped', () {
    final p = planChurn(
      offers: [offer('a', value: 100, minSpend: 100000, window: 30)],
      monthlySpendMinor: 0,
      now: now,
    );
    expect(p.steps, isEmpty);
    expect(p.skipped.single.blocker, ChurnBlocker.spendUnreachable);
  });

  test('credit delay is read only from the credited-within wording', () {
    expect(creditDelayDays('credited within 90 days of issue'), 90);
    expect(creditDelayDays('Spend AED 5,000 within 45 days'), isNull);
  });

  test('total net value sums the steps', () {
    final p = planChurn(
      offers: [
        offer('a', value: 500, minSpend: 100000, window: 30),
        offer('b', value: 300, minSpend: 100000, window: 30),
      ],
      monthlySpendMinor: monthly,
      now: now,
    );
    expect(p.totalNetValueAed, 800);
  });

  test(
    'bank notes need a quote and an https source, else they are dropped',
    () {
      final o = offer(
        'n',
        value: 100,
        minSpend: 100000,
        window: 30,
        extraOffer: {
          'cancel_notes': [
            {
              'text': 'Closing within 6 months blocks re-applying',
              'quote': 'not applicable for customers who have closed',
              'source_url': 'https://bank.example/terms',
            },
            {
              'text': 'no quote',
              'quote': '',
              'source_url': 'https://b.example',
            },
            {
              'text': 'http only',
              'quote': 'q',
              'source_url': 'http://b.example',
            },
          ],
        },
      );
      final notes = bankNotes(o);
      expect(notes, hasLength(1));
      expect(notes.single.sourceUrl, 'https://bank.example/terms');
      final p = planChurn(
        offers: [o],
        monthlySpendMinor: 600000,
        now: DateTime(2026, 11, 29),
      );
      expect(p.steps.single.notes, hasLength(1));
    },
  );

  group('usualMonthlySpendMinor', () {
    LedgerSpend sp(int y, int m, int minor) =>
        LedgerSpend(CalDate(y, m, 10), minor, 'other');

    test('median of full months, ignoring the partial first month', () {
      final v = usualMonthlySpendMinor([
        sp(2026, 8, 999999), // first month: partial, ignored
        sp(2026, 9, 400000),
        sp(2026, 10, 600000),
        sp(2026, 11, 500000),
        sp(2026, 12, 111), // current month: ignored
      ], CalDate(2026, 12, 5));
      expect(v, 500000);
    });

    test('fewer than two full months gives null, not a guess', () {
      expect(
        usualMonthlySpendMinor([
          sp(2026, 10, 100),
          sp(2026, 11, 100),
        ], CalDate(2026, 12, 5)),
        isNull,
      );
      expect(usualMonthlySpendMinor([], CalDate(2026, 12, 5)), isNull);
    });
  });
}

void guardBundled() {
  test('every bundled cancel_rule has a day count and an official source', () {
    final raw = jsonDecode(
      File('assets/catalog/cards.json').readAsStringSync(),
    ) as Map<String, Object?>;
    for (final c in (raw['cards']! as List).cast<Map<String, Object?>>()) {
      final perks = (c['perks'] as Map?) ?? const {};
      final offer = perks['welcome_offer'];
      final rule = offer is Map ? offer['cancel_rule'] : null;
      if (rule == null) continue;
      final r = rule as Map;
      expect(r['min_hold_days'], isA<int>(), reason: '${c['id']}');
      expect(
        (r['source_url'] as String?)?.startsWith('https://'),
        isTrue,
        reason: '${c['id']} needs an official source',
      );
    }
  });
}
