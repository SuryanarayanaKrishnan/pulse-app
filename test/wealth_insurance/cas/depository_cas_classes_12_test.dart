// Depository CAS parser (#740): classes from the twelfth unseen batch,
// written as fresh variants in new wording: an equity whose issuer's name
// holds the word "BOND" ("BOND AVENUE PAPER MILLS LTD", "SILVER BONDS
// CAPITAL LIMITED"), a row whose own "Type" cell says it is a share, and a
// plain company name whose ISIN code alone looks like a debenture's, next
// to "BHARAT BOND" fund rows across a page break. None of them is a debt
// holding. Guards: a real bond whose name ends on the bond word and a
// year, a "Type: NCD" row, and a plain name under a debt heading or with a
// maturity are still kept. All text is synthetic (made-up issuers,
// ISIN-shaped codes, round numbers).
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/depository_cas.dart';

DepositoryHolding _by(DepositoryCas c, String isin) =>
    c.holdings.singleWhere((h) => h.isin == isin);

String? _iso(CalDate? d) => d?.toString();

const _cdslIssuerNames = '''
Central Depository Services (India) Limited
CONSOLIDATED ACCOUNT STATEMENT
HOLDING STATEMENT AS ON 31-01-2027

BO ID : 1200000000000002   DP : SAMPLE SECURITIES LTD

HOLDINGS
ISIN          ISIN Description                    Current Bal  Frozen Bal  Pledge Bal  Free Bal  Market Price  Value
------------  ----------------------------------  -----------  ----------  ----------  --------  ------------  -----------
INE910AX1011  BOND AVENUE PAPER MILLS LTD         150          0           0           150       420.00        63000.00
INE910BX1022  SILVER BONDS CAPITAL LIMITED        40           0           0           40        1250.00       50000.00
INE910C07033  7.90% SAMPLE POWER LTD BONDS 2031   20           0           0           20        1010.00       20200.00
INE910D08044  SAMPLE HIGHWAYS AUTHORITY BOND 2034 10           0           0           10        1000.00       10000.00
''';

const _pipeType = '''
Central Depository Services (India) Limited
CONSOLIDATED ACCOUNT STATEMENT (CAS)
STATEMENT FOR THE PERIOD FROM 01-01-2027 TO 31-01-2027

BO ID : 1200000000000003   DP : SAMPLE SECURITIES LTD

ISIN | Description | Type | Coupon | Maturity | Qty | Rate | Value
INE920AX1011 | PREMIER BOND HOLDINGS LIMITED | EQ | - | - | 60 | 300.00 | 18,000.00
INE920BX1022 | EXAMPLE CHEMICALS LTD | EQUITY | - | - | 25 | 800.00 | 20,000.00
INE920C07033 | EXAMPLE FINANCE LIMITED | NCD | 8.60% | 15/06/2030 | 12 | 1,005.00 | 12,060.00
INE920D08044 | SAMPLE RURAL BOND SR-III | BOND | 7.45% | 01/02/2032 | 5 | 1,000.00 | 5,000.00
''';

const _isinOnlyPageBreak = '''
Central Depository Services (India) Limited
CONSOLIDATED ACCOUNT STATEMENT (CAS)
HOLDING STATEMENT AS ON 31-01-2027

BO ID : 1200000000000004   DP : SAMPLE SECURITIES LTD

HOLDINGS
ISIN          ISIN Description                            Current Bal  Frozen Bal  Pledge Bal  Free Bal  Market Price  Value
------------  ------------------------------------------  -----------  ----------  ----------  --------  ------------  ------------
INE930A01011  SAMPLE TEXTILES LIMITED                     80           0           0           80        500.00        40000.00
INE930B07022  6.80% SAMPLE HOUSING SEC RED NCD            15           0           0           15        1000.00       15000.00

Page 2 of 3
CDSL Consolidated Account Statement   SAMPLE HOLDER

ISIN          ISIN Description                            Current Bal  Frozen Bal  Pledge Bal  Free Bal  Market Price  Value
------------  ------------------------------------------  -----------  ----------  ----------  --------  ------------  ------------
INF930C01033  BHARAT BOND ETF - APRIL 2032                1000.000     0           0           1000.000  1100.00       1100000.00
INF930D01044  SAMPLE BHARAT BOND FOF - APRIL 2033         200.500      0           0           200.500   12.00         2406.00
INE930E08055  EXAMPLE ELECTRICALS LTD                     30           0           0           30        2000.00       60000.00
INE930F07066  EXAMPLE MACHINE TOOLS LIMITED               45           0           0           45        900.00        40500.00

Page 3 of 3
''';

const _nsdlDebtHeading = '''
NSDL
National Securities Depository Limited
CONSOLIDATED ACCOUNT STATEMENT (CAS)
Statement for the period from 01-Jan-2027 to 31-Jan-2027

NSDL Demat Account
Corporate Bonds
ISIN | Security | Coupon | Maturity | Face Value | No. of Bonds | Market Price | Value
INE940A08011 | EXAMPLE TRANSMISSION LTD | 7.75% | 10-Mar-2031 | 1,000.00 | 20 | 1,002.00 | 20,040.00
''';

const _cdslMaturityCol = '''
Central Depository Services (India) Limited
CONSOLIDATED ACCOUNT STATEMENT (CAS)
STATEMENT FOR THE PERIOD FROM 01-01-2027 TO 31-01-2027

ISIN | Description | Coupon | Maturity | Qty | Rate | Value
INE950A07011 | EXAMPLE INFRASTRUCTURE LIMITED | - | 20/09/2029 | 8 | 1,000.00 | 8,000.00
INE950BX1022 | BOND LANE FOODS LTD | - | - | 30 | 150.00 | 4,500.00
''';

void main() {
  group('"BOND" inside an equity issuer\'s name', () {
    final cas = parseDepositoryCas(_cdslIssuerNames);

    test('"BOND AVENUE ... LTD", "SILVER BONDS CAPITAL LIMITED" skipped', () {
      final isins = cas.holdings.map((h) => h.isin).toSet();
      expect(isins.contains('INE910AX1011'), isFalse);
      expect(isins.contains('INE910BX1022'), isFalse);
      expect(cas.skippedEquities, 2);
    });

    test('guard: names that end on the bond word and a year are bonds', () {
      final a = _by(cas, 'INE910C07033');
      expect(a.security, DebtSecurity.corporateBond);
      expect(a.couponBps, 790);
      expect(a.maturityYear, 2031);
      expect(a.valueMinor, 2020000);
      final b = _by(cas, 'INE910D08044');
      expect(b.security, DebtSecurity.corporateBond);
      expect(b.maturityYear, 2034);
      expect(b.units, 10);
      expect(cas.holdings.length, 2);
      expect(cas.warnings, isEmpty);
    });
  });

  group('a row\'s own "Type" cell', () {
    final cas = parseDepositoryCas(_pipeType);

    test('"EQ" and "EQUITY" rows are shares, a bond word in the name too', () {
      final isins = cas.holdings.map((h) => h.isin).toSet();
      expect(isins.contains('INE920AX1011'), isFalse);
      expect(isins.contains('INE920BX1022'), isFalse);
      expect(cas.skippedEquities, 2);
    });

    test('guard: "NCD" and "BOND" type rows are kept with their figures', () {
      final n = _by(cas, 'INE920C07033');
      expect(n.security, DebtSecurity.corporateBond);
      expect(n.couponBps, 860);
      expect(_iso(n.maturesOn), '2030-06-15');
      expect(n.units, 12);
      expect(n.valueMinor, 1206000);
      final b = _by(cas, 'INE920D08044');
      expect(b.security, DebtSecurity.corporateBond);
      expect(b.couponBps, 745);
      expect(_iso(b.maturesOn), '2032-02-01');
      expect(cas.holdings.length, 2);
    });
  });

  group('a plain name whose ISIN code alone looks like a debenture\'s', () {
    final cas = parseDepositoryCas(_isinOnlyPageBreak);

    test('is not kept, beside "BHARAT BOND" funds after a page break', () {
      final isins = cas.holdings.map((h) => h.isin).toSet();
      expect(isins.contains('INE930E08055'), isFalse);
      expect(isins.contains('INE930F07066'), isFalse);
      expect(cas.skippedFunds, 2);
      expect(cas.skippedEquities, 3);
    });

    test('guard: the real NCD on the first page is kept', () {
      final h = _by(cas, 'INE930B07022');
      expect(h.security, DebtSecurity.corporateBond);
      expect(h.couponBps, 680);
      expect(h.units, 15);
      expect(h.valueMinor, 1500000);
      expect(cas.holdings.length, 1);
    });

    test('guard: the same plain name under a "Corporate Bonds" heading', () {
      final c = parseDepositoryCas(_nsdlDebtHeading);
      final h = _by(c, 'INE940A08011');
      expect(h.security, DebtSecurity.corporateBond);
      expect(h.couponBps, 775);
      expect(_iso(h.maturesOn), '2031-03-10');
      expect(h.faceValueMinor, 100000);
    });

    test('guard: a plain name with a maturity date is kept; an equity with '
        '"BOND" in its name beside it is not', () {
      final c = parseDepositoryCas(_cdslMaturityCol);
      final h = _by(c, 'INE950A07011');
      expect(h.security, DebtSecurity.corporateBond);
      expect(_iso(h.maturesOn), '2029-09-20');
      expect(h.units, 8);
      expect(c.holdings.length, 1);
      expect(c.skippedEquities, 1);
    });
  });
}
