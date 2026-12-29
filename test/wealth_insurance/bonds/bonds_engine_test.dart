import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/bonds.dart';
import 'package:pulse/core/engine/holdings/holding_value.dart';

const d = CalDate.new;

BondMeta bond({
  BondType type = BondType.corporate,
  int face = 100000, // 1,000.00 per unit
  double units = 10,
  int rateBps = 800,
  int perYear = 1,
  CalDate? issued,
  CalDate matures = const CalDate(2031, 1, 15),
  int? price,
  CalDate? bought,
  int? market,
  double? grams,
}) => BondMeta(
  type: type,
  faceValueMinor: face,
  units: units,
  couponRateBps: rateBps,
  couponsPerYear: perYear,
  issuedOn: issued,
  maturesOn: matures,
  purchasePriceMinor: price,
  purchasedOn: bought,
  marketPriceMinor: market,
  gramsPerUnit: grams,
);

void main() {
  group('coupon schedule', () {
    test('one coupon a year, from issue to maturity', () {
      final m = bond(issued: d(2026, 1, 15));
      expect(couponDates(m), [
        d(2027, 1, 15),
        d(2028, 1, 15),
        d(2029, 1, 15),
        d(2030, 1, 15),
        d(2031, 1, 15),
      ]);
    });

    test('two coupons a year', () {
      final m = bond(
        perYear: 2,
        issued: d(2029, 3, 10),
        matures: d(2031, 3, 10),
      );
      expect(couponDates(m), [
        d(2029, 9, 10),
        d(2030, 3, 10),
        d(2030, 9, 10),
        d(2031, 3, 10),
      ]);
    });

    test('four coupons a year', () {
      final m = bond(perYear: 4, issued: d(2026, 2, 1), matures: d(2027, 2, 1));
      expect(couponDates(m), [
        d(2026, 5, 1),
        d(2026, 8, 1),
        d(2026, 11, 1),
        d(2027, 2, 1),
      ]);
    });

    test('starts from the purchase date when there is no issue date', () {
      final m = bond(bought: d(2029, 6, 1));
      expect(couponDates(m), [d(2030, 1, 15), d(2031, 1, 15)]);
    });

    test('days past the end of a month are clamped, without drifting', () {
      final m = bond(
        perYear: 4,
        issued: d(2026, 1, 1),
        matures: d(2027, 5, 30),
      );
      expect(couponDates(m), [
        d(2026, 2, 28),
        d(2026, 5, 30),
        d(2026, 8, 30),
        d(2026, 11, 30),
        d(2027, 2, 28),
        d(2027, 5, 30),
      ]);
    });

    test('a month-end maturity pays on each month end', () {
      final m = bond(
        perYear: 2,
        issued: d(2027, 1, 1),
        matures: d(2028, 8, 31),
      );
      expect(couponDates(m), [
        d(2027, 2, 28),
        d(2027, 8, 31),
        d(2028, 2, 29),
        d(2028, 8, 31),
      ]);
      final n = bond(
        perYear: 2,
        issued: d(2027, 1, 1),
        matures: d(2028, 6, 30),
      );
      expect(couponDates(n), [d(2027, 6, 30), d(2027, 12, 31), d(2028, 6, 30)]);
    });

    test('next coupon counts today and stops after the last one', () {
      final m = bond(issued: d(2026, 1, 15));
      expect(nextCoupon(m, d(2026, 12, 22)), d(2027, 1, 15));
      expect(nextCoupon(m, d(2027, 1, 15)), d(2027, 1, 15));
      expect(nextCoupon(m, d(2027, 1, 16)), d(2028, 1, 15));
      expect(nextCoupon(m, d(2031, 1, 16)), isNull);
    });
  });

  group('coupons and interest', () {
    test('a coupon is face x units x rate / coupons a year', () {
      expect(couponAmountMinor(bond()), 80000); // 10 x 1,000 x 8%
      expect(couponAmountMinor(bond(perYear: 2)), 40000);
      expect(couponAmountMinor(bond(perYear: 4)), 20000);
    });

    test('a short first coupon is paid pro rata', () {
      // Issued 15 Apr 2026, yearly coupons on 15 Jan: 270 of 360 days.
      final m = bond(issued: d(2026, 4, 15));
      final dates = couponDates(m);
      expect(dates.first, d(2027, 1, 15));
      expect(couponOnMinor(m, dates.first), 60000);
      expect(couponOnMinor(m, dates[1]), 80000);
      expect(incomeToMaturityMinor(m, d(2026, 4, 15)), 60000 + 4 * 80000);
    });

    test('accrued interest on a 30/360 count', () {
      final m = bond(
        perYear: 2,
        issued: d(2026, 1, 15),
        matures: d(2031, 1, 15),
      );
      expect(accruedInterestMinor(m, d(2026, 1, 15)), 0);
      // 15 Jan to 15 Apr is 90 of 180 days: half of 40,000.
      expect(accruedInterestMinor(m, d(2026, 4, 15)), 20000);
      expect(accruedInterestMinor(m, d(2026, 7, 15)), 40000);
      expect(accruedInterestMinor(m, d(2026, 7, 16)), 222);
      // Before issue nothing has accrued; after maturity neither.
      expect(accruedInterestMinor(m, d(2025, 12, 1)), 0);
      expect(accruedInterestMinor(m, d(2031, 2, 1)), 0);
    });

    test('accrual runs from a mid-period issue date', () {
      final m = bond(issued: d(2026, 4, 15));
      expect(accruedInterestMinor(m, d(2026, 7, 15)), 20000);
    });

    test('income to maturity counts only coupons still to come', () {
      final m = bond(issued: d(2026, 1, 15));
      expect(incomeToMaturityMinor(m, d(2026, 12, 22)), 5 * 80000);
      expect(incomeToMaturityMinor(m, d(2029, 1, 15)), 2 * 80000);
      expect(incomeToMaturityMinor(m, d(2031, 1, 15)), 0);
    });
  });

  group('yield to maturity', () {
    test('5 year 8% yearly bond bought at 96 yields about 9.03%', () {
      final m = bond(
        issued: d(2026, 1, 15),
        price: 96000,
        bought: d(2026, 1, 15),
      );
      expect(yieldToMaturity(m, d(2026, 12, 22)), closeTo(9.0291, 0.05));
    });

    test('10 year 6% half-yearly bond bought at 92 yields about 7.13%', () {
      final m = bond(
        perYear: 2,
        rateBps: 600,
        issued: d(2026, 3, 1),
        matures: d(2036, 3, 1),
        price: 92000,
        bought: d(2026, 3, 1),
      );
      expect(yieldToMaturity(m, d(2026, 3, 1)), closeTo(7.1325, 0.05));
    });

    test('3 year 9% quarterly bond bought at 103 yields about 7.87%', () {
      final m = bond(
        perYear: 4,
        rateBps: 900,
        issued: d(2026, 6, 1),
        matures: d(2029, 6, 1),
        price: 103000,
        bought: d(2026, 6, 1),
      );
      expect(yieldToMaturity(m, d(2026, 6, 1)), closeTo(7.8676, 0.05));
    });

    test('bought at face, the yield is the coupon rate, also mid-period', () {
      final m = bond(
        perYear: 2,
        issued: d(2026, 1, 15),
        price: 100000,
        bought: d(2027, 4, 15),
      );
      expect(yieldToMaturity(m, d(2027, 4, 15)), closeTo(8.0, 0.05));
    });

    test('no purchase price or past maturity gives no yield', () {
      expect(yieldToMaturity(bond(), d(2026, 1, 1)), isNull);
      final m = bond(price: 99000, bought: d(2031, 2, 1));
      expect(yieldToMaturity(m, d(2031, 2, 1)), isNull);
    });
  });

  group('zero-coupon bonds', () {
    final z = bond(
      perYear: 0,
      rateBps: 0,
      issued: d(2026, 1, 15),
      price: 70000,
      bought: d(2026, 1, 15),
    );

    test('no coupons, no accrual, a yearly yield', () {
      expect(couponDates(z), isEmpty);
      expect(nextCoupon(z, d(2026, 6, 1)), isNull);
      expect(couponAmountMinor(z), 0);
      expect(accruedInterestMinor(z, d(2027, 6, 1)), 0);
      expect(incomeToMaturityMinor(z, d(2026, 6, 1)), 0);
      expect(yieldToMaturity(z, d(2026, 6, 1)), closeTo(7.3941, 0.05));
    });

    test('value grows from the price paid to face value', () {
      expect(bondValueMinor(z, d(2026, 1, 15)), closeTo(700000, 2));
      final mid = bondValueMinor(z, d(2028, 7, 15))!;
      expect(mid, greaterThan(700000));
      expect(mid, lessThan(1000000));
      expect(bondValueMinor(z, d(2031, 1, 15)), closeTo(1000000, 2));
      // Without a purchase price it falls back to face value.
      final plain = bond(perYear: 0, rateBps: 0);
      expect(bondValueMinor(plain, d(2027, 1, 1)), 1000000);
    });
  });

  group('value', () {
    test('face x units plus accrued interest', () {
      final m = bond(perYear: 2, issued: d(2026, 1, 15));
      expect(bondValueMinor(m, d(2026, 4, 15)), 1000000 + 20000);
    });

    test('a market price replaces face value', () {
      final m = bond(perYear: 2, issued: d(2026, 1, 15), market: 101250);
      expect(bondValueMinor(m, d(2026, 4, 15)), 1012500 + 20000);
    });

    test('0 after maturity because it was paid back', () {
      final m = bond(issued: d(2026, 1, 15), market: 99000);
      expect(bondValueMinor(m, d(2031, 1, 16)), 0);
      expect(
        holdingValueMinor(
          ManualHolding(id: 'b', kind: 'bond', name: 'Bond', meta: m.toJson()),
          d(2031, 2, 1),
        ),
        0,
      );
    });

    test('gold-linked: grams x gold price plus coupon on face value', () {
      // Sovereign gold bond: 2.5% half-yearly on an issue price of 5,000.
      final m = bond(
        type: BondType.goldLinked,
        face: 500000,
        units: 4,
        rateBps: 250,
        perYear: 2,
        issued: d(2026, 1, 15),
        grams: 1,
      );
      final on = d(2026, 4, 15);
      final accrued = accruedInterestMinor(m, on);
      expect(accrued, 12500); // 4 x 5,000 x 2.5% / 2 x 90/180
      expect(bondValueMinor(m, on, gold24PerGram: 7250.5), 2900200 + accrued);
      // The value moves with the gold price.
      expect(bondValueMinor(m, on, gold24PerGram: 8000), 3200000 + accrued);
      // No gold price: face value.
      expect(bondValueMinor(m, on), 2000000 + accrued);
    });

    test('holdingValueMinor passes the gold price through', () {
      final m = bond(
        type: BondType.goldLinked,
        face: 500000,
        units: 1,
        rateBps: 250,
        perYear: 2,
        issued: d(2026, 1, 15),
        grams: 1,
      );
      final h = ManualHolding(
        id: 'g',
        kind: 'bond',
        name: 'SGB',
        currency: 'INR',
        meta: m.toJson(),
      );
      expect(holdingValueMinor(h, d(2026, 1, 15), gold24PerGram: 7000), 700000);
    });
  });

  group('far maturities (#609)', () {
    const today = CalDate(2026, 12, 22);

    test('a monthly bond maturing in 2110 with no start date', () {
      final m = bond(
        face: 100000,
        units: 10,
        rateBps: 600,
        perYear: 12,
        matures: d(2110, 12, 1),
      );
      expect(nextCoupon(m, today), d(2027, 1, 1));
      // 2027-01 .. 2110-12: 84 years of 12 coupons of AED 50.
      expect(incomeToMaturityMinor(m, today), 1008 * 5000);
      final from = couponDates(m, from: today);
      expect(from.first, d(2027, 1, 1));
      expect(from.last, d(2110, 12, 1));
      expect(from, hasLength(1008));
      // The full schedule still covers today too.
      expect(couponDates(m).where((x) => x >= today), from);
    });

    test('a yearly bond maturing in 2070 with no start date', () {
      final m = bond(matures: d(2070, 6, 30));
      expect(nextCoupon(m, today), d(2027, 6, 30));
      // 2027 .. 2070: 44 coupons of 10 x 1,000 x 8%.
      expect(incomeToMaturityMinor(m, today), 44 * 80000);
      expect(nextCoupon(m, d(2070, 6, 30)), d(2070, 6, 30));
      expect(nextCoupon(m, d(2070, 7, 1)), isNull);
      expect(incomeToMaturityMinor(m, d(2070, 6, 30)), 0);
    });

    test('a start date still bounds a far schedule', () {
      final m = bond(
        perYear: 2,
        bought: d(2060, 3, 1),
        matures: d(2090, 1, 15),
      );
      expect(nextCoupon(m, today), d(2060, 7, 15));
      expect(couponDates(m).first, d(2060, 7, 15));
      expect(couponDates(m, from: today), couponDates(m));
      expect(incomeToMaturityMinor(m, today), 60 * 40000);
    });

    test('yield to maturity on a long bond bought at par is the coupon', () {
      final m = bond(
        perYear: 2,
        price: 100000,
        bought: d(2026, 1, 15),
        matures: d(2100, 1, 15),
      );
      expect(yieldToMaturity(m, today), closeTo(8, 1e-6));
    });
  });
}
