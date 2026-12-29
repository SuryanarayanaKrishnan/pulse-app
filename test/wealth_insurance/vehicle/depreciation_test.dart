import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/depreciation.dart';
import 'package:pulse/core/engine/holdings/holding_value.dart';

VehicleMeta car({
  int price = 1000000,
  CalDate purchased = const CalDate(2024, 2, 29),
  DepreciationModel model = DepreciationModel.decliningBalance,
  double rate = 15,
  int? anchor,
  CalDate? anchorOn,
}) => VehicleMeta(
  purchasePriceMinor: price,
  purchasedOn: purchased,
  depreciation: model,
  yearlyRatePct: rate,
  anchorValueMinor: anchor,
  anchorOn: anchorOn,
);

int v(VehicleMeta m, CalDate on) => vehicleValueMinor(m, on)!;

void main() {
  group('declining balance', () {
    test('full price on the purchase day, 15% a year after', () {
      final m = car();
      expect(v(m, const CalDate(2024, 2, 29)), 1000000);
      // 29 Feb 2024 to 29 Feb 2028 is 1461 days, exactly 4 × 365.25.
      expect(v(m, const CalDate(2028, 2, 29)), 522006); // 0.85^4
    });

    test('falls a little every day, across the leap day too', () {
      final m = car(purchased: const CalDate(2024, 2, 27));
      final days = [
        for (
          var d = const CalDate(2024, 2, 27);
          d <= const CalDate(2024, 3, 3);
          d = d.addDays(1)
        )
          v(m, d),
      ];
      for (var i = 1; i < days.length; i++) {
        expect(days[i], lessThan(days[i - 1]));
      }
    });

    test('a year counts 365.25 days, so a leap year does not jump', () {
      final m = car(purchased: const CalDate(2023, 3, 1));
      final a = v(m, const CalDate(2024, 3, 1)); // 366 days, leap year
      final b = v(
        car(purchased: const CalDate(2022, 3, 1)),
        const CalDate(2023, 3, 1),
      ); // 365 days
      expect((a - b).abs(), lessThan(600));
      expect(a, closeTo(850000, 600));
    });

    test('a different rate the user typed', () {
      final m = car(purchased: const CalDate(2024, 1, 1), rate: 20);
      // 1 Jan 2024 to 1 Jan 2028 is 1461 days.
      expect(v(m, const CalDate(2028, 1, 1)), 409600); // 0.8^4
    });
  });

  group('India IDV table', () {
    final m = car(model: DepreciationModel.indiaIdv);
    test('steps by the age of the car', () {
      final cases = {
        const CalDate(2024, 2, 29): 950000,
        const CalDate(2024, 8, 29): 950000, // 6 months exactly
        const CalDate(2024, 8, 30): 850000,
        const CalDate(2025, 2, 28): 850000, // 1 year (no 29 Feb in 2025)
        const CalDate(2025, 3, 1): 800000,
        const CalDate(2026, 2, 28): 800000,
        const CalDate(2026, 3, 1): 700000,
        const CalDate(2027, 3, 1): 600000,
        const CalDate(2028, 2, 29): 600000, // 4 years, leap day again
        const CalDate(2028, 3, 1): 500000,
        const CalDate(2029, 2, 28): 500000, // 5 years
      };
      cases.forEach((on, want) => expect(v(m, on), want, reason: '$on'));
    });

    test('past 5 years keeps falling at the yearly rate', () {
      // 28 Feb 2029 to 28 Feb 2033 is 1461 days.
      expect(v(m, const CalDate(2033, 2, 28)), 261003); // 0.5 × 0.85^4
      final zero = car(model: DepreciationModel.indiaIdv, rate: 0);
      expect(v(zero, const CalDate(2033, 2, 28)), 500000);
    });
  });

  group('manual', () {
    test('purchase price until a value is set, then that value', () {
      final m = car(model: DepreciationModel.manual);
      expect(v(m, const CalDate(2030, 1, 1)), 1000000);
      final set = car(
        model: DepreciationModel.manual,
        anchor: 700000,
        anchorOn: const CalDate(2025, 1, 1),
      );
      expect(v(set, const CalDate(2024, 6, 1)), 1000000);
      expect(v(set, const CalDate(2025, 1, 1)), 700000);
      expect(v(set, const CalDate(2031, 1, 1)), 700000);
    });
  });

  group("set today's value", () {
    test('declining balance restarts from the value set', () {
      final m = car(
        purchased: const CalDate(2024, 1, 1),
        anchor: 900000,
        anchorOn: const CalDate(2025, 1, 1),
      );
      expect(v(m, const CalDate(2025, 1, 1)), 900000);
      // 1 Jan 2025 to 1 Jan 2029 is 1461 days.
      expect(v(m, const CalDate(2029, 1, 1)), 469806); // 0.9M × 0.85^4
      // History before the anchor is the original curve.
      final plain = car(purchased: const CalDate(2024, 1, 1));
      expect(
        v(m, const CalDate(2024, 7, 1)),
        v(plain, const CalDate(2024, 7, 1)),
      );
    });

    test('India table applies the same relative fall after the anchor', () {
      final m = car(
        model: DepreciationModel.indiaIdv,
        anchor: 600000,
        anchorOn: const CalDate(2024, 12, 1), // 85% band
      );
      expect(v(m, const CalDate(2024, 12, 1)), 600000);
      expect(v(m, const CalDate(2025, 6, 1)), 564706); // × 0.80 / 0.85
    });

    test('an anchor may be above the purchase price', () {
      final m = car(anchor: 1200000, anchorOn: const CalDate(2025, 1, 1));
      expect(v(m, const CalDate(2025, 1, 1)), 1200000);
    });
  });

  group('limits', () {
    test('a purchase after the date asked gives the purchase price', () {
      for (final model in DepreciationModel.values) {
        final m = car(model: model, purchased: const CalDate(2027, 1, 1));
        expect(v(m, const CalDate(2026, 12, 22)), 1000000, reason: '$model');
      }
    });

    test('never negative', () {
      expect(v(car(rate: 100), const CalDate(2025, 1, 1)), 0);
      expect(v(car(rate: 150), const CalDate(2025, 1, 1)), 0);
      expect(v(car(price: -5000), const CalDate(2025, 1, 1)), 0);
      expect(
        v(
          car(anchor: -10, anchorOn: const CalDate(2025, 1, 1)),
          const CalDate(2026, 1, 1),
        ),
        0,
      );
      final idv = car(model: DepreciationModel.indiaIdv, rate: 100);
      expect(v(idv, const CalDate(2040, 1, 1)), 0);
      expect(
        v(
          car(
            model: DepreciationModel.indiaIdv,
            rate: 100,
            anchor: 100000,
            anchorOn: const CalDate(2035, 1, 1),
          ),
          const CalDate(2036, 1, 1),
        ),
        0,
      );
    });

    test('never above the purchase price before an anchor', () {
      final m = car(rate: -10);
      expect(v(m, const CalDate(2030, 1, 1)), 1000000);
    });
  });

  test('vehicleAddMonths keeps the day or uses the month end', () {
    expect(
      vehicleAddMonths(const CalDate(2024, 2, 29), 12),
      const CalDate(2025, 2, 28),
    );
    expect(
      vehicleAddMonths(const CalDate(2024, 1, 31), 1),
      const CalDate(2024, 2, 29),
    );
    expect(
      vehicleAddMonths(const CalDate(2024, 11, 15), 3),
      const CalDate(2025, 2, 15),
    );
  });

  test('the 5 year curve has a point a month and only goes down', () {
    final m = car(model: DepreciationModel.indiaIdv);
    final from = const CalDate(2026, 12, 22);
    final c = vehicleCurve(m, from);
    expect(c.length, 61);
    expect(c.first, (from, v(m, from)));
    expect(c.last.$1, const CalDate(2031, 12, 22));
    for (var i = 1; i < c.length; i++) {
      expect(c[i].$2, lessThanOrEqualTo(c[i - 1].$2));
    }
    expect(vehicleValueIn(m, from, 5), c.last.$2);
  });

  test('net worth picks the value up through holdingValueMinor', () {
    final h = ManualHolding(
      id: 'car1',
      kind: VehicleMeta.kind,
      name: 'Model Y',
      valueMinor: 1,
      meta: car().toJson(),
    );
    expect(holdingValueMinor(h, const CalDate(2028, 2, 29)), 522006);
  });
}
