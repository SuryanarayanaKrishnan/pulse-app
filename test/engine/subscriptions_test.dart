import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/recurring.dart';
import 'package:pulse/core/engine/recurring_plan.dart' show RecChoice;
import 'package:pulse/core/engine/subscriptions.dart';

const today = CalDate(2026, 11, 20);

Charge c(CalDate d, int minor, String key) =>
    Charge(d, minor, key.toUpperCase(), key, 'entertainment');

List<Charge> monthly(String key, int n, int minor, {int lastMonth = 11}) => [
  for (var i = n - 1; i >= 0; i--)
    c(CalDate(2026, lastMonth - i, 15), minor, key),
];

SubRadar radarOf(List<Charge> ch) {
  final series = detect(ch, today);
  return buildRadar(
    series: series,
    candidates: detectCandidates(
      ch,
      today,
      seriesKeys: {for (final s in series) s.key.split('#').first},
    ),
    today: today,
  );
}

void main() {
  test('a trial price then the full price is a trial that ended', () {
    final ch = [
      c(const CalDate(2026, 10, 24), 100, 'netflix'),
      c(const CalDate(2026, 11, 14), 4500, 'netflix'),
    ];
    final r = radarOf(ch);
    final i = r.items.single;
    expect(i.flags, contains(SubFlag.trialEnded));
    expect(i.amountMinor, 4500);
    expect(i.nextOn, const CalDate(2026, 12, 14));
    expect(i.candidate!.trialMinor, 100);
    expect(r.attention, hasLength(1));
  });

  test('one charge at a known subscription is new, not a trial', () {
    final r = radarOf([c(const CalDate(2026, 11, 10), 2900, 'spotify')]);
    expect(r.items.single.flags, contains(SubFlag.newSub));
    expect(r.items.single.flags, isNot(contains(SubFlag.trialEnded)));
  });

  test('an unknown merchant with one charge is not a subscription', () {
    expect(
      radarOf([c(const CalDate(2026, 11, 10), 2900, 'corner shop')]).items,
      isEmpty,
    );
  });

  test('an old single charge is not new', () {
    expect(
      radarOf([c(const CalDate(2026, 8, 1), 2900, 'spotify')]).items,
      isEmpty,
    );
  });

  test('a price rise is flagged and the list puts it first', () {
    final ch = [
      ...monthly('spotify', 3, 2000, lastMonth: 9),
      c(const CalDate(2026, 10, 15), 2500, 'spotify'),
      c(const CalDate(2026, 11, 15), 2500, 'spotify'),
      ...monthly('netflix', 3, 1500),
    ];
    final r = radarOf(ch);
    expect(r.items.first.merchant, 'SPOTIFY');
    expect(r.items.first.flags, contains(SubFlag.priceRise));
    expect(r.items.last.flags, isNot(contains(SubFlag.priceRise)));
    expect(r.monthlyMinor, 2500 + 1500);
    expect(r.yearlyMinor, (2500 + 1500) * 12);
  });

  test(
    'a long unreviewed subscription is forgotten until the user decides',
    () {
      final ch = monthly('anghami', 6, 1500);
      final series = detect(ch, today);
      final r = buildRadar(series: series, candidates: const [], today: today);
      expect(r.items.single.flags, contains(SubFlag.forgotten));
      final kept = buildRadar(
        series: series,
        candidates: const [],
        today: today,
        choices: {series.single.key: RecChoice.confirmed},
      );
      expect(kept.items.single.flags, isNot(contains(SubFlag.forgotten)));
    },
  );

  test('hidden and stopped subscriptions leave the list', () {
    final ch = [
      ...monthly('anghami', 5, 1500),
      ...monthly('osn', 5, 4000, lastMonth: 6),
    ];
    final series = detect(ch, today);
    final r = buildRadar(
      series: series,
      candidates: const [],
      today: today,
      choices: {for (final s in series) s.key: RecChoice.ignored},
    );
    expect(r.items, isEmpty);
    expect(radarOf(ch).items.map((i) => i.merchant), ['ANGHAMI']);
  });

  test('a confirmed non-subscription merchant joins the list', () {
    final series = detect(monthly('acme club', 4, 3000), today);
    expect(
      buildRadar(series: series, candidates: const [], today: today).items,
      isEmpty,
    );
    final r = buildRadar(
      series: series,
      candidates: const [],
      today: today,
      choices: {series.single.key: RecChoice.confirmed},
    );
    expect(r.items, hasLength(1));
  });

  group('renewal reminders', () {
    final now = DateTime(2026, 11, 20, 8);

    test('monthly reminds three days ahead at 9:00 (#285)', () {
      final r = radarOf(monthly('anghami', 5, 1500)); // next 15 Dec
      final out = renewalReminders(r, today: today, now: now);
      expect(out, hasLength(1));
      expect(out.single.at, DateTime(2026, 12, 12, 9));
      expect(out.single.title, 'ANGHAMI renews in 3 days');
      expect(out.single.body, contains('AED 15'));
    });

    test('the heads-up names the card it will hit (#285)', () {
      final r = radarOf(monthly('anghami', 5, 1500));
      final out = renewalReminders(
        r,
        today: today,
        now: now,
        cardOf: (_) => 'Test Cashback ••4421',
      );
      expect(
        out.single.body,
        'AED 15 on Test Cashback ••4421. Cancel before then if you no longer use it.',
      );
    });

    test('a changed renewal amount is in the heads-up (#285)', () {
      final r = radarOf([
        c(const CalDate(2026, 10, 18), 2000, 'spotify'),
        c(const CalDate(2026, 11, 18), 2500, 'spotify'),
      ]);
      final i = r.items.single;
      expect(i.flags, contains(SubFlag.priceChange));
      expect(i.priceWasMinor, 2000);
      expect(i.needsLook, isTrue);
      final out = renewalReminders(r, today: today, now: now);
      expect(out.single.body, contains('Last time it was AED 20.'));
    });

    test('a same-price second charge is no price change', () {
      final r = radarOf([
        c(const CalDate(2026, 10, 18), 2000, 'spotify'),
        c(const CalDate(2026, 11, 18), 2010, 'spotify'),
      ]);
      expect(r.items.single.flags, isNot(contains(SubFlag.priceChange)));
    });

    test('headsUpDays: three by default, a week for yearly', () {
      expect(headsUpDays('monthly'), 3);
      expect(headsUpDays('quarterly'), 3);
      expect(headsUpDays('half_yearly'), 7);
      expect(headsUpDays('yearly'), 7);
      expect(headsUpDays('weekly'), isNull);
      expect(headsUpDays(customCadence(10)), isNull);
      expect(headsUpDays(customCadence(60)), 3);
      expect(headsUpDays(customCadence(365)), 7);
    });

    test('upcoming renewals: the next two weeks, soonest first', () {
      final r = radarOf([
        ...monthly('netflix', 4, 4500), // 15 Dec: 25 days out
        c(const CalDate(2026, 10, 29), 2900, 'spotify'), // 29 Nov
        c(const CalDate(2026, 10, 22), 1500, 'anghami'), // 22 Nov
      ]);
      expect(upcomingRenewals(r, today: today).map((i) => i.key), [
        'anghami',
        'spotify',
      ]);
    });

    test('the lead time passed but the renewal has not: remind on the day', () {
      final r = radarOf([c(const CalDate(2026, 10, 22), 2900, 'spotify')]);
      // next 22 Nov, lead would be 20 Nov 9:00; now is 10:00.
      final out = renewalReminders(
        r,
        today: today,
        now: DateTime(2026, 11, 20, 10),
      );
      expect(out.single.at, DateTime(2026, 11, 22, 9));
      expect(out.single.title, endsWith('today'));
    });

    test('yearly plans get a week, a price rise is mentioned', () {
      final ch = [
        c(const CalDate(2024, 12, 20), 10000, 'adobe'),
        c(const CalDate(2025, 12, 20), 10000, 'adobe'),
      ];
      final r = radarOf(ch);
      expect(r.items.single.cadence, 'yearly');
      final out = renewalReminders(r, today: today, now: now);
      expect(out.single.at, DateTime(2026, 12, 13, 9));
    });

    test('weekly plans and past renewals get none', () {
      final weekly = [
        for (var i = 0; i < 6; i++)
          c(const CalDate(2026, 10, 7).addDays(7 * i), 1000, 'gym'),
      ];
      expect(
        renewalReminders(radarOf(weekly), today: today, now: now),
        isEmpty,
      );
    });
  });

  group('overlap', () {
    test('two music services: each points at the other, both first', () {
      final r = radarOf([
        ...monthly('spotify', 4, 2199),
        ...monthly('anghami', 4, 1999),
        ...monthly('netflix', 4, 4500),
      ]);
      final spotify = r.items.firstWhere((i) => i.key == 'spotify');
      final anghami = r.items.firstWhere((i) => i.key == 'anghami');
      expect(spotify.flags, contains(SubFlag.overlap));
      expect(spotify.overlapWith, 'ANGHAMI');
      expect(anghami.overlapWith, 'SPOTIFY');
      expect(spotify.needsLook, isTrue);
      expect(
        r.attention.map((i) => i.key),
        containsAll(['spotify', 'anghami']),
      );
      // Video is not a group: Netflix next to them is fine.
      final netflix = r.items.firstWhere((i) => i.key == 'netflix');
      expect(netflix.flags, isNot(contains(SubFlag.overlap)));
    });

    test('two video services, or one of each group, are no overlap', () {
      final r = radarOf([
        ...monthly('netflix', 4, 4500),
        ...monthly('shahid', 4, 2900),
        ...monthly('spotify', 4, 2199),
        ...monthly('icloud', 4, 399),
      ]);
      expect(r.items.where((i) => i.flags.contains(SubFlag.overlap)), isEmpty);
    });

    test('confirmed both: their answer, left alone', () {
      final ch = [
        ...monthly('icloud', 4, 399),
        ...monthly('google one', 4, 899),
      ];
      final series = detect(ch, today);
      final flagged = buildRadar(
        series: series,
        candidates: const [],
        today: today,
      );
      expect(flagged.attention, hasLength(2));
      final calm = buildRadar(
        series: series,
        candidates: const [],
        today: today,
        choices: const {
          'icloud': RecChoice.confirmed,
          'google one': RecChoice.confirmed,
        },
      );
      expect(
        calm.items.where((i) => i.flags.contains(SubFlag.overlap)),
        isEmpty,
      );
    });

    test('two AI chat plans overlap; ChatGPT and OpenAI are one service', () {
      final r = radarOf([
        ...monthly('chatgpt', 4, 7400),
        ...monthly('anthropic', 4, 7400),
      ]);
      expect(r.attention, hasLength(2));
      final same = radarOf([
        ...monthly('chatgpt', 4, 7400),
        ...monthly('openai', 4, 1800),
      ]);
      expect(
        same.items.where((i) => i.flags.contains(SubFlag.overlap)),
        isEmpty,
      );
    });

    test('"Keep both" puts the overlap away', () {
      final ch = [
        ...monthly('spotify', 4, 2199),
        ...monthly('anghami', 4, 1999),
      ];
      final series = detect(ch, today);
      final calm = buildRadar(
        series: series,
        candidates: const [],
        today: today,
        dismissed: {overlapId('spotify', 'anghami')},
      );
      expect(
        calm.items.where((i) => i.flags.contains(SubFlag.overlap)),
        isEmpty,
      );
    });

    test('overlapGroupOf reads the merchant part of a series key', () {
      expect(overlapGroupOf('spotify#22'), 'music');
      expect(overlapGroupOf('talabat pro'), 'food delivery');
      expect(overlapGroupOf('netflix'), isNull);
      expect(overlapGroupOf('anthropic'), 'AI chat');
    });
  });
}
