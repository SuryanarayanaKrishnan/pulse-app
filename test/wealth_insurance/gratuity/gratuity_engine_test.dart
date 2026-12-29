import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/gratuity.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/features/wealth/gratuity_providers.dart';

const _basic = 1000000; // AED 10,000 a month
const _on = CalDate(2026, 12, 22);

RetirementMeta _meta(Map<String, Object?> details) => RetirementMeta(
  scheme: RetirementScheme.gratuity,
  balanceMinor: 0,
  balanceOn: _on,
  details: details,
);

int? _value(String joined, {int basic = _basic, int? unpaid}) =>
    gratuityValueMinor(
      _meta({
        GratuityKeys.joinedOn: joined,
        GratuityKeys.basicMonthlyMinor: basic,
        GratuityKeys.unpaidLeaveDays: ?unpaid,
      }),
      _on,
    );

void main() {
  group('gratuity formula', () {
    test('nothing before one full year', () {
      expect(_value('2026-01-01'), 0);
      expect(_value('2025-12-23'), 0);
      final e = gratuityEstimate(
        _meta({
          GratuityKeys.joinedOn: '2026-01-01',
          GratuityKeys.basicMonthlyMinor: _basic,
        }),
        _on,
      )!;
      expect(e.beforeFirstYear, isTrue);
    });

    test('one year is 21 days of basic pay', () {
      expect(_value('2025-12-22'), 700000);
    });

    test('3 years is 63 days', () {
      expect(_value('2023-12-22'), 2100000);
    });

    test('5 years is 105 days', () {
      expect(_value('2021-12-22'), 3500000);
    });

    test('8 years is 105 + 90 days', () {
      expect(_value('2018-12-22'), 6500000);
    });

    test('cap: never more than 2 years of basic pay', () {
      // 30 years would be 105 + 750 = 855 days, over the 720 day cap.
      final e = gratuityEstimate(
        _meta({
          GratuityKeys.joinedOn: '1996-12-22',
          GratuityKeys.basicMonthlyMinor: _basic,
        }),
        _on,
      )!;
      expect(e.valueMinor, 24 * _basic);
      expect(e.capped, isTrue);
      // 25 years is 105 + 600 = 705 days, just under the cap.
      expect(_value('2001-12-22'), 23500000);
    });

    test('part year counts pro rata', () {
      // 3 years and 183 of 365 days.
      final years = 3 + 183 / 365;
      expect(
        serviceYears(const CalDate(2023, 6, 22), _on),
        closeTo(years, 1e-9),
      );
      expect(_value('2023-06-22'), (_basic * years * 21 / 30).round());
      // 6.5 years crosses the 5 year step: 105 + 1.5 x 30 days.
      final y2 = serviceYears(const CalDate(2020, 6, 22), _on);
      expect(
        _value('2020-06-22'),
        (_basic * (5 * 21 + (y2 - 5) * 30) / 30).round(),
      );
    });

    test('unpaid leave does not count as service', () {
      expect(_value('2025-12-22', unpaid: 1), 0);
      expect(_value('2023-12-22', unpaid: 10)!, lessThan(2100000));
    });

    test('29 Feb joiner reaches a year on 28 Feb', () {
      expect(
        serviceYears(const CalDate(2024, 2, 29), const CalDate(2025, 2, 28)),
        1,
      );
    });

    test('employer scheme balance replaces the formula', () {
      final m = _meta({
        GratuityKeys.joinedOn: '2018-12-22',
        GratuityKeys.basicMonthlyMinor: _basic,
        GratuityKeys.schemeBalanceMinor: 4321000,
      });
      expect(gratuityValueMinor(m, _on), 4321000);
      expect(gratuityEstimate(m, _on)!.fromScheme, isTrue);
      // Scheme alone, no salary or date.
      expect(
        gratuityValueMinor(_meta({GratuityKeys.schemeBalanceMinor: 5000}), _on),
        5000,
      );
    });

    test('null without the inputs', () {
      expect(gratuityValueMinor(_meta({}), _on), isNull);
      expect(
        gratuityValueMinor(_meta({GratuityKeys.joinedOn: '2020-01-01'}), _on),
        isNull,
      );
      expect(
        gratuityValueMinor(
          _meta({GratuityKeys.basicMonthlyMinor: _basic}),
          _on,
        ),
        isNull,
      );
    });
  });

  test('saved as a retirement holding, scheme gratuity, in AED', () {
    final h = gratuityHolding(
      const GratuityInput(
        joinedOn: CalDate(2021, 12, 22),
        basicMonthlyMinor: _basic,
        employer: 'Example Co',
      ),
      _on,
    );
    expect(h.kind, 'retirement');
    expect(h.currency, 'AED');
    expect(h.valueMinor, 3500000);
    final m = h.retirement!;
    expect(m.scheme, RetirementScheme.gratuity);
    expect(m.provider, 'Example Co');
    expect(gratuityValueMinor(m, _on), 3500000);
    final back = GratuityInput.of(h)!;
    expect(back.joinedOn, const CalDate(2021, 12, 22));
    expect(back.basicMonthlyMinor, _basic);
    expect(back.schemeBalanceMinor, isNull);
  });
}
