import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/receipts/mail_renewals.dart';
import 'package:pulse/core/engine/recurring.dart';
import 'package:pulse/core/engine/recurring_plan.dart' show RecChoice;
import 'package:pulse/core/engine/sub_watch.dart';
import 'package:pulse/core/engine/subscriptions.dart';

// Synthetic subscriptions only (#285).
const today = CalDate(2026, 11, 20);

CardCharge cc(CalDate d, int minor, String key, String card) =>
    CardCharge(d, minor, key.toUpperCase(), key, card);

List<CardCharge> monthlyOn(
  String key,
  String card,
  int minor, {
  required int day,
  int months = 3,
}) => [
  for (var i = months - 1; i >= 0; i--)
    cc(CalDate(2026, 11 - i, day), minor, key, card),
];

Charge asCharge(CardCharge c) =>
    Charge(c.postedOn, c.amountMinor, c.merchant, c.key, 'entertainment');

List<SubWatch> watchOf(
  List<CardCharge> ch, {
  Set<String> dismissed = const {},
  Map<String, RecChoice> choices = const {},
}) {
  final charges = ch.map(asCharge).toList();
  final series = detect(charges, today);
  final radar = buildRadar(
    series: series,
    candidates: detectCandidates(
      charges,
      today,
      seriesKeys: {for (final s in series) s.key.split('#').first},
    ),
    today: today,
    choices: choices,
    dismissed: dismissed,
  );
  return subWatches(
    radar: radar,
    charges: ch,
    today: today,
    dismissed: dismissed,
  );
}

void main() {
  group('same service on two cards', () {
    test('Netflix on two cards, month after month: one card', () {
      final w = watchOf([
        ...monthlyOn('netflix', 'card-a', 5500, day: 3),
        ...monthlyOn('netflix', 'card-b', 4000, day: 18),
      ]);
      final two = w.where((x) => x.kind == WatchKind.twoCards).toList();
      expect(two, hasLength(1));
      expect(two.single.title, 'You pay for NETFLIX on two cards');
      expect(two.single.cardIds, ['card-a', 'card-b']);
      expect(two.single.yearlyMinor, (5500 + 4000) * 12);
      // The tier split is the same finding, said once.
      expect(w.where((x) => x.kind == WatchKind.twoPlans), isEmpty);
    });

    test('moving to a new card is not two subscriptions', () {
      final w = watchOf([
        cc(const CalDate(2026, 9, 3), 5500, 'netflix', 'old-card'),
        cc(const CalDate(2026, 10, 3), 5500, 'netflix', 'old-card'),
        cc(const CalDate(2026, 11, 3), 5500, 'netflix', 'new-card'),
      ]);
      expect(w, isEmpty);
    });

    test('one charge reported by a bank text and an email: no alarm', () {
      // The same payment seen twice, on two "cards", every month.
      final w = watchOf([
        ...monthlyOn('spotify', 'card-a', 2199, day: 5, months: 4),
        ...monthlyOn('spotify', 'mail-receipt', 2199, day: 5, months: 4),
        for (var i = 3; i >= 0; i--)
          cc(CalDate(2026, 11 - i, 6), 2199, 'spotify', 'card-c'),
      ]);
      expect(w.where((x) => x.kind == WatchKind.twoCards), isEmpty);
    });

    test('a card that stopped long ago is not still running', () {
      final w = watchOf([
        cc(const CalDate(2026, 8, 25), 2900, 'shahid', 'card-b'),
        cc(const CalDate(2026, 8, 10), 2900, 'shahid', 'card-a'),
        cc(const CalDate(2026, 9, 10), 2900, 'shahid', 'card-a'),
        cc(const CalDate(2026, 10, 10), 2900, 'shahid', 'card-a'),
        cc(const CalDate(2026, 11, 10), 2900, 'shahid', 'card-a'),
      ]);
      expect(w.where((x) => x.kind == WatchKind.twoCards), isEmpty);
    });

    test('an umbrella biller (Apple) on two cards is not flagged', () {
      final w = watchOf([
        ...monthlyOn('apple.com/bill', 'card-a', 399, day: 3),
        ...monthlyOn('apple.com/bill', 'card-b', 2199, day: 18),
      ]);
      expect(w, isEmpty);
    });

    test('"Keep both" puts it away for good', () {
      final ch = [
        ...monthlyOn('netflix', 'card-a', 5500, day: 3),
        ...monthlyOn('netflix', 'card-b', 4000, day: 18),
      ];
      final id = watchOf(ch).single.id;
      expect(watchOf(ch, dismissed: {id}), isEmpty);
    });
  });

  group('same service on two plans', () {
    test('a monthly and a yearly plan of one service', () {
      // Build the radar by hand: a yearly and a monthly series.
      final yearly = Series(
        key: 'anghami#199',
        merchant: 'Anghami',
        cadence: 'yearly',
        intervalDays: 365,
        amountKind: 'fixed',
        typicalAmountMinor: 19900,
        lastAmountMinor: 19900,
        lastChargeOn: const CalDate(2026, 1, 5),
        nextExpectedOn: const CalDate(2027, 1, 5),
        occurrences: 2,
        firstChargeOn: const CalDate(2025, 1, 5),
        categorySlug: null,
        isSubscription: true,
        status: 'active',
        anchorDay: 5,
      );
      final monthly = Series(
        key: 'anghami#20',
        merchant: 'Anghami',
        cadence: 'monthly',
        intervalDays: 30,
        amountKind: 'fixed',
        typicalAmountMinor: 1999,
        lastAmountMinor: 1999,
        lastChargeOn: const CalDate(2026, 11, 12),
        nextExpectedOn: const CalDate(2026, 12, 12),
        occurrences: 5,
        firstChargeOn: const CalDate(2026, 7, 12),
        categorySlug: null,
        isSubscription: true,
        status: 'active',
        anchorDay: 12,
      );
      final radar = buildRadar(
        series: [yearly, monthly],
        candidates: const [],
        today: today,
      );
      final w = subWatches(radar: radar, charges: const [], today: today);
      expect(w, hasLength(1));
      expect(w.single.kind, WatchKind.twoPlans);
      expect(w.single.title, 'You pay for Anghami twice');
      expect(w.single.cadences.toSet(), {'yearly', 'monthly'});
      // The yearly plan counts at a twelfth a month, to the fils.
      expect(w.single.yearlyMinor, closeTo(19900 + 1999 * 12, 12));
    });
  });

  group('services that do the same job', () {
    test('two music plans: "You pay for both", with the yearly cost', () {
      final w = watchOf([
        ...monthlyOn('spotify', 'card-a', 2199, day: 15, months: 4),
        ...monthlyOn('anghami', 'card-a', 1999, day: 15, months: 4),
      ]);
      expect(w, hasLength(1));
      expect(w.single.kind, WatchKind.overlap);
      expect(w.single.group, 'music');
      expect(w.single.title, startsWith('You pay for both '));
      expect(w.single.names.toSet(), {'SPOTIFY', 'ANGHAMI'});
      expect(w.single.yearlyMinor, (2199 + 1999) * 12);
    });

    test('two cloud storage plans and two AI chat plans', () {
      final w = watchOf([
        ...monthlyOn('icloud', 'card-a', 399, day: 15, months: 4),
        ...monthlyOn('google one', 'card-a', 899, day: 15, months: 4),
        ...monthlyOn('chatgpt', 'card-a', 7400, day: 15, months: 4),
        ...monthlyOn('anthropic', 'card-b', 7400, day: 15, months: 4),
      ]);
      expect(w.map((x) => x.group), ['AI chat', 'cloud storage']);
    });

    test('two video services are a happy choice, not a flag', () {
      final w = watchOf([
        ...monthlyOn('netflix', 'card-a', 5500, day: 15, months: 4),
        ...monthlyOn('shahid', 'card-a', 2900, day: 15, months: 4),
      ]);
      expect(w, isEmpty);
    });

    test('confirmed both, or "Keep both": left alone', () {
      final ch = [
        ...monthlyOn('spotify', 'card-a', 2199, day: 15, months: 4),
        ...monthlyOn('anghami', 'card-a', 1999, day: 15, months: 4),
      ];
      expect(
        watchOf(
          ch,
          choices: const {
            'spotify': RecChoice.confirmed,
            'anghami': RecChoice.confirmed,
          },
        ),
        isEmpty,
      );
      expect(
        watchOf(ch, dismissed: {overlapId('spotify', 'anghami')}),
        isEmpty,
      );
    });
  });

  group('renewal emails and the price', () {
    final radar = buildRadar(
      series: detect([
        for (var m = 8; m <= 11; m++)
          Charge(CalDate(2026, m, 25), 3700, 'Spotify', 'spotify'),
      ], today),
      candidates: const [],
      today: today,
    );

    MailRenewal mail(int? minor, String currency) => MailRenewal(
      merchant: 'Spotify',
      dueOn: DateTime(2026, 11, 25),
      messageId: 'synthetic-1',
      seenOn: DateTime(2026, 11, 18),
      amountMinor: minor,
      currency: currency,
    );

    test('an emailed renewal at a new price is flagged with the old one', () {
      final r = withMailRenewals(radar, [mail(4200, 'AED')], today: today);
      final i = r.items.single;
      expect(i.flags, contains(SubFlag.priceChange));
      expect(i.amountMinor, 4200);
      expect(i.priceWasMinor, 3700);
      final out = renewalReminders(
        r,
        today: today,
        now: DateTime(2026, 11, 20, 8),
      );
      expect(out.single.title, 'Spotify renews in 3 days');
      expect(out.single.body, contains('AED 42.'));
      expect(out.single.body, contains('Last time it was AED 37.'));
    });

    test('a price down is a change too', () {
      final r = withMailRenewals(radar, [mail(2900, 'AED')], today: today);
      expect(r.items.single.priceWasMinor, 3700);
    });

    test('the same price, or a foreign currency, is no change', () {
      for (final m in [
        mail(3700, 'AED'),
        mail(1000, 'USD'),
        mail(null, 'AED'),
      ]) {
        final r = withMailRenewals(radar, [m], today: today);
        expect(r.items.single.flags, isNot(contains(SubFlag.priceChange)));
      }
    });
  });
}
