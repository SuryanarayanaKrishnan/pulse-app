import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/deposits.dart';
import 'package:pulse/core/engine/holdings/holding_value.dart';

// Worked examples, checked by hand and with exact fractions:
// value = P x (1 + r/n)^k x (1 + r x brokenDays / 365), rounded half to even.
const _p = 10000000; // 100,000.00 in paise or fils

DepositMeta _fd({
  int principal = _p,
  int bps = 700,
  CalDate start = const CalDate(2025, 4, 1),
  CalDate end = const CalDate(2026, 4, 1),
  Compounding c = Compounding.quarterly,
  DepositPayout payout = DepositPayout.cumulative,
}) => DepositMeta(
  bank: 'Bank',
  principalMinor: principal,
  rateBps: bps,
  startOn: start,
  maturesOn: end,
  compounding: c,
  payout: payout,
);

void main() {
  group('maturity value per compounding mode', () {
    test('quarterly, 7% for 1 year: 100,000 grows to 107,185.90', () {
      // 1.0175^4 = 1.0718590313...
      expect(depositMaturityValueMinor(_fd()), 10718590);
    });

    test('monthly, 6% for 1 year: 1.005^12', () {
      expect(
        depositMaturityValueMinor(_fd(bps: 600, c: Compounding.monthly)),
        10616778,
      );
    });

    test('half-yearly, 8% for 1 year: 1.04^2 = 1.0816', () {
      expect(
        depositMaturityValueMinor(_fd(bps: 800, c: Compounding.halfYearly)),
        10816000,
      );
    });

    test('yearly, 8% for 2 years: 1.08^2 = 1.1664', () {
      expect(
        depositMaturityValueMinor(
          _fd(bps: 800, c: Compounding.yearly, end: const CalDate(2027, 4, 1)),
        ),
        11664000,
      );
    });

    test('at maturity (UAE style), AED 50,000 at 4.5% for 181 days', () {
      // 5,000,000 x 0.045 x 181 / 365 = 111,575.34 fils of interest.
      final m = _fd(
        principal: 5000000,
        bps: 450,
        start: const CalDate(2026, 1, 1),
        end: const CalDate(2026, 7, 1),
        c: Compounding.atMaturity,
      );
      expect(depositMaturityValueMinor(m), 5111575);
      expect(interestEarnedMinor(m, m.startOn, m.maturesOn), 111575);
    });

    test('15 months quarterly: five whole quarters', () {
      expect(
        depositMaturityValueMinor(_fd(end: const CalDate(2026, 7, 1))),
        10906166,
      );
    });
  });

  group('value on a date', () {
    test('broken period earns simple interest on actual days', () {
      // One quarter to 1 Jul, then 31 days simple to 1 Aug.
      expect(depositValueMinor(_fd(), const CalDate(2025, 8, 1)), 10235492);
    });

    test('monthly periods clamp to the end of a short month', () {
      // 31 Jan + 1 month is 28 Feb; 15 days simple to 15 Mar.
      expect(
        depositAddMonths(const CalDate(2025, 1, 31), 1),
        const CalDate(2025, 2, 28),
      );
      expect(
        depositValueMinor(
          _fd(
            bps: 600,
            c: Compounding.monthly,
            start: const CalDate(2025, 1, 31),
            end: const CalDate(2026, 1, 31),
          ),
          const CalDate(2025, 3, 15),
        ),
        10074781,
      );
    });

    test('before the start it is the principal', () {
      expect(depositValueMinor(_fd(), const CalDate(2024, 1, 1)), _p);
      expect(depositValueMinor(_fd(), const CalDate(2025, 4, 1)), _p);
    });

    test('after maturity it stops growing', () {
      expect(depositValueMinor(_fd(), const CalDate(2030, 1, 1)), 10718590);
    });

    test('rounds half to even only at the end', () {
      // 100,000 x 1.0175^2 = 103,530.625 -> 10,353,062.5 paise -> 10,353,062.
      final m = _fd(
        start: const CalDate(2025, 10, 1),
        end: const CalDate(2026, 10, 1),
      );
      expect(depositValueMinor(m, const CalDate(2026, 4, 1)), 10353062);
    });

    test('net worth uses the engine through holdingValueMinor', () {
      final h = ManualHolding(
        id: 'x',
        kind: DepositMeta.kind,
        name: 'FD',
        currency: 'INR',
        valueMinor: 1,
        meta: _fd().toJson(),
      );
      expect(holdingValueMinor(h, const CalDate(2026, 5, 1)), 10718590);
    });
  });

  group('periodic payout', () {
    final m = _fd(
      bps: 725,
      payout: DepositPayout.periodic,
      start: const CalDate(2025, 10, 1),
      end: const CalDate(2026, 10, 1),
    );

    test('the value stays the principal', () {
      expect(depositValueMinor(m, const CalDate(2026, 6, 1)), _p);
      expect(depositMaturityValueMinor(m), _p);
    });

    test('interest paid out is simple, on actual days', () {
      // 182 days from 1 Oct 2025 to 1 Apr 2026 at 7.25%.
      expect(
        interestEarnedMinor(m, m.startOn, const CalDate(2026, 4, 1)),
        361507,
      );
      // A full year at 7% is exactly 7,000.00.
      final y = _fd(payout: DepositPayout.periodic);
      expect(interestEarnedMinor(y, y.startOn, y.maturesOn), 700000);
    });

    test('financial years add up to the whole', () {
      final total = interestEarnedMinor(m, m.startOn, m.maturesOn);
      expect(
        indiaFyInterestMinor(m, 2025) + indiaFyInterestMinor(m, 2026),
        total,
      );
    });
  });

  group('India financial year split', () {
    final m = _fd(
      start: const CalDate(2025, 10, 1),
      end: const CalDate(2026, 10, 1),
    );

    test('interest is split at 1 April', () {
      expect(indiaFyInterestMinor(m, 2025), 353062);
      expect(indiaFyInterestMinor(m, 2026), 365528);
      expect(
        indiaFyInterestMinor(m, 2025) + indiaFyInterestMinor(m, 2026),
        depositMaturityValueMinor(m) - _p,
      );
    });

    test('years outside the deposit earn nothing', () {
      expect(indiaFyInterestMinor(m, 2024), 0);
      expect(indiaFyInterestMinor(m, 2027), 0);
    });

    test('which year a date falls in', () {
      expect(indiaFyStartYear(const CalDate(2026, 3, 31)), 2025);
      expect(indiaFyStartYear(const CalDate(2026, 4, 1)), 2026);
    });
  });

  group('helpers', () {
    test('whole months between two dates', () {
      expect(
        wholeMonthsBetween(
          const CalDate(2025, 4, 1),
          const CalDate(2026, 4, 1),
        ),
        12,
      );
      expect(
        wholeMonthsBetween(
          const CalDate(2025, 1, 31),
          const CalDate(2025, 2, 28),
        ),
        1,
      );
      expect(
        wholeMonthsBetween(
          const CalDate(2025, 4, 1),
          const CalDate(2025, 4, 20),
        ),
        isNull,
      );
    });

    test('interest earned between dates is the value difference', () {
      final m = _fd();
      expect(
        interestEarnedMinor(
          m,
          const CalDate(2025, 4, 1),
          const CalDate(2025, 8, 1),
        ),
        235492,
      );
      expect(
        interestEarnedMinor(
          m,
          const CalDate(2025, 8, 1),
          const CalDate(2025, 4, 1),
        ),
        0,
      );
    });
  });
}
