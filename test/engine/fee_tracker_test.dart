import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/fee_tracker.dart';

void main() {
  inferenceTests();
  const today = CalDate(2026, 11, 29);
  FeeRule rule({int? spend = 1000000, bool confirmed = true}) =>
      FeeRule(feeMinor: 19900, spendMinor: spend, confirmed: confirmed);

  group('parseFeeRule', () {
    test('null without a fee', () {
      expect(parseFeeRule(annualFeeMinor: 0, perks: {}), isNull);
    });
    test('a waiver is confirmed only by its own source, quote and date', () {
      final base = {
        'spend_minor': 1000000,
        'first_year_free': true,
        'text': ' AED 10,000 in a year ',
      };
      final plain = parseFeeRule(
        annualFeeMinor: 19900,
        perks: {'fee_waiver': base},
      )!;
      expect(plain.spendMinor, 1000000);
      expect(plain.firstYearFree, isTrue);
      expect(plain.text, 'AED 10,000 in a year');
      expect(plain.confirmed, isFalse);
      FeeRule sourced(Map<String, Object?> extra) => parseFeeRule(
        annualFeeMinor: 19900,
        perks: {
          'fee_waiver': {...base, ...extra},
        },
      )!;
      const full = {
        'source_url': 'https://bank.ae/p',
        'quote': ' waived at AED 10,000 ',
        'verified_on': '2026-11-29',
      };
      final ok = sourced(full);
      expect(ok.confirmed, isTrue);
      expect(ok.quote, 'waived at AED 10,000');
      expect(ok.sourceUrl, 'https://bank.ae/p');
      expect(ok.verifiedOn, '2026-11-29');
      for (final broken in [
        {...full, 'quote': ''},
        {...full, 'verified_on': null},
        {...full, 'source_url': 'http://bank.ae/p'},
      ]) {
        expect(sourced(broken).confirmed, isFalse, reason: '$broken');
      }
    });
    test(
      'falls back to the reward-spec threshold; null spend is no waiver',
      () {
        expect(
          parseFeeRule(
            annualFeeMinor: 100,
            perks: {},
            specWaiverSpendMinor: 500,
          )!.spendMinor,
          500,
        );
        expect(
          parseFeeRule(
            annualFeeMinor: 100,
            perks: {
              'fee_waiver': {'spend_minor': null, 'text': 'First year free'},
            },
          )!.hasSpendWaiver,
          isFalse,
        );
      },
    );
  });

  group('nextFeeDate', () {
    test('rolls an old anchor to its next anniversary', () {
      expect(
        nextFeeDate(const CalDate(2024, 3, 5), today),
        const CalDate(2027, 3, 5),
      );
      expect(
        nextFeeDate(const CalDate(2024, 12, 5), today),
        const CalDate(2026, 12, 5),
      );
      expect(nextFeeDate(today, today), today);
      expect(
        nextFeeDate(const CalDate(2027, 6, 1), today),
        const CalDate(2027, 6, 1),
      );
    });
    test('29 Feb falls on 28 Feb in common years', () {
      expect(
        nextFeeDate(const CalDate(2024, 2, 29), const CalDate(2026, 3, 1)),
        const CalDate(2027, 2, 28),
      );
    });
  });

  group('feeOutlook', () {
    test('counts spend from a year before the fee date', () {
      final o = feeOutlook(
        rule: rule(),
        today: today,
        feeDate: const CalDate(2026, 12, 20),
        spends: const [
          FeeSpendItem(CalDate(2025, 12, 19), 999999), // last fee year
          FeeSpendItem(CalDate(2025, 12, 20), 200000),
          FeeSpendItem(CalDate(2026, 6, 1), 300000),
        ],
      );
      expect(o.periodStart, const CalDate(2025, 12, 20));
      expect(o.spentMinor, 500000);
      expect(o.remainingMinor, 500000);
      expect(o.daysToFee, 21);
      expect(o.state, FeeState.needsSpend);
      expect(o.perDayMinor, 23810); // 500000 / 21 rounded up
      expect(o.onPace, isFalse);
      expect(o.fraction, 0.5);
    });
    test('on pace when the run rate reaches the threshold', () {
      final o = feeOutlook(
        rule: rule(spend: 1000000),
        today: today,
        feeDate: const CalDate(2026, 12, 29),
        spends: const [FeeSpendItem(CalDate(2026, 5, 1), 960000)],
      );
      expect(o.remainingMinor, 40000);
      expect(o.onPace, isTrue);
    });
    test('waived once spend reaches the threshold', () {
      final o = feeOutlook(
        rule: rule(),
        today: today,
        feeDate: const CalDate(2026, 12, 20),
        spends: const [FeeSpendItem(CalDate(2026, 2, 1), 1000000)],
      );
      expect(o.state, FeeState.waived);
      expect(o.remainingMinor, 0);
      expect(feeNudge(cardKey: 'a', cardTitle: 'Card', o: o), isNull);
    });
    test('no fee date: trailing twelve months, no countdown', () {
      final o = feeOutlook(
        rule: rule(),
        today: today,
        spends: const [
          FeeSpendItem(CalDate(2025, 11, 29), 100), // 365 days ago: out
          FeeSpendItem(CalDate(2025, 11, 30), 250000),
        ],
      );
      expect(o.spentMinor, 250000);
      expect(o.feeDate, isNull);
      expect(o.daysToFee, isNull);
      expect(feeNudge(cardKey: 'a', cardTitle: 'Card', o: o), isNull);
    });
    test('no spend waiver on file', () {
      final o = feeOutlook(
        rule: rule(spend: null),
        today: today,
        feeDate: const CalDate(2026, 12, 5),
        spends: const [],
      );
      expect(o.state, FeeState.noSpendWaiver);
      expect(o.fraction, 0);
    });
  });

  group('feeNudge', () {
    FeeOutlook outlook(int days, {FeeRule? r, int spent = 400000}) =>
        feeOutlook(
          rule: r ?? rule(),
          today: today,
          feeDate: today.addDays(days),
          spends: [FeeSpendItem(today, spent)],
        );

    test('silent more than 60 days out, after the date, or without a date', () {
      expect(feeNudge(cardKey: 'a', cardTitle: 'C', o: outlook(61)), isNull);
    });
    test('picks the tightest stage reached', () {
      for (final (days, stage) in [
        (60, 60),
        (45, 60),
        (30, 30),
        (14, 14),
        (8, 14),
        (7, 7),
        (3, 7),
        (2, 2),
        (0, 2),
      ]) {
        final n = feeNudge(cardKey: 'a', cardTitle: 'C', o: outlook(days))!;
        expect(n.stage, stage, reason: '$days days');
        expect(n.key, 'fee.a.${today.addDays(days).toIso()}.$stage');
      }
    });
    test(
      'spend nudge names the amount and the date; fallback only near the end',
      () {
        final far = feeNudge(
          cardKey: 'a',
          cardTitle: 'SIB Cashback',
          o: outlook(30),
        )!;
        expect(far.title, 'SIB Cashback fee in 30 days');
        expect(
          far.body,
          contains('AED 6,000 more spend by 29 Dec waives the AED 199 fee.'),
        );
        expect(far.body, contains('AED 200 a day'));
        expect(far.body, isNot(contains('close the card')));
        final near = feeNudge(
          cardKey: 'a',
          cardTitle: 'SIB Cashback',
          o: outlook(7),
        )!;
        expect(
          near.body,
          contains('ask the bank to waive it or close the card before 6 Dec'),
        );
      },
    );
    test('no-waiver nudge says to ask the bank or close the card', () {
      final n = feeNudge(
        cardKey: 'a',
        cardTitle: 'C',
        o: outlook(14, r: rule(spend: null)),
      )!;
      expect(n.body, contains('no spend waiver'));
      expect(n.body, contains('close the card'));
    });
    test('unconfirmed rules are flagged', () {
      final n = feeNudge(
        cardKey: 'a',
        cardTitle: 'C',
        o: outlook(14, r: rule(confirmed: false)),
      )!;
      expect(n.body, contains('could not confirm'));
    });
    test('today and singular day', () {
      expect(
        feeNudge(cardKey: 'a', cardTitle: 'C', o: outlook(0))!.title,
        'C fee posts today',
      );
      expect(
        feeNudge(cardKey: 'a', cardTitle: 'C', o: outlook(1))!.title,
        'C fee in 1 day',
      );
    });
  });

  test('feeAed groups thousands', () {
    expect(feeAed(19900), 'AED 199');
    expect(feeAed(1234500), 'AED 12,345');
    expect(feeAed(100000000), 'AED 1,000,000');
  });
}

void inferenceTests() {
  const today = CalDate(2026, 11, 29);
  const rule = FeeRule(feeMinor: 19900, confirmed: true);
  FeeEvidence ev(String text, int amount, CalDate d) =>
      FeeEvidence(d, amount, text);

  group('inferFeeDate', () {
    test('a past annual-fee charge wins, latest first', () {
      final g = inferFeeDate(
        rule: rule,
        today: today,
        charges: [
          ev('ANNUAL FEE', 19900, const CalDate(2025, 3, 12)),
          ev('Annual card fee', 20895, const CalDate(2026, 3, 14)),
        ],
        firstSeen: const CalDate(2024, 1, 1),
      )!;
      expect(g.kind, FeeGuessKind.charge);
      expect(g.date, const CalDate(2026, 3, 14));
      expect(g.amountMinor, 20895);
    });
    test('wording or amount alone is not enough; other fees are skipped', () {
      for (final e in [
        ev('Annual fee', 5000, const CalDate(2026, 3, 1)), // wrong amount
        ev('Late payment fee', 19900, const CalDate(2026, 3, 1)),
        ev('SMS statement fee', 19900, const CalDate(2026, 3, 1)),
        ev('Joining fee', 19900, const CalDate(2026, 3, 1)),
        ev('Netflix', 19900, const CalDate(2026, 3, 1)),
      ]) {
        expect(
          inferFeeDate(rule: rule, today: today, charges: [e]),
          isNull,
          reason: e.text,
        );
      }
    });
    test('first transaction only counts when old enough', () {
      expect(
        inferFeeDate(
          rule: rule,
          today: today,
          charges: const [],
          firstSeen: const CalDate(2026, 10, 15),
        ),
        isNull,
      );
      final g = inferFeeDate(
        rule: rule,
        today: today,
        charges: const [],
        firstSeen: const CalDate(2025, 6, 9),
      )!;
      expect(g.kind, FeeGuessKind.firstSeen);
      expect(g.date, const CalDate(2025, 6, 9));
    });
    test('nothing to go on', () {
      expect(inferFeeDate(rule: rule, today: today, charges: const []), isNull);
    });
  });
}
