// Depository CAS parser (#749): classes from the fifteenth unseen batch,
// written as fresh variants in new wording and new label sets. Holdings
// are read around their ISIN whatever the layout: stacked cells (ISIN,
// name, then labelled figures on their own lines), key/value blocks whose
// labels carry any short unit in brackets, delimited rows (semicolons or
// pipes, the ISIN in any column) read by their heading row, and sentences
// ("25 bonds of ... (ISIN ...) valued at ..."). A statement that holds a
// debt ISIN it can't read gives a warning, never a silent empty result.
// Names: compact coupons ("7.45 TF BOND", "SR IV 8.75 PERP BD", "7.18 GS
// 14AG33"), gold bonds named with a full date before the coupon, and a
// maturity year wrapped alone onto the next line. Guards: shares and funds
// in each layout stay out, an ISIN in a transactions part is no holding, a
// share whose name looks like a bond stays a share, a date before the
// statement is no maturity, unlabelled figures are never guessed. All text
// is synthetic (made-up issuers, ISIN-shaped codes, round numbers).
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/depository_cas.dart';

DepositoryHolding _by(DepositoryCas c, String isin) =>
    c.holdings.singleWhere((h) => h.isin == isin);

const _stacked = '''
NSDL Consolidated Account Statement
Holdings as on 31 December 2026

MY PORTFOLIO
IN0029990301
GOI FRB 2031
Face Value 100.00
Quantity 300
Market Value Rs. 30,450.00
INE999A08311
SAMPLE POWER FINANCE 7.45 TF BOND 15MR33
Face Value 1,000.00
Quantity 40
Market Value Rs. 41,200.00
INE999B08322
SAMPLE BANK SR IV 8.75 PERP BD
Face Value 1,00,00,000.00
Quantity 2
Market Value Rs. 2,01,500.00
INE999C01333
SAMPLE TEXTILES LIMITED
Quantity 75
Market Value Rs. 22,500.00
INF999D01344
SAMPLE LIQUID FUND - DIRECT
Units 12.500
Market Value Rs. 25,000.00

Note: values are indicative.
''';

const _keyValue = '''
NSDL Consolidated Account Statement
Statement Date: 31/12/2026

ISIN       : INE999E07411
Security   : 9.10% SAMPLE CAPITAL LIMITED NCD 15.06.2029
Face value : Rs. 1,000.00
Holding (nos.) : 60
Valuation (Rs.) : 61,800.00

ISIN       : IN0029990422
Security   : 7.18 GS 14AG33
Holding (nos.) : 500
Valuation (Rs.) : 50,900.00

ISIN       : INE999F01433
Security   : SAMPLE FOODS LIMITED
Holding (nos.) : 120
Valuation (Rs.) : 36,000.00
''';

const _delimited = '''
CDSL Consolidated Account Statement
Statement Date: 31/12/2026

Market Value;Units;ISIN;Description;Last Price
1,25,000.00;10;IN0029990501;SGB AUG28 05-AUG-2028 2.50%;12,500.00
20,600.00;20;INE999G07512;SAMPLE HOUSING 8.20 NCD 10NV30;1,030.00
45,000.00;150;INE999H01523;SAMPLE CEMENTS LIMITED;300.00
15,000.00;300;INF999J01534;SAMPLE GILT FUND - DIRECT GROWTH;50.00

Note: prices are as on the statement date.
''';

const _sentences = '''
NSDL Consolidated Account Statement
Holdings as on 31 December 2026

Bonds held in your account:
25 bonds of SAMPLE INFRA FINANCE 8.30% TAX FREE BONDS 2034 (ISIN: INE999K08611) valued at Rs. 26,250.00
1000 units of 6.95 GS 15DC61 (ISIN IN0029990622) valued at Rs. 97,500.00

Shares:
40 shares of SAMPLE MOTORS LIMITED (ISIN INE999L01633) valued at Rs. 32,000.00
''';

void main() {
  group('stacked cells under the ISIN', () {
    final c = parseDepositoryCas(_stacked);

    test('reads each debt holding and its labelled figures', () {
      expect(c.holdings.map((h) => h.isin), [
        'IN0029990301',
        'INE999A08311',
        'INE999B08322',
      ]);
      final frb = _by(c, 'IN0029990301');
      expect(frb.security, DebtSecurity.government);
      expect(frb.units, 300);
      expect(frb.valueMinor, 3045000);
      expect(frb.faceValueMinor, 10000);
      expect(frb.maturityYear, 2031);
    });

    test('"7.45 TF BOND 15MR33": coupon and compact maturity', () {
      final b = _by(c, 'INE999A08311');
      expect(b.couponBps, 745);
      expect(b.maturesOn.toString(), '2033-03-15');
      expect(b.faceValueMinor, 100000);
      expect(b.units, 40);
      expect(b.valueMinor, 4120000);
    });

    test('"SR IV 8.75 PERP BD": coupon of a perpetual', () {
      final b = _by(c, 'INE999B08322');
      expect(b.couponBps, 875);
      expect(b.perpetual, isTrue);
      expect(b.maturesOn, isNull);
    });

    test('guard: the share and the fund stay out, counted once', () {
      expect(c.skippedEquities, 1);
      expect(c.skippedFunds, 1);
      expect(c.warnings, isEmpty);
    });
  });

  group('key/value blocks with a unit in brackets', () {
    final c = parseDepositoryCas(_keyValue);

    test('"Holding (nos.)" is the units, "Valuation (Rs.)" the value', () {
      final b = _by(c, 'INE999E07411');
      expect(b.units, 60);
      expect(b.valueMinor, 6180000);
      expect(b.couponBps, 910);
      expect(b.maturesOn.toString(), '2029-06-15');
      expect(b.faceValueMinor, 100000);
    });

    test('"7.18 GS 14AG33": a G-sec\'s coupon and compact maturity', () {
      final g = _by(c, 'IN0029990422');
      expect(g.security, DebtSecurity.government);
      expect(g.couponBps, 718);
      expect(g.maturesOn.toString(), '2033-08-14');
    });

    test('guard: the share block is no bond', () {
      expect(c.holdings.length, 2);
      expect(c.skippedEquities, 1);
    });
  });

  group('delimited rows with the ISIN in a middle column', () {
    final c = parseDepositoryCas(_delimited);

    test('read by the heading row', () {
      final sgb = _by(c, 'IN0029990501');
      expect(sgb.security, DebtSecurity.goldBond);
      expect(sgb.units, 10);
      expect(sgb.valueMinor, 12500000);
      expect(sgb.couponBps, 250);
      // The full date before the coupon is the gold bond's maturity.
      expect(sgb.maturesOn.toString(), '2028-08-05');
      final ncd = _by(c, 'INE999G07512');
      expect(ncd.couponBps, 820);
      expect(ncd.maturesOn.toString(), '2030-11-10');
      expect(ncd.units, 20);
      expect(ncd.valueMinor, 2060000);
    });

    test('guard: the share and the fund stay out', () {
      expect(c.holdings.length, 2);
      expect(c.skippedEquities, 1);
      expect(c.skippedFunds, 1);
    });

    test('cells that label their own figures need no heading row', () {
      final r = parseDepositoryCas(
        'NSDL Consolidated Account Statement\n'
        'Statement Date: 31/12/2026\n'
        'ISIN: INE999G07512 | Name: SAMPLE HOUSING 8.20 NCD 10NV30 | '
        'Units: 20 | Value: 20,600.00\n',
      );
      final b = _by(r, 'INE999G07512');
      expect(b.units, 20);
      expect(b.valueMinor, 2060000);
      expect(b.couponBps, 820);
      expect(r.warnings, isEmpty);
    });

    test('guard: rows with no heading row give no figures, only a warning', () {
      final r = parseDepositoryCas(
        'CDSL Consolidated Account Statement\n'
        '20,600.00;20;INE999G07512;SAMPLE HOUSING 8.20 NCD 10NV30;1,030.00\n',
      );
      expect(r.holdings, isEmpty);
      expect(r.warnings.single, contains('INE999G07512'));
    });
  });

  group('sentences', () {
    final c = parseDepositoryCas(_sentences);

    test('"25 bonds of NAME (ISIN: ...) valued at Rs. ..."', () {
      final b = _by(c, 'INE999K08611');
      expect(b.units, 25);
      expect(b.valueMinor, 2625000);
      expect(b.couponBps, 830);
      expect(b.maturityYear, 2034);
      expect(b.name, 'SAMPLE INFRA FINANCE 8.30% TAX FREE BONDS 2034');
    });

    test('"6.95 GS 15DC61": coupon and a 2061 maturity', () {
      final g = _by(c, 'IN0029990622');
      expect(g.couponBps, 695);
      expect(g.maturesOn.toString(), '2061-12-15');
    });

    test('guard: the share sentence is no bond', () {
      expect(c.holdings.length, 2);
      expect(c.skippedEquities, 1);
    });
  });

  group('never silent: a debt ISIN the parser can\'t read', () {
    test('a debt ISIN with no figures gives a warning', () {
      final r = parseDepositoryCas(
        'NSDL Consolidated Account Statement\n'
        'Holdings as on 31 December 2026\n'
        'INE999M07711 SAMPLE CAPITAL 8.60% NCD 2030\n'
        'Figures for this holding are on the next page.\n',
      );
      expect(r.holdings, isEmpty);
      expect(r.warnings, isNotEmpty);
      expect(r.warnings.first, contains('INE999M07711'));
    });

    test('two ISINs on one line, neither read: still a warning', () {
      final r = parseDepositoryCas(
        'NSDL Consolidated Account Statement\n'
        'Holdings as on 31 December 2026\n'
        'Switched INE999M07722 into IN0029990733 (see annexure)\n',
      );
      expect(r.holdings, isEmpty);
      expect(r.warnings.single, contains('IN0029990733'));
    });

    test('guard: a statement of shares and funds alone gives no warning', () {
      final r = parseDepositoryCas(
        'NSDL Consolidated Account Statement\n'
        'INE999N01811\nSAMPLE STEEL LIMITED\nQty 10\nValue Rs. 5,000.00\n'
        'INF999P01822\nSAMPLE INDEX FUND\nUnits 4.000\nValue Rs. 400.00\n',
      );
      expect(r.holdings, isEmpty);
      expect(r.warnings, isEmpty);
      expect(r.skippedEquities, 1);
      expect(r.skippedFunds, 1);
    });

    test('guard: an ISIN in the transactions part is no holding', () {
      final r = parseDepositoryCas(
        'NSDL Consolidated Account Statement\n'
        'Holdings as on 31 December 2026\n'
        'Transactions during the period\n'
        'INE999Q07911\nSAMPLE FINANCE 9.00% NCD 2028\nQty 5\n'
        'Value Rs. 5,100.00\n',
      );
      expect(r.holdings, isEmpty);
      expect(r.warnings, isEmpty);
    });
  });

  group('names', () {
    test('a maturity year wrapped alone under the name', () {
      final c = parseDepositoryCas(
        'NSDL Consolidated Account Statement\n'
        'Holdings as on 31 December 2026\n'
        'Corporate Bonds (C)\n'
        'ISIN           Security                    Face Value (Rs)   No. of Units   Market Price (Rs)   Value (Rs)\n'
        'INE999R08511   SAMPLE RAIL 7.15% TAX FREE BONDS   1,000.00   30   1,010.00   30,300.00\n'
        '               2031\n',
      );
      expect(_by(c, 'INE999R08511').maturityYear, 2031);
    });

    test('guard: a date before the statement is no maturity', () {
      final c = parseDepositoryCas(
        'CDSL Consolidated Account Statement\n'
        'Statement Date: 31/12/2026\n'
        'Market Value;Units;ISIN;Description;Last Price\n'
        '1,25,000.00;10;IN0029990701;SGB 2.50% SR-IV ISSUED 05-AUG-2020;'
        '12,500.00\n',
      );
      expect(_by(c, 'IN0029990701').maturesOn, isNull);
    });

    test('guard: a share named like a bond stays a share', () {
      final c = parseDepositoryCas(
        'NSDL Consolidated Account Statement\n'
        'INE999S01611\nSAMPLE 8.30 TF BOND TRADERS LIMITED\nQty 10\n'
        'Value Rs. 1,000.00\n',
      );
      expect(c.holdings, isEmpty);
      expect(c.skippedEquities, 1);
    });
  });
}
