import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/bonds.dart';
import 'package:pulse/core/engine/holdings/depreciation.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/engine/networth.dart';

import 'messy_kit.dart';

/// The engines under the messy data the sweep shows: a bond that matures
/// far in the future, a car bought after today, and one holding worth more
/// than AED 92 billion in net worth.
const _today = CalDate(2026, 12, 22);

void _check(List<String> problems) {
  final (fresh, known) = splitKnown(problems);
  // ignore: avoid_print
  if (known.isNotEmpty) print('KNOWN:\n${known.join('\n')}');
  expect(fresh, isEmpty, reason: fresh.join('\n'));
}

void main() {
  test('a monthly bond maturing in 2110 pays its next coupon next month', () {
    final m = BondMeta(
      faceValueMinor: 100000,
      units: 10,
      couponRateBps: 600,
      couponsPerYear: 12,
      maturesOn: const CalDate(2110, 12, 1),
    );
    final problems = <String>[];
    final next = nextCoupon(m, _today);
    if (next != const CalDate(2027, 1, 1)) {
      problems.add(
        'bond engine: next coupon of a monthly bond maturing 2110-12-01 is '
        '$next, not 2027-01-01 (coupon dates stop 40 years before maturity)',
      );
    }
    // 1,008 monthly coupons of AED 50 are still to come.
    final income = incomeToMaturityMinor(m, _today);
    if (income != 1008 * 5000) {
      problems.add(
        'bond engine: income to maturity of that bond is $income fils, '
        'not ${1008 * 5000} (coupons before 2070 missing)',
      );
    }
    _check(problems);
  });

  test('a car bought after today is worth what was paid, never more', () {
    final m = VehicleMeta(
      purchasePriceMinor: 15000000,
      purchasedOn: const CalDate(2028, 6, 1),
    );
    expect(vehicleValueMinor(m, _today), 15000000);
    final zero = VehicleMeta(
      purchasePriceMinor: 0,
      purchasedOn: const CalDate(2020, 1, 1),
      yearlyRatePct: 99,
    );
    expect(vehicleValueMinor(zero, _today), 0);
  });

  test('net worth adds a holding of AED 10 trillion exactly', () {
    const big = 1000000000000000; // AED 10 trillion in fils.
    final r = computeNetWorth([const AssetInput('asset', 'AED', big)], []);
    final problems = <String>[];
    if (r.totalAssetsMinor != big) {
      problems.add(
        'net worth: Total worth reads ${r.totalAssetsMinor} fils for one '
        'holding of $big (convertMinor overflows past int64)',
      );
    }
    _check(problems);
  });
}
