// Depository CAS parser (#715): classes from the eleventh unseen batch,
// written as fresh variants in new wording: a CDSL holdings table whose
// heading is printed again after a page break with a continuation mark
// ("(Continued) ISIN ...", "... VALUE (RS.)  CONTD..."), whose rows must
// be kept; the same for an NSDL pipe table whose repeated heading ends in
// "| (contd.)". Guard: a company whose name holds "CONTINUED" is still an
// equity row, never a heading. All text is synthetic (made-up issuers,
// ISIN-shaped codes, round numbers).
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/depository_cas.dart';

DepositoryHolding _by(DepositoryCas c, String isin) =>
    c.holdings.singleWhere((h) => h.isin == isin);

String? _iso(CalDate? d) => d?.toString();

const _cdslPages = '''
Central Depository Services (India) Limited
CONSOLIDATED ACCOUNT STATEMENT
STATEMENT FOR THE PERIOD FROM 01-01-2027 TO 31-01-2027

BO ID : 1200000000000001
HOLDINGS AS ON 31-01-2027
ISIN          SECURITY                                        CURR. BAL  PLEDGED   MKT PRICE/FV      VALUE (RS.)
INE700C01033  SAMPLE MOTORS LIMITED                                 100        0         512.00        51,200.00

Page 2 of 4

CDSL CONSOLIDATED ACCOUNT STATEMENT
Statement Period: 01-01-2027 to 31-01-2027

(Continued) ISIN  SECURITY                                    CURR. BAL  PLEDGED   MKT PRICE/FV      VALUE (RS.)
INE700A07011  9.40 SAMPLE CAPITAL NCD 12MR29 FVRS1000                80        0       1,004.10        80,328.00
IN002027X011  GOI TBILL 182D 15JL27                                 500        0          98.10        49,050.00

Page 3 of 4

ISIN          SECURITY                                        CURR. BAL  PLEDGED   MKT PRICE/FV      VALUE (RS.)  CONTD...
INE700B07022  8.90 EXAMPLE HOUSING NCD 05SP30 FVRS1000                40        0         998.50        39,940.00
INE700D01044  EXAMPLE FOODS LIMITED                                  20        0         250.00         5,000.00
''';

const _nsdlPipes = '''
NSDL
National Securities Depository Limited
CONSOLIDATED ACCOUNT STATEMENT (CAS)
Statement for the period from 01-Jan-2027 to 31-Jan-2027

NSDL Demat Account
Corporate Bonds
ISIN | Security | Coupon | Maturity | Face Value | No. of Bonds | Market Price | Value
INE800A07011 | SAMPLE FINANCE LIMITED NCD | 8.75% | 10-Mar-2029 | 1,000.00 | 50 | 1,010.00 | 50,500.00
Page 1 of 3
Corporate Bonds (contd.)
ISIN | Security | Coupon | Maturity | Face Value | No. of Bonds | Market Price | Value | (contd.)
INE800B07022 | EXAMPLE INFRA LIMITED NCD | 9.10% | 22-Aug-2030 | 1,000.00 | 30 | 995.00 | 29,850.00
''';

const _cdslNamed = '''
Central Depository Services (India) Limited
CONSOLIDATED ACCOUNT STATEMENT
STATEMENT FOR THE PERIOD FROM 01-01-2027 TO 31-01-2027

HOLDINGS AS ON 31-01-2027
ISIN          SECURITY                                        CURR. BAL  PLEDGED   MKT PRICE/FV      VALUE (RS.)
INE700C01033  SAMPLE MOTORS LIMITED                                 100        0         512.00        51,200.00
INE700E01055  CONTINUED HOLDINGS LIMITED                             10        0         100.00         1,000.00
INE700A07011  9.40 SAMPLE CAPITAL NCD 12MR29 FVRS1000                80        0       1,004.10        80,328.00
''';

void main() {
  group(
    'a CDSL heading repeated after a page break with a continuation mark',
    () {
      final cas = parseDepositoryCas(_cdslPages);

      test('rows under "(Continued) ISIN ..." are kept', () {
        final h = _by(cas, 'INE700A07011');
        expect(h.security, DebtSecurity.corporateBond);
        expect(h.units, 80);
        expect(h.valueMinor, 8032800);
        expect(h.couponBps, 940);
        expect(h.faceValueMinor, 100000);
        expect(_iso(h.maturesOn), '2029-03-12');
        final t = _by(cas, 'IN002027X011');
        expect(t.security, DebtSecurity.government);
        expect(t.units, 500);
        expect(t.valueMinor, 4905000);
        expect(_iso(t.maturesOn), '2027-07-15');
      });

      test('rows under "... VALUE (RS.)  CONTD..." are kept', () {
        final h = _by(cas, 'INE700B07022');
        expect(h.units, 40);
        expect(h.valueMinor, 3994000);
        expect(h.couponBps, 890);
        expect(_iso(h.maturesOn), '2030-09-05');
      });

      test('equities on every page are skipped, nothing is warned', () {
        expect(cas.holdings.length, 3);
        expect(cas.skippedEquities, 2);
        expect(cas.warnings, isEmpty);
      });
    },
  );

  group('an NSDL pipe heading repeated with "| (contd.)"', () {
    final cas = parseDepositoryCas(_nsdlPipes);

    test('both bonds are read, the mark is no column', () {
      expect(cas.holdings.length, 2);
      final h = _by(cas, 'INE800B07022');
      expect(h.units, 30);
      expect(h.valueMinor, 2985000);
      expect(h.couponBps, 910);
      expect(h.faceValueMinor, 100000);
      expect(_iso(h.maturesOn), '2030-08-22');
      expect(cas.warnings, isEmpty);
    });
  });

  group('guard: "CONTINUED" in a company name', () {
    final cas = parseDepositoryCas(_cdslNamed);

    test('is an equity row, never a heading', () {
      expect(cas.holdings.map((h) => h.isin), ['INE700A07011']);
      expect(cas.skippedEquities, 2);
      expect(cas.warnings, isEmpty);
    });
  });
}
