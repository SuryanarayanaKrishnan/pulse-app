// Depository CAS parser (#696): classes from the tenth unseen batch,
// written as fresh variants in new wording: a CDSL fixed-column table whose
// balance headings run together ("PLEDGE BAL LOCK IN BAL"), so a pledged
// holding's units must stay the current balance; an NSDL "Face Val" column,
// across a page break and under a tier II bond whose name wraps onto two
// more lines; an AT1 perpetual's coupon in a CDSL name ("8.55 ... PERP AT1
// BD CALL 2029 FVRS1CR"; the call year is no maturity); and mutual funds
// held by folio (NSDL "Mutual Fund Folios (F)", CDSL units held in SOA
// form) counted as skipped funds. Also: no-break spaces in the text. Each
// class has an overreach guard. All text is synthetic (made-up issuers,
// ISIN-shaped codes, round numbers).
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/depository_cas.dart';

DepositoryHolding _by(DepositoryCas c, String isin) =>
    c.holdings.singleWhere((h) => h.isin == isin);

String? _iso(CalDate? d) => d?.toString();

const _nsdlHead = '''
NSDL
National Securities Depository Limited
CONSOLIDATED ACCOUNT STATEMENT (CAS)
Statement for the period from 01-Jan-2027 to 31-Jan-2027
''';

const _cdslHead = '''
Central Depository Services (India) Limited
CONSOLIDATED ACCOUNT STATEMENT
STATEMENT FOR THE PERIOD FROM 01-01-2027 TO 31-01-2027

HOLDING STATEMENT AS ON 31-01-2027
''';

void main() {
  group('CDSL balance headings that run together', () {
    const text =
        '$_cdslHead'
        'ISIN          SECURITY                               CURRENT BAL   '
        'FREE BAL  PLEDGE BAL LOCK IN BAL       RATE          VALUE\n'
        'INE700A07011  9.40 SAMPLE CAPITAL NCD 12MR29 FVRS1000      80.000     '
        '50.000     30.000      0.000    1,004.10      80,328.00\n'
        'INE700B07022  8.90 EXAMPLE HOUSING NCD 05SP30 FVRS1000     40.000     '
        '40.000      0.000      0.000      998.50      39,940.00\n'
        'INE700C01033  SAMPLE MOTORS LTD - EQ                      100.000     '
        '60.000     40.000      0.000      512.00      51,200.00\n';
    final cas = parseDepositoryCas(text);

    test('a pledged holding keeps its current balance', () {
      final h = _by(cas, 'INE700A07011');
      expect(h.units, 80);
      expect(h.valueMinor, 8032800);
      expect(h.couponBps, 940);
      expect(h.faceValueMinor, 100000);
      expect(_iso(h.maturesOn), '2029-03-12');
      expect(h.name, isNot(contains('80.000')));
      expect(cas.warnings, isEmpty);
    });

    test('"FREE BAL PLEDGED BAL FROZEN BAL" in one run, too', () {
      const t =
          '$_cdslHead'
          'ISIN          SECURITY                              CURRENT BAL  '
          'FREE BAL PLEDGED BAL FROZEN BAL      RATE        VALUE\n'
          'INE700D07044  9.75 DEMO FINVEST NCD 21JN28 FVRS1000      25.000   '
          '   10.000     15.000      0.000    1,010.00    25,250.00\n';
      final h = _by(parseDepositoryCas(t), 'INE700D07044');
      expect(h.units, 25);
      expect(h.valueMinor, 2525000);
    });

    test('guard: an unpledged holding and a share stay as they were', () {
      final h = _by(cas, 'INE700B07022');
      expect(h.units, 40);
      expect(h.valueMinor, 3994000);
      expect(cas.holdings.map((h) => h.isin), isNot(contains('INE700C01033')));
      expect(cas.skippedEquities, 1);
    });

    test('guard: a heading with one balance per column is read as before', () {
      const t =
          '$_cdslHead'
          'ISIN          SECURITY                              CURRENT BAL   '
          'FREE BAL   PLEDGE BAL      RATE        VALUE\n'
          'INE700E07055  9.10 TEST LEASING NCD 10OT29 FVRS1000      30.000    '
          '20.000      10.000    1,000.00    30,000.00\n';
      final h = _by(parseDepositoryCas(t), 'INE700E07055');
      expect(h.units, 30);
      expect(h.name, isNot(contains('30.000')));
    });
  });

  group('NSDL "Face Val" column, a page break and a wrapped tier II name', () {
    const text =
        '$_nsdlHead\n'
        'NSDL Demat Account   DP ID: IN300001   Client ID: 10000001\n\n'
        'Bonds and Government Securities\n'
        'ISIN          Security                                          '
        'Face Val    Qty   Mkt Price    Value (Rs.)\n'
        'INE800A07066  9.05% SAMPLE RURAL FINANCE LTD NCD 15-MAY-2029     '
        '1,000.00    120    1,002.00    1,20,240.00\n'
        '--------------------------------------------------------------\n'
        'NSDL CAS  |  31-Jan-2027                              Page 2 of 3\n'
        '--------------------------------------------------------------\n'
        'Bonds and Government Securities (continued)\n'
        'ISIN          Security                                          '
        'Face Val.   Qty   Mkt Price    Value (Rs.)\n'
        'INE800B08077  8.40% EXAMPLE CO-OPERATIVE BANK LIMITED          '
        '1,00,000.00    3 1,00,500.00    3,01,500.00\n'
        '              UNSECURED SUBORDINATED TIER II BONDS SERIES 7\n'
        '              MATURITY 15-FEB-2033\n'
        'IN0020400099  7.30% GOVERNMENT OF INDIA 2040                      '
        '100.00    400      101.20      40,480.00\n';
    final cas = parseDepositoryCas(text);

    test('the face value is read from a "Face Val" column', () {
      final h = _by(cas, 'INE800A07066');
      expect(h.faceValueMinor, 100000);
      expect(h.units, 120);
      expect(h.valueMinor, 12024000);
      expect(_iso(h.maturesOn), '2029-05-15');
    });

    test('after a page break, under a wrapped tier II name', () {
      final h = _by(cas, 'INE800B08077');
      expect(h.faceValueMinor, 10000000);
      expect(h.units, 3);
      expect(h.valueMinor, 30150000);
      expect(h.couponBps, 840);
      expect(_iso(h.maturesOn), '2033-02-15');
      expect(h.name, contains('TIER II'));
      expect(cas.warnings, isEmpty);
    });

    test('guard: a government security keeps its 100 face value', () {
      final g = _by(cas, 'IN0020400099');
      expect(g.faceValueMinor, 10000);
      expect(g.units, 400);
      expect(g.maturityYear, 2040);
    });
  });

  group('AT1 perpetual coupons in CDSL names', () {
    const text =
        '$_cdslHead'
        'ISIN         SECURITY                                       '
        'CURRENT BAL         RATE           VALUE\n'
        'INE900A08088 8.55 SAMPLE BANK PERP AT1 BD CALL 2029 FVRS1CR       '
        '1.000 1,00,40,000.00  1,00,40,000.00\n'
        'INE900B08099 9.15 EXAMPLE BANK AT1 PERP BOND CALL 2030 FVRS1CR    '
        '2.000 1,00,10,000.00  2,00,20,000.00\n'
        'INE900C01011 AT1 HOLDINGS LTD - EQ                                '
        '10.000       250.00        2,500.00\n';
    final cas = parseDepositoryCas(text);

    test('the coupon, perpetual, and the call year is no maturity', () {
      final h = _by(cas, 'INE900A08088');
      expect(h.couponBps, 855);
      expect(h.perpetual, isTrue);
      expect(h.maturesOn, isNull);
      expect(h.maturityYear, isNull);
      expect(h.faceValueMinor, 1000000000);
      final b = _by(cas, 'INE900B08099');
      expect(b.couponBps, 915);
      expect(b.perpetual, isTrue);
      expect(b.maturityYear, isNull);
    });

    test('guard: a share named "AT1" is skipped', () {
      expect(cas.holdings.map((h) => h.isin), isNot(contains('INE900C01011')));
      expect(cas.skippedEquities, 1);
    });
  });

  group('mutual funds held by folio are skipped funds', () {
    test('NSDL "Mutual Fund Folios (F)"', () {
      const t =
          '$_nsdlHead\n'
          'Corporate Bonds (B)\n'
          'ISIN          Security                                   '
          'Face Value  Current Bal  Market Price  Value (`)\n'
          'INE810A07011  9.00% SAMPLE FINCORP LIMITED SEC NCD 10-JUN-2029   '
          '1,000.00      10      1,000.00       10,000.00\n\n'
          'Mutual Fund Folios (F)\n'
          'Folio No.     Scheme Name                                   '
          'Units      NAV        Value (`)\n'
          '12345678/01  Sample Gilt Fund - Direct Plan - Growth         '
          '410.500     52.10       21,387.05\n'
          '87654321/02  Example Short Term Debt Fund - Regular IDCW     '
          '1020.000    18.40       18,768.00\n'
          'Total                                                        '
          '                      40,155.05\n\n'
          'Note: Values are based on the closing prices of 31-Jan-2027.\n';
      final cas = parseDepositoryCas(t);
      expect(cas.skippedFunds, 2);
      expect(cas.holdings.single.isin, 'INE810A07011');
    });

    test('CDSL units held in SOA form', () {
      const t =
          '$_cdslHead'
          'ISIN | SECURITY | CURRENT BAL | FREE BAL | PLEDGE BAL | '
          'MARKET PRICE | VALUE\n'
          'INE820A01022 | SAMPLE PAINTS LTD - EQ | 15.000 | 15.000 | 0.000 | '
          '2,000.00 | 30,000.00\n\n'
          'MUTUAL FUND UNITS HELD IN STATEMENT OF ACCOUNT (SOA) FORM\n'
          'Sample Corporate Bond Fund - Direct Growth | Folio 400100200 | '
          'Units 1100.500 | NAV 31.20 | Value 34,335.60\n'
          'Example Liquid Fund - Regular Growth | Folio 400100300 | Units '
          '12.345 | NAV 3,050.00 | Value 37,652.25\n\n'
          'No transactions during the period.\n';
      final cas = parseDepositoryCas(t);
      expect(cas.skippedFunds, 2);
      expect(cas.skippedEquities, 1);
      expect(cas.holdings, isEmpty);
    });

    test('guard: headings, totals, notes and an empty folio list count none', () {
      const t =
          '$_nsdlHead\n'
          'Mutual Fund Folios (F)\n'
          'Folio No.     Scheme Name          Units      NAV        Value (`)\n'
          'No mutual fund folios are linked to this PAN.\n'
          'Total                                                    0.00\n'
          'Note: Fund values come from the registrar.\n';
      expect(parseDepositoryCas(t).skippedFunds, 0);
    });

    test('guard: fund transactions after the folios count none', () {
      const t =
          '$_nsdlHead\n'
          'Mutual Fund Folios (F)\n'
          'Folio No.     Scheme Name                                   '
          'Units      NAV        Value (`)\n'
          '12345678/01  Sample Gilt Fund - Direct Plan - Growth         '
          '410.500     52.10       21,387.05\n\n'
          'Mutual fund transactions for the period\n'
          '12-01-2027  Sample Gilt Fund - Direct Plan - Growth  Purchase   '
          '50.000     52.00     2,600.00\n'
          'Sample Gilt Fund - Direct Plan - Growth  Redemption   20.000    '
          '52.05     1,041.00\n';
      expect(parseDepositoryCas(t).skippedFunds, 1);
    });

    test('guard: a summary row of fund folios is no holding', () {
      const t =
          '$_nsdlHead\n'
          'Summary of value of holdings as on 31-Jan-2027\n'
          'Mutual Fund Folios 2 Folios 40,155.05\n'
          'Corporate Bonds (B)\n'
          'ISIN          Security                                   '
          'Face Value  Current Bal  Market Price  Value (`)\n'
          'INE810A07011  9.00% SAMPLE FINCORP LIMITED SEC NCD 10-JUN-2029   '
          '1,000.00      10      1,000.00       10,000.00\n';
      final cas = parseDepositoryCas(t);
      expect(cas.skippedFunds, 0);
      expect(cas.holdings.single.units, 10);
    });
  });

  group('no-break spaces in the statement text', () {
    test('column gaps of no-break spaces read like spaces', () {
      final t =
          '$_cdslHead'
          'ISIN\u00a0         SECURITY\u00a0                              '
          'CURRENT BAL\u00a0  FREE BAL\u00a0 PLEDGE BAL\u00a0      '
          'RATE\u00a0        VALUE\n'
          'INE700A07011\u00a0 9.40 SAMPLE CAPITAL NCD 12MR29 FVRS1000\u00a0     '
          '80.000\u00a0    50.000\u00a0    30.000\u00a0   1,004.10\u00a0     '
          '80,328.00\n';
      final h = _by(parseDepositoryCas(t), 'INE700A07011');
      expect(h.units, 80);
      expect(h.valueMinor, 8032800);
      expect(h.couponBps, 940);
    });
  });
}
