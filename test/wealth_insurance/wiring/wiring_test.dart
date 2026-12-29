import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/gratuity.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/engine/holdings/retirement.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/features/net_worth/wealth_screen.dart';
import 'package:pulse/features/wealth/allocation.dart';
import 'package:pulse/features/wealth/gratuity_providers.dart';

/// The pure parts of the Wealth wiring (#549).
void main() {
  group('allocation slices', () {
    Map<AssetKind, double> all() => {
      for (final (i, k) in AssetKind.values.indexed)
        if (k != AssetKind.liability) k: 1000.0 * (i + 1),
    };

    test('eleven kinds become at most nine distinct slices', () {
      for (final dark in [false, true]) {
        final s = wealthAllocation(all());
        expect(s.length, lessThanOrEqualTo(maxAllocationSlices));
        final colours = allocationColors(s, dark: dark);
        expect(colours.values.toSet(), hasLength(s.length));
      }
    });

    test('retirement and insurance share a slice first', () {
      final s = wealthAllocation(all());
      final merged = s.where((x) => x.label == 'Retirement and insurance');
      expect(merged, hasLength(1));
      expect(merged.single.value, 9000 + 10000);
    });

    test('nothing is lost: the slices add up to the total', () {
      final m = all();
      final total = m.values.fold(0.0, (a, b) => a + b);
      final s = wealthAllocation(m);
      expect(s.fold(0.0, (a, x) => a + x.value), total);
      expect({for (final x in s) ...x.kinds}, m.keys.toSet());
    });

    test('nine kinds or fewer stay one slice each, biggest first', () {
      final s = wealthAllocation({
        AssetKind.cash: 10,
        AssetKind.vehicle: 30,
        AssetKind.retirement: 20,
        AssetKind.insuranceValue: 5,
        AssetKind.liability: 99,
        AssetKind.gold: 0,
      });
      expect(s.map((x) => x.label), [
        'Vehicles',
        'Retirement',
        'Bank and cash',
        'Insurance value',
      ]);
    });

    test('past nine without both, the smallest fold into Other', () {
      final m = all()..remove(AssetKind.insuranceValue);
      final s = wealthAllocation(m);
      expect(s.length, maxAllocationSlices);
      expect(s.last.label, 'Other');
      expect(s.last.kinds, contains(AssetKind.other));
    });
  });

  group('More you can track summary', () {
    test('empty: the old wording, then the new kinds', () {
      expect(
        wealthMoreSummary(upcoming: 0, rules: 0, docs: 0),
        'Gold, funds, stocks, investing plan, papers, cars, deposits, '
        'bonds, retirement, insurance',
      );
    });

    test('kinds with something in them lead, with counts', () {
      expect(
        wealthMoreSummary(
          upcoming: 2,
          rules: 1,
          docs: 0,
          cars: 1,
          deposits: 2,
          policies: 3,
        ),
        '2 coming up · Cars (1), deposits (2), insurance (3), gold, funds, '
        'stocks, investing plan (1), papers, bonds, retirement',
      );
    });
  });

  test('retirement values the gratuity from salary and service', () {
    const today = CalDate(2026, 12, 22);
    final h = gratuityHolding(
      GratuityInput(
        joinedOn: const CalDate(2019, 3, 1),
        basicMonthlyMinor: 1500000,
      ),
      today,
    );
    final m = h.retirement!;
    expect(m.scheme, RetirementScheme.gratuity);
    final v = retirementValueMinor(m, today);
    expect(v, isNotNull);
    expect(v, gratuityValueMinor(m, today));
    expect(v, h.valueMinor);
  });
}
