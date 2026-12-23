// Depository CAS parser (#643): classes from the fourth unseen batch,
// written as fresh variants in new wording: a face value written inside a
// CDSL description, "PERP" and crore / lakh face values, fixed-width rows
// read by their column names (with no price column), and sovereign gold
// bond rows with a "-" face value. Each class has an overreach guard. All
// text is synthetic (made-up issuers, ISIN-shaped codes, round numbers).
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/depository_cas.dart';

DepositoryHolding _by(DepositoryCas c, String isin) =>
    c.holdings.singleWhere((h) => h.isin == isin);

const _cdslHead = '''
CDSL - Central Depository Services (India) Limited
Consolidated Account Statement
Statement for the period 01-12-2026 to 31-12-2026
HOLDING STATEMENT AS ON 31-12-2026
''';

const _nsdlHead = '''
NSDL Consolidated Account Statement
Statement for the period 01-12-2026 to 31-12-2026
''';

void main() {
  group('face value inside a CDSL description', () {
    test('wide-gap "Curr. Bal" table: FV, coupon and date from the name', () {
      final cas = parseDepositoryCas(
        '$_cdslHead'
        'ISIN          Security Description                          '
        'Curr. Bal   Free Bal   Rate       Value (₹)\n'
        'INE111A07ZZ1  EXAMPLE LEASING LTD 8.85% NCD 20AUG2029 FV 500   '
        '40.000      40.000     502.50     20,100.00\n'
        'INE222B01YY2  EXAMPLE FOODS LTD EQUITY SHARES FV RS 2          '
        '10.000      10.000     1,200.00   12,000.00\n',
      );
      final b = _by(cas, 'INE111A07ZZ1');
      expect(b.security, DebtSecurity.corporateBond);
      expect(b.faceValueMinor, 50000);
      expect(b.couponBps, 885);
      expect(b.maturesOn, const CalDate(2029, 8, 20));
      expect(b.units, 40);
      expect(b.marketPriceMinor, 50250);
      expect(b.valueMinor, 2010000);
      // Guard: the shares stay skipped, whatever their face value.
      expect(cas.holdings, hasLength(1));
      expect(cas.skippedEquities, 1);
    });

    test('single-spaced "Curr. Bal" heading reads as a CDSL table', () {
      final cas = parseDepositoryCas(
        '$_cdslHead'
        'ISIN Security Curr. Bal Free Bal Market Price Value\n'
        'INE333C07XX3 DEMO FINCORP LTD 9.40% NCD 05MAR2028 FV 1000 '
        '8.000 8.000 1,004.00 8,032.00\n',
      );
      final b = _by(cas, 'INE333C07XX3');
      expect(b.faceValueMinor, 100000);
      expect(b.units, 8, reason: 'never the 1000 of the face value');
      expect(b.valueMinor, 803200);
    });
  });

  group('perpetual bonds and crore / lakh face values', () {
    test('"PERP" is perpetual and "FV 1 CR" is one crore', () {
      final cas = parseDepositoryCas(
        '$_cdslHead'
        'ISIN | Security | Current Bal | Free Bal | Market Price | Value\n'
        'INE444D08WW4 | DEMO BANK 8.75% PERP BASEL III AT1 FV 1 CR | 2.000 | '
        '2.000 | 1,01,00,000.00 | 2,02,00,000.00\n'
        'INE555E08VV5 | DEMO HOUSING 9.00% NCD 10JAN2031 FV 10 L | 3.000 | '
        '3.000 | 10,05,000.00 | 30,15,000.00\n',
      );
      final p = _by(cas, 'INE444D08WW4');
      expect(p.perpetual, isTrue);
      expect(p.maturesOn, isNull);
      expect(p.faceValueMinor, 1000000000);
      expect(p.couponBps, 875);
      expect(bondMetaFromHolding(p)!.maturesOn, perpetualMaturity);
      final l = _by(cas, 'INE555E08VV5');
      expect(l.faceValueMinor, 100000000);
      expect(l.perpetual, isFalse);
      expect(l.maturesOn, const CalDate(2031, 1, 10));
    });

    test('guard: a name that only starts with PERP is not perpetual', () {
      final cas = parseDepositoryCas(
        '$_cdslHead'
        'ISIN | Security | Current Bal | Free Bal | Market Price | Value\n'
        'INE666F07UU6 | PERPLEX CAPITAL 9.10% NCD 15JUL2030 FV 1000 | '
        '5.000 | 5.000 | 1,000.00 | 5,000.00\n',
      );
      final b = _by(cas, 'INE666F07UU6');
      expect(b.perpetual, isFalse);
      expect(b.maturesOn, const CalDate(2030, 7, 15));
      expect(b.faceValueMinor, 100000, reason: 'FV 1000, no crore scale');
    });
  });

  group('fixed-width rows with no price column', () {
    test('wide gaps: coupon, maturity, FV, units and value by heading', () {
      final cas = parseDepositoryCas(
        '$_nsdlHead'
        'Debt Securities\n'
        'ISIN          Issuer                          Coupon   Maturity     '
        'FV         Units   Market Value\n'
        'INE777G07TT7  EXAMPLE POWER FINANCE LTD       8.20%    01/02/2033   '
        '1,000.00   120     1,23,600.00\n'
        '              SERIES 41 TAXABLE BONDS\n',
      );
      final b = _by(cas, 'INE777G07TT7');
      expect(b.units, 120, reason: 'the FV column is never the units');
      expect(b.faceValueMinor, 100000);
      expect(b.couponBps, 820);
      expect(b.maturesOn, const CalDate(2033, 2, 1));
      expect(b.valueMinor, 12360000);
      expect(b.marketPriceMinor, isNull);
      expect(b.name, contains('TAXABLE BONDS'));
    });

    test('single spaces: the heading is read phrase by phrase', () {
      final cas = parseDepositoryCas(
        '$_nsdlHead'
        'Debt Securities\n'
        'ISIN Description Coupon Maturity Face Value Units Market Value\n'
        'INE888H07SS8 EXAMPLE INFRA LTD NCD 9.05% 30-Sep-2030 1,000.00 '
        '45 45,900.00\n',
      );
      final b = _by(cas, 'INE888H07SS8');
      expect(b.units, 45);
      expect(b.faceValueMinor, 100000);
      expect(b.couponBps, 905);
      expect(b.maturesOn, const CalDate(2030, 9, 30));
      expect(b.valueMinor, 4590000);
    });

    test('guard: an equity table below stays skipped', () {
      final cas = parseDepositoryCas(
        '$_nsdlHead'
        'Debt Securities\n'
        'ISIN          Issuer                  Coupon   Maturity     FV    '
        '      Units   Market Value\n'
        'INE777G07TT8  EXAMPLE GRID LTD        7.90%    01/02/2032   '
        '1,000.00   10      10,050.00\n'
        '\n'
        'Equity\n'
        'ISIN          Company              Qty     Value\n'
        'INE999J01RR9  EXAMPLE MOTORS LTD   25      61,250.00\n',
      );
      expect(cas.holdings.map((h) => h.isin), ['INE777G07TT8']);
      expect(cas.skippedEquities, 1);
    });
  });

  group('sovereign gold bonds with a "-" face value', () {
    test('full wording, series and financial year, maturity column', () {
      final cas = parseDepositoryCas(
        '$_nsdlHead'
        'Debt Securities\n'
        'ISIN          Description                            Coupon   '
        'Maturity     FV       Units   Market Value\n'
        'IN0099887766  SOVEREIGN GOLD BOND 2.50% SR IV 2025-26   2.50%    '
        '20/02/2033   -        15      1,15,500.00\n',
      );
      final g = _by(cas, 'IN0099887766');
      expect(g.security, DebtSecurity.goldBond);
      expect(g.units, 15);
      expect(g.valueMinor, 11550000);
      expect(g.couponBps, 250);
      expect(g.maturesOn, const CalDate(2033, 2, 20));
      expect(g.faceValueMinor, isNull, reason: '"-" is an empty cell');
    });

    test('guard: a "-" in the units column never reads as a holding', () {
      final cas = parseDepositoryCas(
        '$_nsdlHead'
        'Debt Securities\n'
        'ISIN          Description                            Coupon   '
        'Maturity     FV       Units   Market Value\n'
        'IN0099887767  SOVEREIGN GOLD BOND 2.50% SR V 2025-26    2.50%    '
        '20/03/2033   -        -       1,15,500.00\n',
      );
      expect(cas.holdings.where((h) => h.isin == 'IN0099887767'), isEmpty);
    });
  });
}
