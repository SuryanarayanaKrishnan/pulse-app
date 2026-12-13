// The user's word on recurring payments, on synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/recurring.dart';
import 'package:pulse/core/engine/recurring_overrides.dart';
import 'package:pulse/core/engine/recurring_plan.dart';
import 'package:pulse/core/engine/subscriptions.dart';

const _today = CalDate(2026, 11, 14);

Charge _c(CalDate d, int minor, String key) =>
    Charge(d, minor, key.toUpperCase(), key, 'entertainment');

/// Example Stream, monthly on the 3rd, AED 39 (key `example stream`).
List<Charge> _stream() => [
  for (final m in [6, 7, 8, 9, 10, 11])
    _c(CalDate(2026, m, 3), 3900, 'example stream'),
];

void main() {
  final detected = detect(_stream(), _today);

  test('no overrides: the detected series as found', () {
    final out = applyOverrides(detected, const [], _today);
    expect(out.single.merchant, 'EXAMPLE STREAM');
    expect(out.single.edited, isFalse);
    expect(out.single.manual, isFalse);
  });

  test('an edit takes the name, price, card and category given', () {
    final s = applyOverrides(detected, const [
      RecOverride(
        key: 'example stream',
        name: 'Example Stream Premium',
        amountMinor: 4900,
        accountId: 'card-1',
        categoryId: 'entertainment',
      ),
    ], _today).single;
    expect(s.merchant, 'Example Stream Premium');
    expect(s.typicalAmountMinor, 4900);
    expect(s.amountKind, 'fixed');
    expect(s.accountId, 'card-1');
    expect(s.edited, isTrue);
    expect(s.cadence, 'monthly');
    expect(s.nextExpectedOn, const CalDate(2026, 12, 3));
  });

  test('a new cadence moves the next date from the last charge', () {
    final s = applyOverrides(detected, const [
      RecOverride(key: 'example stream', cadence: 'quarterly'),
    ], _today).single;
    expect(s.cadence, 'quarterly');
    expect(s.nextExpectedOn, const CalDate(2027, 2, 3));
    expect(s.status, 'active');
  });

  test('a next date given counts until a charge lands on or after it', () {
    var s = applyOverrides(detected, const [
      RecOverride(key: 'example stream', nextOn: CalDate(2026, 12, 10)),
    ], _today).single;
    expect(s.nextExpectedOn, const CalDate(2026, 12, 10));
    // A charge on 10 December: the one after follows from it.
    final later = detect([
      ..._stream(),
      _c(const CalDate(2026, 12, 10), 3900, 'example stream'),
    ], const CalDate(2026, 12, 12));
    s = applyOverrides(later, const [
      RecOverride(key: 'example stream', nextOn: CalDate(2026, 12, 10)),
    ], const CalDate(2026, 12, 12)).single;
    expect(s.nextExpectedOn, const CalDate(2027, 1, 10));
  });

  test('a hand-added subscription renews from the date given', () {
    final s = applyOverrides(const [], const [
      RecOverride(
        key: 'example gym',
        manual: true,
        name: 'Example Gym',
        amountMinor: 25000,
        cadence: 'monthly',
        nextOn: CalDate(2026, 9, 20),
      ),
    ], _today).single;
    expect(s.manual, isTrue);
    expect(s.isSubscription, isTrue);
    expect(s.status, 'active');
    expect(s.nextExpectedOn, const CalDate(2026, 11, 20));
    expect(s.firstChargeOn, const CalDate(2026, 9, 20));
    expect(monthlyCostMinor(s), 25000);
  });

  test('a hand-added one with a custom cadence', () {
    final s = applyOverrides(const [], [
      RecOverride(
        key: 'manual:x',
        manual: true,
        name: 'Example Water',
        amountMinor: 3000,
        cadence: customCadence(10),
        nextOn: const CalDate(2026, 11, 10),
      ),
    ], _today).single;
    expect(s.nextExpectedOn, const CalDate(2026, 11, 20));
    expect(s.intervalDays, 10);
  });

  test('a hand-added one with missing details is left out', () {
    final out = applyOverrides(const [], const [
      RecOverride(key: 'manual:y', manual: true, name: 'Half done'),
    ], _today);
    expect(out, isEmpty);
  });

  test('once Pulse finds the same merchant, the two are one', () {
    final out = applyOverrides(detected, const [
      RecOverride(
        key: 'example stream',
        manual: true,
        name: 'Example Stream',
        amountMinor: 3900,
        cadence: 'monthly',
        nextOn: CalDate(2026, 6, 3),
      ),
    ], _today);
    expect(out, hasLength(1));
    expect(out.single.merchant, 'Example Stream');
    expect(out.single.manual, isTrue);
    expect(out.single.nextExpectedOn, const CalDate(2026, 12, 3));
  });

  test('stopped: lapsed and out of every total, until it charges again', () {
    final stop = const RecOverride(
      key: 'example stream',
      stoppedOn: CalDate(2026, 11, 10),
    );
    final s = applyOverrides(detected, [stop], _today).single;
    expect(s.stopped, isTrue);
    expect(s.status, 'lapsed');
    // Only stopped: not an edit.
    expect(s.edited, isFalse);
    final month = planMonth(
      series: [s],
      charges: _stream(),
      today: _today,
      anyDay: const CalDate(2026, 12, 1),
    );
    expect(month.items, isEmpty);
    expect(month.lapsed, [s]);
    final radar = buildRadar(series: [s], candidates: const [], today: _today);
    expect(radar.items, isEmpty);

    // A charge after the stop day: it is running again.
    final again = detect([
      ..._stream(),
      _c(const CalDate(2026, 12, 3), 3900, 'example stream'),
    ], const CalDate(2026, 12, 5));
    final back = applyOverrides(again, [stop], const CalDate(2026, 12, 5));
    expect(back.single.stopped, isFalse);
    expect(back.single.status, 'active');
  });

  test('paused: out of totals until the day it starts again', () {
    const pause = RecOverride(
      key: 'example stream',
      stoppedOn: CalDate(2026, 11, 10),
      pausedUntil: CalDate(2027, 1, 10),
    );
    expect(pause.paused, isTrue);
    final s = applyOverrides(detected, const [pause], _today).single;
    expect(s.stopped, isTrue);
    expect(s.status, 'lapsed');
    expect(s.pausedUntil, const CalDate(2027, 1, 10));
    expect(s.nextExpectedOn, const CalDate(2027, 1, 10));
    expect(s.edited, isFalse);
    final radar = buildRadar(series: [s], candidates: const [], today: _today);
    expect(radar.items, isEmpty);
    final month = planMonth(
      series: [s],
      charges: _stream(),
      today: _today,
      anyDay: const CalDate(2026, 12, 1),
    );
    expect(month.items, isEmpty);

    // The day it starts again: back, next charge that day.
    final back = applyOverrides(detected, const [
      pause,
    ], const CalDate(2027, 1, 10)).single;
    expect(back.stopped, isFalse);
    expect(back.pausedUntil, isNull);
    expect(back.status, 'active');
    expect(back.nextExpectedOn, const CalDate(2027, 1, 10));

    // Long after, with no charge seen: the next one rolls on from that day.
    final later = applyOverrides(detected, const [
      pause,
    ], const CalDate(2027, 2, 12)).single;
    expect(later.stopped, isFalse);
    expect(later.nextExpectedOn, const CalDate(2027, 3, 10));

    // A charge during the pause ends it early.
    final charged = detect([
      ..._stream(),
      _c(const CalDate(2026, 12, 3), 3900, 'example stream'),
    ], const CalDate(2026, 12, 5));
    final early = applyOverrides(charged, const [
      pause,
    ], const CalDate(2026, 12, 5)).single;
    expect(early.stopped, isFalse);
    expect(early.pausedUntil, isNull);
    expect(early.status, 'active');
  });

  test('a hand-added one can be paused too', () {
    const o = RecOverride(
      key: 'example gym',
      manual: true,
      name: 'Example Gym',
      amountMinor: 25000,
      nextOn: CalDate(2026, 10, 1),
      stoppedOn: CalDate(2026, 11, 10),
      pausedUntil: CalDate(2027, 2, 1),
    );
    final s = applyOverrides(const [], const [o], _today).single;
    expect(s.stopped, isTrue);
    expect(s.pausedUntil, const CalDate(2027, 2, 1));
    final back = applyOverrides(const [], const [
      o,
    ], const CalDate(2027, 2, 3)).single;
    expect(back.stopped, isFalse);
    expect(back.nextExpectedOn, const CalDate(2027, 3, 1));
  });

  test('stopping or resuming clears a pause', () {
    const o = RecOverride(
      key: 'k',
      stoppedOn: CalDate(2026, 11, 10),
      pausedUntil: CalDate(2027, 1, 10),
    );
    expect(o.copyWith(clearStopped: true).pausedUntil, isNull);
    final stopped = o
        .copyWith(clearStopped: true)
        .copyWith(stoppedOn: const CalDate(2026, 11, 12));
    expect(stopped.paused, isFalse);
    expect(stopped.stoppedOn, const CalDate(2026, 11, 12));
  });

  test('hand-added ones show in the month, the radar and the reminders', () {
    final series = applyOverrides(detected, const [
      RecOverride(
        key: 'example gym',
        manual: true,
        name: 'Example Gym',
        amountMinor: 25000,
        cadence: 'monthly',
        nextOn: CalDate(2026, 11, 20),
      ),
    ], _today);
    final month = planMonth(series: series, charges: _stream(), today: _today);
    final gym = month.upcoming.where((i) => i.title == 'Example Gym');
    expect(gym.single.amountMinor, 25000);
    expect(gym.single.dueOn, const CalDate(2026, 11, 20));
    final radar = buildRadar(
      series: series,
      candidates: const [],
      today: _today,
    );
    expect(radar.items.map((i) => i.merchant), contains('Example Gym'));
    final reminders = renewalReminders(
      radar,
      today: _today,
      now: DateTime(2026, 11, 14, 8),
    );
    expect(reminders.map((r) => r.key), contains('example gym'));
  });

  test('a typed price clears the price-rise hint', () {
    final rising = detect([
      for (final m in [7, 8, 9]) _c(CalDate(2026, m, 3), 1200, 'example cloud'),
      for (final m in [10, 11]) _c(CalDate(2026, m, 3), 1500, 'example cloud'),
    ], _today);
    expect(rising.single.priceIncrease, isNotNull);
    final s = applyOverrides(rising, const [
      RecOverride(key: 'example cloud', amountMinor: 1500),
    ], _today).single;
    expect(s.priceIncrease, isNull);
    expect(s.flags, isEmpty);
  });

  test('manualKey: the merchant key when free, else a unique one', () {
    expect(manualKey('example gym', {}, 'a1'), 'example gym');
    expect(manualKey('example gym', {'example gym'}, 'a1'), 'manual:a1');
    expect(manualKey(null, {}, 'a1'), 'manual:a1');
  });
}
