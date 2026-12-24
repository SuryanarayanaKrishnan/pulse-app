// Depository CAS parser (#646): classes from the sixth unseen batch,
// written as fresh variants in new wording: an NSDL Sovereign Gold Bonds
// table with an interest rate column, a summary row that counts fund folios
// (never the heading of the table under it), CDSL fixed-width rows whose
// names carry the coupon, the maturity code ("05JN28", "18MR27") and the
// face value ("FVRS1000", "FVRS1LAC"), treasury bills as government
// securities and a "TIER II" coupon. Each class has an overreach guard.
// All text is synthetic (made-up issuers, ISIN-shaped codes, round
// numbers).
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/depository_cas.dart';

DepositoryHolding _by(DepositoryCas c, String isin) =>
    c.holdings.singleWhere((h) => h.isin == isin);

const _nsdlHead = '''
NSDL Consolidated Account Statement
Statement for the period from 01-Jan-2027 to 31-Jan-2027
''';

const _cdslHead = '''
CENTRAL DEPOSITORY SERVICES (INDIA) LIMITED
CONSOLIDATED ACCOUNT STATEMENT (CAS) FOR THE PERIOD 01-01-2027 TO 31-01-2027
''';

const _cdslTable =
    'ISIN          SECURITY                                              '
    'CURRENT BAL  FROZEN BAL    FREE BAL  MARKET PRICE / FACE VALUE        '
    'VALUE\n';

void main() {
  group('NSDL gold bonds', () {
    test('a gold bond table with an interest rate column', () {
      final cas = parseDepositoryCas(
        '$_nsdlHead'
        'Sovereign Gold Bonds (SGB)\n'
        'ISIN          Security                       Interest Rate  '
        'Maturity Date  No. of Units (grams)  Market Price per gram      '
        'Value in `\n'
        'IN0020190917  SGB 2.50% 2027 SERIES IX               2.50%    '
        '11-Mar-2027                    10               7,500.00       '
        '75,000.00\n',
      );
      final b = _by(cas, 'IN0020190917');
      expect(b.security, DebtSecurity.goldBond);
      expect(b.units, 10);
      expect(b.valueMinor, 7500000);
      expect(b.couponBps, 250);
      expect(b.maturesOn, const CalDate(2027, 3, 11));
    });

    test('an interest rate cell that is not a rate leaves the row out', () {
      // Guard: the rate column takes a figure; a word there is no fit.
      final cas = parseDepositoryCas(
        '$_nsdlHead'
        'Sovereign Gold Bonds (SGB)\n'
        'ISIN          Security                       Interest Rate  '
        'Maturity Date  No. of Units (grams)  Market Price per gram      '
        'Value in `\n'
        'IN0020190918  SGB 2027 SERIES X                      floating    '
        '11-Mar-2027                    10               7,500.00       '
        '75,000.00\n',
      );
      expect(cas.holdings.where((h) => h.couponBps != null), isEmpty);
    });
  });

  group('summary rows', () {
    test('"MUTUAL FUND FOLIOS : 0" is no fund heading', () {
      final cas = parseDepositoryCas(
        '$_cdslHead'
        'CDSL DEMAT ACCOUNTS  : 1   VALUE : 2,50,000.00\n'
        'MUTUAL FUND FOLIOS  : 0\n'
        'HOLDING STATEMENT AS ON 31-01-2027\n'
        '$_cdslTable'
        'INE111A01011  SAMPLE TEXTILES LIMITED - EQ                   '
        '100.000       0.000     100.000                     500.00     '
        '50,000.00\n'
        'INE222B07022  ORBIT FINANCE LIMITED SR II 9.40 NCD 20AP29 FVRS1000 '
        '200.000       0.000     200.000                   1,000.00   '
        '2,00,000.00\n',
      );
      expect(cas.skippedFunds, 0);
      expect(cas.skippedEquities, 1);
      final b = _by(cas, 'INE222B07022');
      expect(b.security, DebtSecurity.corporateBond);
      expect(b.couponBps, 940);
      expect(b.maturesOn, const CalDate(2029, 4, 20));
      expect(b.faceValueMinor, 100000);
    });

    test('a real fund heading still skips its funds', () {
      // Guard: a heading with no count after it is still a heading.
      final cas = parseDepositoryCas(
        '$_nsdlHead'
        'Mutual Fund Folios (F)\n'
        'ISIN          Scheme Name                                     '
        'Folio No.     No. of Units    NAV in `  Current Value in `\n'
        'INF000A01AB1  SAMPLE CORPORATE BOND FUND - DIRECT - GROWTH    '
        '12345678          100.000     30.0000           3,000.00\n',
      );
      expect(cas.holdings, isEmpty);
    });
  });

  group('details inside a CDSL name', () {
    test('coupon, maturity code and a one lakh face value', () {
      final cas = parseDepositoryCas(
        '$_cdslHead'
        'HOLDING STATEMENT AS ON 31-01-2027\n'
        '$_cdslTable'
        'INE333C07033  DELTA HOUSING FIN LTD SR C 8.90 LOA 15DC31 FVRS1LAC   '
        '3.000       0.000       3.000                1,01,000.00   '
        '3,03,000.00\n'
        'INE444D08044  PRIME SMALL FINANCE BANK LTD 10.40 TIER II 22JL32 '
        'FVRS1LAC  1.000  0.000   1.000                1,02,500.00   '
        '1,02,500.00\n',
      );
      final a = _by(cas, 'INE333C07033');
      expect(a.couponBps, 890);
      expect(a.maturesOn, const CalDate(2031, 12, 15));
      expect(a.faceValueMinor, 10000000);
      final t = _by(cas, 'INE444D08044');
      expect(t.couponBps, 1040);
      expect(t.maturesOn, const CalDate(2032, 7, 22));
    });

    test('a treasury bill is a government security with no coupon', () {
      final cas = parseDepositoryCas(
        '$_cdslHead'
        'HOLDING STATEMENT AS ON 31-01-2027\n'
        '$_cdslTable'
        'IN002027Y551  182 DAYS TBILL 22JL27                              '
        '1000.000       0.000    1000.000                      98.10     '
        '98,100.00\n',
      );
      final b = _by(cas, 'IN002027Y551');
      expect(b.security, DebtSecurity.government);
      expect(b.couponBps, 0);
      expect(b.maturesOn, const CalDate(2027, 7, 22));
    });

    test('an equity whose name has a figure and a code is no bond', () {
      // Guard: "8.75 ... 05JN28" decides the coupon only for a debt row;
      // an equity ISIN stays an equity.
      final cas = parseDepositoryCas(
        '$_cdslHead'
        'HOLDING STATEMENT AS ON 31-01-2027\n'
        '$_cdslTable'
        'INE555E01055  ALPHA 8.75 MOTORS LTD 05JN28 - EQ                    '
        '10.000       0.000      10.000                     900.00      '
        '9,000.00\n',
      );
      expect(cas.holdings, isEmpty);
      expect(cas.skippedEquities, 1);
    });
  });
}
