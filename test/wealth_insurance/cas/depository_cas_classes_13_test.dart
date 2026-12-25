// Depository CAS parser (#741): classes from the thirteenth unseen batch,
// written as fresh variants in new wording: pipe exports that leave empty
// cells in place ("GSEC||2035-04-22|100.00"), with government securities,
// T-bills and gold bonds beside corporate bonds, ISO yyyy-mm-dd maturity
// columns and a "Holdings as on: DATE" statement date; and CDSL names that
// print the maturity year right after the coupon ("ISSUER 8.95% 2030
// SR-3"). Guards: equities and funds in the same export stay out, a year
// before the statement or a bond word between coupon and year is no
// maturity, and a financial year ("2027-28") is no ISO date. All text is
// synthetic (made-up issuers, ISIN-shaped codes, round numbers).
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/depository_cas.dart';

DepositoryHolding _by(DepositoryCas c, String isin) =>
    c.holdings.singleWhere((h) => h.isin == isin);

String? _iso(CalDate? d) => d?.toString();

const _pipeEmptyCells = r'''
NSDL CAS - holdings download
Investor: Test Investor
Holdings as on: 31-Jan-2027

ISIN|Security Name|Type|Coupon %|Maturity|Face Value|Quantity|Price|Market Value
IN0029990011|GOI FRB 2035|GSEC||2035-04-22|100.00|1500|100.50|150750.00
IN0029990022|SGB 2.50% 2032 SR-II|SGB|2.50|2032-02-14||12|13100.00|157200.00
IN1029990033|7.40% TAMIL NADU SDL 2037|GSEC|7.40|2037-09-30|100.00|900|102.00|91800.00
INE999X07044|SAMPLE CAPITAL LTD 8.40% 2031 SR-2|BOND|8.40|2031-07-15|1000.00|25|1005.00|25125.00
INE999Y01055|SAMPLE MOTORS LIMITED|EQ|||10.00|40|900.00|36000.00
INF999Z01066|SAMPLE LIQUID FUND - DIRECT|MF|||||120.500|2000.00|241000.00

Records: 6
''';

const _pipeLeadingBars = r'''
CDSL holdings export
Holdings as of : 28-02-2027
| ISIN | Security | Type | Coupon | Maturity Date | FV | Qty | Rate | Value |
| IN0029990077 | 364 DTB 14MAY27 | TBILL | | 2027-05-14 | 100.00 | 300 | 98.80 | 29640.00 |
| IN0029990088 | 2.50% SOVEREIGN GOLD BOND 2031 SR IV | SGB | 2.50 | 2031-11-02 | | 7 | 13000.00 | 91000.00 |
| INE999W08099 | DEMO FINANCE LIMITED 9.10% 2029 SR-4 | NCD | 9.10 | 2029-03-31 | 1000.00 | 10 | 1010.00 | 10100.00 |
''';

const _couponYear = r'''
Central Depository Services (India) Limited
CONSOLIDATED ACCOUNT STATEMENT
HOLDING STATEMENT AS ON 31-01-2027
ISIN          Security                                    Current Bal  Frozen Bal  Pledge Bal  Market Price  Value
INE999V08011  SAMPLE HOUSING FINANCE 8.95% 2030 SR-3          50.000      0.000       0.000     1,010.00    50,500.00
INE999U07022  DEMO LEASING LTD 9.25% 2029 SERIES 7            20.000      0.000       0.000     1,000.00    20,000.00
INE999T07033  ORBIT DEMO LTD 9.75% 2023 SR-IV                 10.000      0.000       0.000     1,000.00    10,000.00
INE999S07044  ACME CREDIT LTD 8.10% NCD 2024 SR-II            10.000      0.000       0.000     1,000.00    10,000.00
''';

void main() {
  group('pipe exports with empty cells kept in place', () {
    final cas = parseDepositoryCas(_pipeEmptyCells);

    test('"Holdings as on: DATE" dates the statement', () {
      expect(_iso(cas.statementDate), '2027-01-31');
    });

    test('a G-sec with no coupon cell: units, value, face, ISO maturity', () {
      final h = _by(cas, 'IN0029990011');
      expect(h.security, DebtSecurity.government);
      expect(h.units, 1500);
      expect(h.valueMinor, 15075000);
      expect(h.faceValueMinor, 10000);
      expect(_iso(h.maturesOn), '2035-04-22');
    });

    test('a gold bond with no face value cell', () {
      final h = _by(cas, 'IN0029990022');
      expect(h.security, DebtSecurity.goldBond);
      expect(h.units, 12);
      expect(h.valueMinor, 15720000);
      expect(h.couponBps, 250);
      expect(_iso(h.maturesOn), '2032-02-14');
    });

    test('an SDL and a corporate bond read by their ISO maturity', () {
      expect(_iso(_by(cas, 'IN1029990033').maturesOn), '2037-09-30');
      final b = _by(cas, 'INE999X07044');
      expect(b.security, DebtSecurity.corporateBond);
      expect(b.couponBps, 840);
      expect(b.faceValueMinor, 100000);
      expect(_iso(b.maturesOn), '2031-07-15');
    });

    test('guard: the equity and the fund rows are not reported', () {
      expect(cas.holdings.length, 4);
      expect(cas.skippedEquities, 1);
      expect(cas.skippedFunds, 1);
    });
  });

  group('pipe exports with bars at both ends and "as of :"', () {
    final cas = parseDepositoryCas(_pipeLeadingBars);

    test('statement date with a spaced colon', () {
      expect(_iso(cas.statementDate), '2027-02-28');
    });

    test('a T-bill, a gold bond and an NCD with empty cells', () {
      final t = _by(cas, 'IN0029990077');
      expect(t.security, DebtSecurity.government);
      expect(t.units, 300);
      expect(t.valueMinor, 2964000);
      expect(_iso(t.maturesOn), '2027-05-14');
      final g = _by(cas, 'IN0029990088');
      expect(g.security, DebtSecurity.goldBond);
      expect(g.units, 7);
      expect(g.valueMinor, 9100000);
      expect(_iso(g.maturesOn), '2031-11-02');
      final n = _by(cas, 'INE999W08099');
      expect(n.couponBps, 910);
      expect(_iso(n.maturesOn), '2029-03-31');
    });
  });

  group('maturity year right after the coupon', () {
    final cas = parseDepositoryCas(_couponYear);

    test('"8.95% 2030 SR-3" and "9.25% 2029 SERIES 7"', () {
      expect(_by(cas, 'INE999V08011').maturityYear, 2030);
      expect(_by(cas, 'INE999U07022').maturityYear, 2029);
    });

    test('guard: a year before the statement is no maturity', () {
      expect(_by(cas, 'INE999T07033').maturityYear, isNull);
      expect(_by(cas, 'INE999T07033').maturesOn, isNull);
    });

    test('guard: a bond word between the coupon and the year', () {
      expect(_by(cas, 'INE999S07044').maturityYear, isNull);
    });
  });

  group('guard: a financial year is no ISO date', () {
    test('"SERIES 2027-28" in a pipe name gives no maturity date', () {
      final cas = parseDepositoryCas(
        'CDSL holdings export\n'
        'Holdings as on: 31-01-2027\n'
        'ISIN|Security Name|Type|Face Value|Quantity|Price|Market Value\n'
        'INE999R07055|DEMO INFRA LTD BONDS SERIES 2027-28|BOND|1000.00|5|'
        '1000.00|5000.00\n',
      );
      final h = _by(cas, 'INE999R07055');
      expect(h.maturesOn, isNull);
    });
  });
}
