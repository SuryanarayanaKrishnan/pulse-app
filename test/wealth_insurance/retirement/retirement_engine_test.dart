import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_value.dart';
import 'package:pulse/core/engine/holdings/retirement.dart';

RetirementMeta _m(
  RetirementScheme s, {
  int balance = 10000000,
  CalDate balanceOn = const CalDate(2024, 4, 1),
  int? contribution,
  int? rateBps,
  CalDate? openedOn,
  CalDate? maturesOn,
  Map<String, Object?> details = const {},
}) => RetirementMeta(
  scheme: s,
  balanceMinor: balance,
  balanceOn: balanceOn,
  yearlyContributionMinor: contribution,
  rateBps: rateBps,
  openedOn: openedOn,
  maturesOn: maturesOn,
  details: details,
);

void main() {
  group('PPF maturity', () {
    test('15 full financial years after the year of opening', () {
      // Opened in FY 2020-21 (ends 31 Mar 2021): closable from 1 Apr 2036.
      expect(
        ppfMaturity(const CalDate(2020, 6, 10)),
        const CalDate(2036, 4, 1),
      );
      expect(
        ppfMaturity(const CalDate(2021, 2, 15)),
        const CalDate(2036, 4, 1),
      );
      expect(
        ppfMaturity(const CalDate(2021, 3, 31)),
        const CalDate(2036, 4, 1),
      );
      // 1 Apr starts the next financial year.
      expect(ppfMaturity(const CalDate(2021, 4, 1)), const CalDate(2037, 4, 1));
    });

    test('extension blocks add 5 years each', () {
      const opened = CalDate(2020, 6, 10);
      expect(ppfMaturity(opened, extendedBlocks: 1), const CalDate(2041, 4, 1));
      expect(ppfMaturity(opened, extendedBlocks: 2), const CalDate(2046, 4, 1));
      var m = _m(RetirementScheme.ppf, openedOn: opened);
      expect(retirementMaturity(m), const CalDate(2036, 4, 1));
      m = withPpfExtension(m);
      expect(ppfExtendedBlocks(m), 1);
      expect(retirementMaturity(m), const CalDate(2041, 4, 1));
      m = withPpfExtension(withPpfExtension(m), by: -1);
      expect(retirementMaturity(m), const CalDate(2041, 4, 1));
      m = withPpfExtension(m, by: -5);
      expect(ppfExtendedBlocks(m), 0);
      expect(m.details.containsKey('extendedBlocks'), isFalse);
      // Survives a JSON round trip.
      final back = RetirementMeta.fromJson(withPpfExtension(m).toJson())!;
      expect(retirementMaturity(back), const CalDate(2041, 4, 1));
    });

    test('without an opened date the entered maturity is extended', () {
      final m = _m(
        RetirementScheme.ppf,
        maturesOn: const CalDate(2030, 4, 1),
        details: const {'extendedBlocks': 1},
      );
      expect(retirementMaturity(m), const CalDate(2035, 4, 1));
    });

    test('Sukanya matures 21 years after opening', () {
      final m = _m(RetirementScheme.ssy, openedOn: const CalDate(2022, 5, 1));
      expect(retirementMaturity(m), const CalDate(2043, 5, 1));
    });
  });

  group('growth', () {
    // Worked example: INR 1,00,000 on 1 Apr 2024 at 7.1%, adding
    // INR 1,50,000 every year.
    final ppf = _m(RetirementScheme.ppf, contribution: 15000000, rateBps: 710);

    test('balance before or on its date is the typed balance', () {
      expect(retirementValueMinor(ppf, const CalDate(2024, 4, 1)), 10000000);
      expect(retirementValueMinor(ppf, const CalDate(2023, 1, 1)), 10000000);
    });

    test('compounds yearly with the contribution on each anniversary', () {
      // Year 1: 100000 x 1.071 + 150000 = 257100.
      expect(retirementValueMinor(ppf, const CalDate(2025, 4, 1)), 25710000);
      // Year 2: 257100 x 1.071 + 150000 = 425354.10.
      expect(retirementValueMinor(ppf, const CalDate(2026, 4, 1)), 42535410);
    });

    test('part year adds simple interest on the last balance', () {
      // 183 of 365 days after 1 Apr 2025.
      final v = retirementValueMinor(ppf, const CalDate(2025, 10, 1))!;
      expect(v, (25710000 * (1 + 0.071 * 183 / 365)).round());
    });

    test('contributions stop after maturity, interest goes on', () {
      final m = _m(
        RetirementScheme.ppf,
        contribution: 15000000,
        rateBps: 1000,
        maturesOn: const CalDate(2025, 6, 1),
      );
      // 2025-04-01 is before maturity: contribution added.
      expect(retirementValueMinor(m, const CalDate(2025, 4, 1)), 26000000);
      // 2026-04-01 is after maturity: interest only.
      expect(retirementValueMinor(m, const CalDate(2026, 4, 1)), 28600000);
    });

    test('no rate keeps the balance plus contributions', () {
      final m = _m(RetirementScheme.epf, contribution: 1000000);
      expect(retirementValueMinor(m, const CalDate(2026, 6, 1)), 12000000);
    });

    test('projection to maturity uses the same maths', () {
      expect(projectRetirementMinor(ppf, const CalDate(2026, 4, 1)), 42535410);
    });
  });

  group('schemes without growth', () {
    test('NPS keeps the typed balance and has no projection', () {
      final m = _m(RetirementScheme.nps, rateBps: 1000, contribution: 500000);
      expect(retirementValueMinor(m, const CalDate(2030, 1, 1)), 10000000);
      expect(projectRetirementMinor(m, const CalDate(2040, 1, 1)), isNull);
    });

    test('other keeps the typed balance', () {
      final m = _m(RetirementScheme.other, rateBps: 500);
      expect(retirementValueMinor(m, const CalDate(2030, 1, 1)), 10000000);
    });

    test('gratuity without its salary details has no value here', () {
      final m = _m(RetirementScheme.gratuity);
      expect(retirementValueMinor(m, const CalDate(2030, 1, 1)), isNull);
      expect(projectRetirementMinor(m, const CalDate(2030, 1, 1)), isNull);
      expect(needsBalanceUpdate(m, const CalDate(2030, 1, 1)), isFalse);
    });
  });

  test('yearly balance nudge after 12 months', () {
    final m = _m(RetirementScheme.ppf, balanceOn: const CalDate(2025, 12, 22));
    expect(needsBalanceUpdate(m, const CalDate(2026, 6, 1)), isFalse);
    expect(needsBalanceUpdate(m, const CalDate(2026, 12, 22)), isFalse);
    expect(needsBalanceUpdate(m, const CalDate(2026, 12, 23)), isTrue);
  });

  test('suggested rates carry a date', () {
    for (final s in [
      RetirementScheme.ppf,
      RetirementScheme.epf,
      RetirementScheme.ssy,
    ]) {
      final r = suggestedRetirementRates[s]!;
      expect(r.rateBps, greaterThan(0));
      expect(r.publishedOn.year, greaterThanOrEqualTo(2025));
    }
  });

  test('net worth reads the engine value through holdingValueMinor', () {
    final m = _m(RetirementScheme.ppf, contribution: 15000000, rateBps: 710);
    final h = ManualHolding(
      id: 'r1',
      kind: RetirementMeta.kind,
      name: 'PPF',
      currency: 'INR',
      meta: m.toJson(),
    );
    expect(holdingValueMinor(h, const CalDate(2025, 4, 1)), 25710000);
  });
}
