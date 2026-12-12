// Half-yearly and custom cadences, on synthetic charges only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/recurring.dart';

Charge _c(CalDate d, int minor, [String key = 'example insure']) =>
    Charge(d, minor, 'Example Insure', key, 'insurance');

void main() {
  test('a charge every six months is found as half-yearly', () {
    final out = detect([
      _c(const CalDate(2025, 3, 15), 60000),
      _c(const CalDate(2025, 9, 15), 60000),
      _c(const CalDate(2026, 3, 15), 60000),
      _c(const CalDate(2026, 9, 15), 60000),
    ], const CalDate(2026, 11, 1));
    expect(out, hasLength(1));
    final s = out.single;
    expect(s.cadence, 'half_yearly');
    expect(s.intervalDays, 182);
    expect(s.nextExpectedOn, const CalDate(2027, 3, 15));
    expect(s.status, 'active');
    expect(monthlyCostMinor(s), 10000);
  });

  test('two charges six months apart are not enough', () {
    final out = detect([
      _c(const CalDate(2026, 3, 15), 60000),
      _c(const CalDate(2026, 9, 15), 60000),
    ], const CalDate(2026, 11, 1));
    expect(out, isEmpty);
  });

  test('quarterly and yearly charges are still what they were', () {
    final q = detect([
      for (final m in [1, 4, 7, 10]) _c(CalDate(2026, m, 5), 30000),
    ], const CalDate(2026, 11, 1));
    expect(q.single.cadence, 'quarterly');
    final y = detect([
      _c(const CalDate(2025, 6, 5), 30000),
      _c(const CalDate(2026, 6, 5), 30000),
    ], const CalDate(2026, 11, 1));
    expect(y.single.cadence, 'yearly');
  });

  test('advance: half-yearly keeps the anchor day; custom adds days', () {
    expect(
      advance(const CalDate(2026, 8, 31), 'half_yearly', 31),
      const CalDate(2027, 2, 28),
    );
    expect(
      advance(const CalDate(2026, 1, 1), customCadence(10)),
      const CalDate(2026, 1, 11),
    );
  });

  test('custom cadence helpers', () {
    expect(customCadence(45), 'custom:45');
    expect(customEveryDays('custom:45'), 45);
    expect(customEveryDays('custom:0'), isNull);
    expect(customEveryDays('monthly'), isNull);
    expect(nominalDays('custom:45'), 45);
    expect(nominalDays('half_yearly'), 182);
    expect(perYear('half_yearly'), 2);
    expect(perYear('weekly'), 52);
    expect(perYear('custom:73'), 5);
  });

  test('what custom and half-yearly plans cost a month', () {
    Series s(String cadence, int minor) => Series(
      key: 'k',
      merchant: 'K',
      cadence: cadence,
      intervalDays: nominalDays(cadence),
      amountKind: 'fixed',
      typicalAmountMinor: minor,
      lastAmountMinor: minor,
      lastChargeOn: const CalDate(2026, 1, 1),
      nextExpectedOn: const CalDate(2026, 2, 1),
      occurrences: 3,
      firstChargeOn: const CalDate(2025, 1, 1),
      categorySlug: null,
      isSubscription: true,
      status: 'active',
      anchorDay: 1,
    );
    expect(monthlyCostMinor(s('half_yearly', 60000)), 10000);
    // Every 73 days is five times a year.
    expect(monthlyCostMinor(s('custom:73', 12000)), 5000);
    // Unchanged for the cadences there were before.
    expect(monthlyCostMinor(s('yearly', 120000)), 10000);
    expect(monthlyCostMinor(s('quarterly', 30000)), 10000);
  });

  test('a half-yearly plan the user never confirmed can be forgotten', () {
    final out = detect([
      for (final d in [
        const CalDate(2024, 9, 15),
        const CalDate(2025, 3, 15),
        const CalDate(2025, 9, 15),
        const CalDate(2026, 3, 15),
        const CalDate(2026, 9, 15),
      ])
        _c(d, 60000, 'example cloud'),
    ], const CalDate(2026, 11, 1));
    final s = out.single;
    expect(s.cadence, 'half_yearly');
    expect(forgotten(s, reviewed: false), s.isSubscription);
  });
}
