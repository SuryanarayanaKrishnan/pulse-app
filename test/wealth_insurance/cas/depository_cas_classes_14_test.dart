// Depository CAS parser (#745): classes from the fourteenth unseen batch,
// written as fresh variants in new wording: semicolon separated exports
// with empty cells kept in place (a trailing empty maturity included);
// PDF text printed value first ("Market Value  Units  Price  ISIN  Security
// Name") with names wrapped onto the next line; key/value blocks whose
// labels carry a unit in brackets ("Value (Rs.)", "Coupon (%)") and keep
// the heading they sit under; one-line rows with colon-less "Cpn 7.25%" and
// "Mat 15 Aug 2035" cells; and a maturity date wrapped alone onto the line
// under a bond's name. Guards: equities and funds in each layout stay out,
// a key/value block under an equity heading is no bond, a note full of
// semicolons is no row, and a date line under a share is no maturity. All
// text is synthetic (made-up issuers, ISIN-shaped codes, round numbers).
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/depository_cas.dart';

DepositoryHolding _by(DepositoryCas c, String isin) =>
    c.holdings.singleWhere((h) => h.isin == isin);

const _semicolons = r'''
CDSL holdings download
Holding statement as on 31-12-2026
BO ID: 1200000000000001   Name: TEST INVESTOR

ISIN;Security Name;Type;Qty;Price;Value;Coupon %;Maturity Date
INE999A01011;SAMPLE CEMENTS LIMITED;Equity;50;1200.00;60000.00;;
IN0029990101;GOI FRB 2034;Govt Sec;1000;101.20;101200.00;;2034-10-30
INE999B07022;SAMPLE CAPITAL LTD 8.60% SECURED NCD;Bond;20;1010.00;20200.00;8.60;2031-05-15
INE999C08033;SAMPLE BANK SR 2 8.40% BASEL III AT1 PERPETUAL BONDS;Bond;2;101500.00;203000.00;8.40;
IN0029990144;SGB 2031 SR-III 2.50%;SGB;10;12500.00;125000.00;2.50;
INF999D01055;SAMPLE GILT FUND - DIRECT GROWTH;MF;300;50.00;15000.00;;

Note: values; prices; rates; dates are indicative.
''';

const _valueFirst = r'''
NSDL Consolidated Account Statement
Statement for the period from 01-Dec-2026 to 31-Dec-2026

Market Value      Units       Price        ISIN            Security Name
-----------------------------------------------------------------------------
    1,02,400.00      1000        102.40    IN0029990202    7.10% GS 2034
    5,08,500.00         5      1,01,700.00  INE999E08066   SAMPLE POWER FINANCE
                                                          CORPORATION 7.45% TAX FREE BOND 2032
       84,000.00       700        120.00   INE999F01077    SAMPLE FOODS LIMITED
       49,100.00       500         98.20   IN0029990213    182 DTB 26MAR2027

Note: Market values are indicative.
''';

const _keyValue = r'''
CDSL Consolidated Account Statement
Holding statement as on 31-Dec-2026

Government Securities

ISIN            : IN0029990301
Security        : 7.26% GS 2033
Quantity        : 2000.000
Market Price    : 103.10
Value (Rs.)     : 206200.00

Corporate Bonds

ISIN            : INE999G07088
Security        : SAMPLE HOUSING FINANCE LTD NCD
Coupon (%)      : 9.10
Maturity        : 12-Mar-2031
Face value (Rs.): 1000.00
Quantity        : 40.000
Value (Rs.)     : 41200.00

Equities

ISIN            : INE999H01099
Security        : SAMPLE STEEL LIMITED
Quantity        : 25.000
Market Price    : 800.00
Value (Rs.)     : 20000.00
''';

const _colonless = r'''
NSDL CAS
Statement for the period from 01-Dec-2026 to 31-Dec-2026

IN0029990404 GOVERNMENT OF INDIA DATED SECURITY | Qty: 500 | Price: 99.10 | Value: 49550.00 | Cpn 6.54% | Mat 17 Jan 2032
INE999J07111 SAMPLE RAILWAY FINANCE CORPORATION NCD | Qty: 10 | Price: 1020.00 | Value: 10200.00 | Coupon 8.25% | Maturity 15 Aug 2035
INE999K01122 SAMPLE AUTO LIMITED | Qty: 30 | Price: 500.00 | Value: 15000.00
''';

const _wrappedDate = r'''
NSDL CAS
Statement for the period from 1 December 2026 to 31 December 2026

ISIN           Security Name                                  Balance      Price          Value
INE999L07133   9.25% SAMPLE FINANCE LIMITED SECURED NCD            150.000     1,005.00    1,50,750.00
               28.06.2029
INE999M01144   SAMPLE TEXTILES LIMITED                              20.000       450.00        9,000.00
IN0029990515   GOI 7.18% 24-JUL-2037                               300.000       101.00       30,300.00
''';

void main() {
  group('semicolon separated exports', () {
    final cas = parseDepositoryCas(_semicolons);

    test('every debt row read by position, empty cells kept', () {
      expect(cas.holdings.map((h) => h.isin), [
        'IN0029990101',
        'INE999B07022',
        'INE999C08033',
        'IN0029990144',
      ]);
      final frb = _by(cas, 'IN0029990101');
      expect(frb.security, DebtSecurity.government);
      expect(frb.units, 1000);
      expect(frb.valueMinor, 10120000);
      expect(frb.maturesOn.toString(), '2034-10-30');
      final ncd = _by(cas, 'INE999B07022');
      expect(ncd.couponBps, 860);
      expect(ncd.maturesOn.toString(), '2031-05-15');
      final at1 = _by(cas, 'INE999C08033');
      expect(at1.perpetual, isTrue);
      expect(at1.couponBps, 840);
      expect(at1.valueMinor, 20300000);
      final sgb = _by(cas, 'IN0029990144');
      expect(sgb.security, DebtSecurity.goldBond);
      expect(sgb.couponBps, 250);
    });

    test('guard: the equity and the fund stay out; the note is no row', () {
      expect(cas.skippedEquities, 1);
      expect(cas.skippedFunds, 1);
      expect(cas.warnings, isEmpty);
    });
  });

  group('value-first PDF text', () {
    final cas = parseDepositoryCas(_valueFirst);

    test('figures before the ISIN, a name wrapped onto the next line', () {
      expect(cas.holdings.map((h) => h.isin), [
        'IN0029990202',
        'INE999E08066',
        'IN0029990213',
      ]);
      final gs = _by(cas, 'IN0029990202');
      expect(gs.units, 1000);
      expect(gs.valueMinor, 10240000);
      expect(gs.couponBps, 710);
      expect(gs.maturityYear, 2034);
      final bond = _by(cas, 'INE999E08066');
      expect(bond.security, DebtSecurity.corporateBond);
      expect(bond.units, 5);
      expect(bond.valueMinor, 50850000);
      expect(bond.couponBps, 745);
      expect(bond.maturityYear, 2032);
      final tbill = _by(cas, 'IN0029990213');
      expect(tbill.maturesOn.toString(), '2027-03-26');
    });

    test('guard: the share in the same table stays out', () {
      expect(cas.skippedEquities, 1);
      expect(cas.holdings.any((h) => h.isin == 'INE999F01077'), isFalse);
    });
  });

  group('key/value blocks', () {
    final cas = parseDepositoryCas(_keyValue);

    test('"Value (Rs.)", "Coupon (%)" and "Face value (Rs.)" labels', () {
      expect(cas.holdings.map((h) => h.isin), ['IN0029990301', 'INE999G07088']);
      final gs = _by(cas, 'IN0029990301');
      expect(gs.security, DebtSecurity.government);
      expect(gs.units, 2000);
      expect(gs.valueMinor, 20620000);
      final ncd = _by(cas, 'INE999G07088');
      expect(ncd.couponBps, 910);
      expect(ncd.maturesOn.toString(), '2031-03-12');
      expect(ncd.faceValueMinor, 100000);
      expect(ncd.valueMinor, 4120000);
    });

    test('guard: a block under the equities heading is no bond', () {
      expect(cas.holdings.any((h) => h.isin == 'INE999H01099'), isFalse);
      expect(cas.skippedEquities, 1);
      final under = parseDepositoryCas(
        'CDSL Consolidated Account Statement\n'
        'Equities\n'
        'ISIN : INE999N07155\n'
        'Security : SAMPLE INDUSTRIES LTD\n'
        'Quantity : 10.000\n'
        'Value (Rs.) : 5000.00\n',
      );
      expect(under.holdings, isEmpty);
    });
  });

  group('one-line rows with colon-less Cpn and Mat cells', () {
    final cas = parseDepositoryCas(_colonless);

    test('"Cpn 6.54% | Mat 17 Jan 2032", "Coupon 8.25% | Maturity 15 Aug '
        '2035"', () {
      final gs = _by(cas, 'IN0029990404');
      expect(gs.couponBps, 654);
      expect(gs.maturesOn.toString(), '2032-01-17');
      expect(gs.valueMinor, 4955000);
      final ncd = _by(cas, 'INE999J07111');
      expect(ncd.couponBps, 825);
      expect(ncd.maturesOn.toString(), '2035-08-15');
    });

    test('guard: the share stays out', () {
      expect(cas.holdings.length, 2);
      expect(cas.skippedEquities, 1);
    });
  });

  group('a maturity date wrapped under the bond name', () {
    final cas = parseDepositoryCas(_wrappedDate);

    test('the date line joins the bond row', () {
      final ncd = _by(cas, 'INE999L07133');
      expect(ncd.couponBps, 925);
      expect(ncd.maturesOn.toString(), '2029-06-28');
      expect(ncd.units, 150);
    });

    test('guard: a date line under a share is no maturity of anything', () {
      final c = parseDepositoryCas(
        'NSDL CAS\n'
        'ISIN           Security Name                                  '
        'Balance      Price          Value\n'
        'INE999P01166   SAMPLE MILLS LIMITED                              '
        '20.000       450.00        9,000.00\n'
        '               28.06.2029\n',
      );
      expect(c.holdings, isEmpty);
      expect(c.skippedEquities, 1);
    });
  });
}
