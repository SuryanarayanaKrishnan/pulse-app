import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/recurring.dart';
import 'package:pulse/core/engine/recurring_overrides.dart';
import 'package:pulse/core/engine/typed_bills.dart';

RecOverride rent({int day = 5, int amount = 500000, String cat = 'rent'}) =>
    RecOverride(
      key: 'rent',
      manual: true,
      name: 'Rent',
      amountMinor: amount,
      cadence: 'monthly',
      nextOn: CalDate(2026, 12, day),
      categoryId: cat,
    );

Series typed(CalDate today, {int day = 5}) =>
    applyOverrides(const [], [rent(day: day)], today).single;

Charge paid(CalDate on, int amount, {String? cat, String key = 'landlord'}) =>
    Charge(on, amount, key, key, cat);

void main() {
  final end = const CalDate(2026, 12, 24);
  const today = CalDate(2026, 12, 2);

  test('a typed bill is still to come on its day', () {
    expect(typedBillDates(typed(today), const [], today, end), [
      const CalDate(2026, 12, 5),
    ]);
  });

  test('paid early under the landlord\'s name: not counted again', () {
    for (final cat in ['rent', null, 'transfer']) {
      expect(
        typedBillDates(
          typed(today),
          [paid(const CalDate(2026, 12, 1), 505000, cat: cat)],
          today,
          end,
        ),
        isEmpty,
        reason: '$cat',
      );
    }
  });

  test('paid on the day: not counted again', () {
    const day = CalDate(2026, 12, 5);
    expect(typedBillDates(typed(day), const [], day, end), [day]);
    expect(typedBillDates(typed(day), [paid(day, 500000)], day, end), isEmpty);
  });

  test('another payment of that size in another category is not the rent', () {
    expect(
      typedBillDates(
        typed(today),
        [paid(today, 500000, cat: 'travel'), paid(today, 90000, cat: 'rent')],
        today,
        end,
      ),
      hasLength(1),
    );
  });

  test('a few days late it still counts, then it stops', () {
    CalDate on(int d) => CalDate(2026, 12, d);
    expect(typedBillDates(typed(on(8)), const [], on(8), end), [on(8)]);
    expect(
      typedBillDates(typed(on(8)), [paid(on(7), 500000)], on(8), end),
      isEmpty,
    );
    expect(typedBillDates(typed(on(11)), const [], on(11), end), isEmpty);
  });

  test('nothing before the first day given is late', () {
    // Typed on the 7th for the 5th: this month's is taken as paid.
    const now = CalDate(2026, 12, 7);
    final s = applyOverrides(const [], [
      RecOverride(
        key: 'rent',
        manual: true,
        name: 'Rent',
        amountMinor: 500000,
        cadence: 'monthly',
        nextOn: nextBillDay(5, now),
        categoryId: 'rent',
      ),
    ], now).single;
    expect(typedBillDates(s, const [], now, end), isEmpty);
    expect(typedBillDates(s, const [], now, const CalDate(2027, 1, 24)), [
      const CalDate(2027, 1, 5),
    ]);
  });

  test('the next day of the month, short months too', () {
    expect(
      nextBillDay(31, const CalDate(2027, 2, 3)),
      const CalDate(2027, 2, 28),
    );
    expect(
      nextBillDay(1, const CalDate(2026, 12, 2)),
      const CalDate(2027, 1, 1),
    );
    expect(nextBillDay(2, const CalDate(2026, 12, 2)), today);
  });

  test('once Pulse finds the rent itself, the typed one gives way', () {
    final charges = [
      for (final m in [9, 10, 11])
        Charge(CalDate(2026, m, 5), 500000, 'Landlord', 'landlord', 'rent'),
    ];
    final found = detect(charges, today);
    expect(found, hasLength(1));
    final all = applyOverrides(found, [rent()], today);
    expect(all.map((s) => s.key), ['landlord']);
    // A different bill in the category stays.
    expect(applyOverrides(found, [rent(amount: 120000)], today), hasLength(2));
  });

  test('rent is a bill; a hand-added subscription still is one', () {
    expect(typed(today).isSubscription, isFalse);
    final sub = applyOverrides(const [], [
      rent(cat: 'entertainment'),
    ], today).single;
    expect(sub.isSubscription, isTrue);
  });

  test('found but never sorted: one bill, filed as what it is for', () {
    final charges = [
      for (final m in [9, 10, 11])
        Charge(CalDate(2026, m, 5), 505000, 'A Person', 'a person', 'other'),
    ];
    final found = detect(charges, today);
    expect(found, hasLength(1));
    final all = applyOverrides(found, [rent()], today);
    expect(all.single.key, 'a person');
    expect(all.single.categorySlug, 'rent');
    expect(all.single.isSubscription, isFalse);
    // Stopped by the person: it cannot stand in for the typed one.
    final stopped = applyOverrides(found, [
      rent(),
      const RecOverride(key: 'a person', stoppedOn: CalDate(2026, 12, 1)),
    ], today);
    expect(stopped.where((s) => s.status != 'lapsed').single.key, 'rent');
  });

  test('two halves, or a rent that went up, settle it too', () {
    for (final amounts in [
      [250000, 250000],
      [600000],
    ]) {
      expect(
        typedBillDates(
          typed(today),
          [for (final a in amounts) paid(today, a, cat: 'rent')],
          today,
          end,
        ),
        isEmpty,
      );
    }
    // Two loose payments that happen to add up are not the rent.
    expect(
      typedBillDates(
        typed(today),
        [paid(today, 250000, cat: 'transfer'), paid(today, 250000)],
        today,
        end,
      ),
      hasLength(1),
    );
  });

  test('one payment settles one bill, not two of the same size', () {
    final used = Set<Charge>.identity();
    final charges = [paid(today, 500000, cat: 'transfer')];
    final first = typedBillState(typed(today), charges, today, end, used: used);
    final second = typedBillState(
      applyOverrides(const [], [rent(cat: 'car_loan')], today).single,
      charges,
      today,
      end,
      used: used,
    );
    expect(first.due, isEmpty);
    expect(first.paid.single.on, const CalDate(2026, 12, 5));
    expect(second.due, hasLength(1));
    expect(second.paid, isEmpty);
  });
}
