// Depository CAS parser (#688): classes from the ninth unseen batch,
// written as fresh variants in new wording: a government security whose
// maturity cell prints only the year; coupons printed with no percent sign
// at the start of a CDSL bond name ("9.25 SAMPLE CAPITAL NCD 14AP29") or
// after the state in an SDL name ("SDL MAHARASHTRA 7.18 2036"); a row's
// coupon, face value and maturity printed on labelled lines under it, and a
// maturity inside a wrapped name after a series number; a statement period
// written with ordinal days ("1st December 2026 to 31st December 2026");
// and a section heading after the holdings that is no part of the last
// name. Each class has an overreach guard. All text is synthetic (made-up
// issuers, ISIN-shaped codes, round numbers).
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/depository_cas.dart';

DepositoryHolding _by(DepositoryCas c, String isin) =>
    c.holdings.singleWhere((h) => h.isin == isin);

String? _iso(CalDate? d) => d?.toString();

const _nsdlHead = '''
NSDL Consolidated Account Statement
For the period 01-Jan-2027 to 31-Jan-2027
''';

const _cdslHead = '''
CDSL - Central Depository Services (India) Ltd.
Consolidated Account Statement for the period 01/01/2027 to 31/01/2027
''';

void main() {
  group('a maturity cell that prints only the year', () {
    const text =
        '${_nsdlHead}Government Securities (G)\n'
        'ISIN           Security                                Coupon   '
        'Maturity     Face Value  Quantity  Market Price  Value (Rs.)\n'
        'IN0020330011   7.10% GOVERNMENT OF INDIA 2034          7.10%   '
        '2034             100.00       500         99.80    49,900.00\n'
        'IN2220360022   6.90% GUJARAT SDL 2036                  6.90%   '
        '2036             100.00       200        100.20    20,040.00\n'
        'IN0020290033   7.06% GOVERNMENT OF INDIA 2029          7.06%   '
        '15-Mar-2029      100.00       100        100.75    10,075.00\n';
    final cas = parseDepositoryCas(text);

    test('the year is the maturity year; coupon and face stay', () {
      final g = _by(cas, 'IN0020330011');
      expect(g.security, DebtSecurity.government);
      expect(g.units, 500);
      expect(g.valueMinor, 4990000);
      expect(g.couponBps, 710);
      expect(g.faceValueMinor, 10000);
      expect(g.maturityYear, 2034);
      expect(g.maturesOn, isNull);
      final s = _by(cas, 'IN2220360022');
      expect(s.maturityYear, 2036);
      expect(s.couponBps, 690);
      expect(cas.warnings, isEmpty);
    });

    test('guard: a full date stays the date', () {
      final g = _by(cas, 'IN0020290033');
      expect(_iso(g.maturesOn), '2029-03-15');
      expect(g.maturityYear, isNull);
    });

    test('guard: a quantity that looks like a year stays the quantity', () {
      const t =
          '${_nsdlHead}Corporate Bonds (B)\n'
          'ISIN           Security                                Coupon   '
          'Maturity     Face Value  No. of Bonds  Market Price  Value (Rs.)\n'
          'INE900Y07AA1   8.10% EXAMPLE FINANCE NCD SR 3          8.10%   '
          '15-Mar-2029    1,000.00         2030      1,005.00  20,40,150.00\n';
      final h = _by(parseDepositoryCas(t), 'INE900Y07AA1');
      expect(h.units, 2030);
      expect(_iso(h.maturesOn), '2029-03-15');
      expect(h.maturityYear, isNull);
    });
  });

  group('coupons with no percent sign in CDSL names', () {
    const text =
        '${_cdslHead}HOLDING STATEMENT AS ON 31-01-2027\n'
        'ISIN          SECURITY                                       CURR BAL   '
        'FREE BAL   RATE        VALUE\n'
        'INE901Y07BB2  9.25 SAMPLE CAPITAL NCD 14AP29 FVRS1000           80.000     '
        '80.000   1,004.00    80,320.00\n'
        'INE902Y07CC3  10.10 EXAMPLE MICROFINANCE SEC NCD 12DC28 FVRS1000  40.000   '
        '40.000   1,012.50    40,500.00\n'
        'IN2020360044  SDL MAHARASHTRA 7.18 2036                        300.000    '
        '300.000     100.40    30,120.00\n'
        'IN1920340055  SDL KARNATAKA 2034                               100.000    '
        '100.000      99.10     9,910.00\n'
        'INE903Y07DD4  SAMPLE FINANCE NCD SR 12 14AP29 FVRS1000          10.000     '
        '10.000   1,000.00    10,000.00\n';
    final cas = parseDepositoryCas(text);

    test('a figure that opens a bond name is the coupon', () {
      expect(_by(cas, 'INE901Y07BB2').couponBps, 925);
      expect(_iso(_by(cas, 'INE901Y07BB2').maturesOn), '2029-04-14');
      expect(_by(cas, 'INE902Y07CC3').couponBps, 1010);
    });

    test('a figure after the state in an SDL name is the coupon', () {
      final s = _by(cas, 'IN2020360044');
      expect(s.couponBps, 718);
      expect(s.maturityYear, 2036);
    });

    test('guard: names with no figure have no coupon', () {
      expect(_by(cas, 'IN1920340055').couponBps, isNull);
      expect(_by(cas, 'IN1920340055').maturityYear, 2034);
      // "SR 12" is a series, never a coupon.
      expect(_by(cas, 'INE903Y07DD4').couponBps, isNull);
    });
  });

  group('details printed on labelled lines under a row', () {
    const text =
        'NATIONAL SECURITIES DEPOSITORY LIMITED\n'
        'CONSOLIDATED ACCOUNT STATEMENT\n'
        'Statement for the period from 1st December 2026 to 31st December '
        '2026\n\n'
        'Bonds\n'
        'ISIN           Security Name                          Quantity      '
        'Price (Rs.)      Value (Rs.)\n'
        'INE904Y08EE5   7.95% EXAMPLE BANK LIMITED BASEL III            1  '
        '1,00,40,000.00  1,00,40,000.00\n'
        '               AT1 PERPETUAL BONDS SERIES IV (CALL 10-OCT-2032)\n'
        '               Coupon 7.95% | Face value Rs. 1,00,00,000.00 | No '
        'fixed maturity\n'
        'INE905Y07FF6   9.00% SAMPLE HOUSING FINANCE LIMITED           25        '
        '1,010.00       25,250.00\n'
        '               SECURED NCD SERIES 7\n'
        '               Coupon: 9.00%   Face Value: Rs. 1,000.00   Maturity: '
        '31/12/2030\n'
        'INE906Y07GG7   8.40% EXAMPLE CAPITAL LIMITED                  10        '
        '1,001.00       10,010.00\n'
        '               SECURED NCD SERIES 12 MATURITY 30-SEP-2029\n'
        '               Coupon 8.40% | Face value Rs. 1,000.00\n'
        'INE907Y08HH8   8.60% UNITED EXAMPLE BANK                       2        '
        '99,800.00    1,99,600.00\n'
        '               PERPETUAL BONDS\n';
    final cas = parseDepositoryCas(text);

    test('face value, maturity and perpetual come from the detail line', () {
      final p = _by(cas, 'INE904Y08EE5');
      expect(p.perpetual, isTrue);
      expect(p.faceValueMinor, 1000000000);
      expect(p.couponBps, 795);
      expect(p.maturesOn, isNull);
      final n = _by(cas, 'INE905Y07FF6');
      expect(n.faceValueMinor, 100000);
      expect(_iso(n.maturesOn), '2030-12-31');
      expect(n.units, 25);
    });

    test('a maturity in a wrapped name after a series number', () {
      final n = _by(cas, 'INE906Y07GG7');
      expect(_iso(n.maturesOn), '2029-09-30');
      expect(n.faceValueMinor, 100000);
    });

    test('guard: "PERPETUAL BONDS" under a row is the end of its name', () {
      final b = _by(cas, 'INE907Y08HH8');
      expect(b.name, contains('PERPETUAL BONDS'));
      expect(b.perpetual, isTrue);
    });

    test('a period written with ordinal days dates the statement', () {
      expect(_iso(cas.statementDate), '2026-12-31');
    });

    test('guard: a line with a cell that is no detail is not taken', () {
      const t =
          'NATIONAL SECURITIES DEPOSITORY LIMITED\n'
          'Statement for the period from 1st December 2026 to 31st December '
          '2026\n'
          'Bonds\n'
          'ISIN           Security Name                          Quantity      '
          'Price (Rs.)      Value (Rs.)\n'
          'INE908Y07JJ9   8.10% SAMPLE FINANCE LIMITED NCD 2029        30        '
          '1,000.00       30,000.00\n'
          '               Coupon 8.10% | Rating AA | Face value Rs. 500.00\n';
      final h = _by(parseDepositoryCas(t), 'INE908Y07JJ9');
      expect(h.faceValueMinor, isNot(50000));
    });
  });

  group('statement periods with ordinal days', () {
    test('"For the period 1st Jan 2027 to 31st Jan 2027"', () {
      const t =
          'CDSL Consolidated Account Statement\n'
          'Registered office: 4th Floor, Example Towers, Mumbai\n'
          'For the period 1st Jan 2027 to 31st Jan 2027\n'
          'ISIN          SECURITY                         CURR BAL   RATE   '
          'VALUE\n'
          'IN0020350066  GOI 7.25 2035                     100.000  101.00  '
          '10,100.00\n';
      expect(_iso(parseDepositoryCas(t).statementDate), '2027-01-31');
    });

    test('"from 2nd November, 2026 to 30th November, 2026"', () {
      const t =
          'NSDL Consolidated Account Statement\n'
          'Statement for the period from 2nd November, 2026 to 30th '
          'November, 2026\n'
          'ISIN          SECURITY                         CURR BAL   RATE   '
          'VALUE\n'
          'IN0020350066  GOI 7.25 2035                     100.000  101.00  '
          '10,100.00\n';
      expect(_iso(parseDepositoryCas(t).statementDate), '2026-11-30');
    });
  });

  group('a section heading after the holdings', () {
    test('"TRANSACTIONS DURING THE PERIOD" is no part of the last name', () {
      const t =
          '${_cdslHead}HOLDING STATEMENT AS ON 31-01-2027\n'
          'ISIN          SECURITY                         CURR BAL   RATE   '
          'VALUE\n'
          'IN0020180077  2.50% GOLDBONDS2028 SR-III           10.000  '
          '12,900.00  1,29,000.00\n\n'
          'TRANSACTIONS DURING THE PERIOD\n'
          'DATE         ISIN          SECURITY        DESCRIPTION   DEBIT   '
          'CREDIT   BALANCE\n';
      final h = _by(parseDepositoryCas(t), 'IN0020180077');
      expect(h.name, isNot(contains('TRANSACTIONS')));
      expect(h.couponBps, 250);
    });

    test('guard: a real wrapped name tail still joins', () {
      const t =
          '${_nsdlHead}Bonds\n'
          'ISIN           Security Name                          Quantity      '
          'Price (Rs.)      Value (Rs.)\n'
          'INE909Y07KK1   7.40% EXAMPLE POWER CORPORATION LIMITED      5        '
          '1,000.00        5,000.00\n'
          '               2031 TAX FREE\n';
      final h = _by(parseDepositoryCas(t), 'INE909Y07KK1');
      expect(h.name, contains('TAX FREE'));
    });
  });
}
