// Depository CAS parser (#752): classes from the sixteenth unseen batch,
// written as fresh variants in new wording and new label sets. A
// fixed-width table under an "ISIN / Security" heading whose names wrap in
// mixed case, its rows read by the heading's column positions (empty cells
// never shift the others, a year in a name is never the units, a "PERP"
// run into the next figure); a summary-first statement that prints each
// name on its own line above "ISIN  Qty n @ price = value"; key/value
// blocks that print the name before the ISIN line (each block bounded, so
// it never takes the next block's name, coupon or maturity); gold bonds in
// "You hold n grams of ..." sentences and by NSE code ("SGBMAR29 IV-GB");
// coupons read from names ("GOVT OF INDIA 7.30 GS 17 APR 2041", "SDL
// Kerala 7.44 18JN35"); T-bills ("182 DTB", "TREASURY BILL") at coupon 0;
// an NSDL statement known only by its IN30 DP ID. Guards: shares and funds
// in each layout stay out, a heading above an ISIN is no name, a CDSL BO
// ID statement stays CDSL. All text is synthetic (made-up issuers,
// ISIN-shaped codes, round numbers).
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/depository_cas.dart';

DepositoryHolding _by(DepositoryCas c, String isin) =>
    c.holdings.singleWhere((h) => h.isin == isin);

const _wrapped = '''
CONSOLIDATED ACCOUNT STATEMENT (CAS)
Statement for the period from 01-Dec-2026 to 15-Dec-2026

DP ID : IN301234    Client ID : 11112222
DP Name : SAMPLE SECURITIES LTD

Statement of Holdings
------------------------------------------------------------------------------------------------
ISIN / Security                                    Qty   Coupon    Mat. Date       Rate           Value
------------------------------------------------------------------------------------------------
INE999A01011 SAMPLE TEXTILES LIMITED               120                         1,000.00    1,20,000.00
INE999B07022 Sample Housing Finance 9.4            150     9.40   20-06-2030   1,010.00    1,51,500.00
             0% Secured NCD 20-Jun-2030
INE999C08033 SMP 8.90 BD PERP SR-II                  2     8.90         PERP1,005,000.00    2,010,000.00
IN0020299911 SGBMAR29 IV-GB 14-Mar-2029             10     2.50   14-03-2029  12,000.00    1,20,000.00
INF999D01044 SAMPLE NIFTY ETF                 1500.500                           200.00    3,00,100.00
------------------------------------------------------------------------------------------------
''';

const _paged = '''
Consolidated Account Statement
Statement for the period from 1 December 2026 to 31 December 2026
DP ID : IN304455    Client ID : 99990000

ISIN          SECURITY                                        BALANCE    FACE VAL   CPN%    MATURITY           VALUE
====================================================================================================================
INE999E01055  SAMPLE MOTORS LIMITED                               300                                   90,000.00
IN0020299922  SOVEREIGN GOLD BOND 2.50% AUG 2030 SERIES II          4               2.50  12/08/2030       48,000.00
IN0020299933  GOVT OF INDIA FLOATING RATE BOND 2031              1500      100.00         10/03/2031     1,51,050.00

Page 1 of 2
''';

const _summary = '''
Central Depository Services (India) Limited
Statement for the period from 1 December 2026 to 31 December 2026

PORTFOLIO SUMMARY
Asset Class                              Value (Rs.)
Debt Securities                         10,00,000.00
Equity                                     50,000.00

DEBT SECURITIES
SAMPLE CAPITAL LTD SR-II 9.25 NCD 10SP31
   INE999F07066   Qty 100 @ 1,001.00 = 1,00,100.00
GOVT OF INDIA 7.30 GS 17 APR 2041
   IN0020299944   Qty 2,000 @ 101.50 = 2,03,000.00
364 DAY TREASURY BILL 20/05/2027
   IN002027X977   Qty 1,000 @ 97.00 = 97,000.00
Sample Finance Ltd 8.75 Bonds 15-Jul-2029
   INE999G08077   Qty 3 @ 1,00,000.00 = 3,00,000.00   Redemption: 15 July 2029

EQUITY
SAMPLE CEMENTS LIMITED
   INE999H01088   Qty 50 @ 1,000.00 = 50,000.00
''';

const _blocks = '''
CDSL - CAS for the month
Statement for the period from 1 December 2026 to 31 December 2026
BO ID : 1201000000001111

Your holdings:

Security Name: SDL Kerala 7.44 18JN35
ISIN: IN1920299955
Category: G-Sec / T-Bill / SDL
Quantity: 800
Closing Price: 99.50
Market Value: Rs. 79,600.00

Security Name: SAMPLE STEEL LTD
ISIN: INE999J01099
Category: Equity
Quantity: 40
Closing Price: 500.00
Market Value: Rs. 20,000.00

Security Name: Sample Leasing Ltd 9.10 Bonds 05-Feb-2029
ISIN: INE999K07100
Category: Corporate Bond
Face Value: 1,000.00
Quantity: 25
Closing Price: 1,002.00
Market Value: Rs. 25,050.00

Security Name: 182 DTB 12 MAR 2027
ISIN: IN002027X988
Category: G-Sec / T-Bill / SDL
Quantity: 500
Closing Price: 98.20
Market Value: Rs. 49,100.00
''';

const _sentences = '''
NSDL Consolidated Account Statement
Statement for the period from 1 December 2026 to 31 December 2026

Your holdings in brief:
- You hold 8 grams of SGB 2.50% 2031 SR-IV (ISIN IN0020299966) valued at Rs. 96,000.00 at a price of Rs. 12,000.00.
- You hold 40 shares of SAMPLE BANK LIMITED (ISIN INE999L01111) valued at Rs. 40,000.00.
''';

void main() {
  group('fixed-width table under "ISIN / Security", names wrapped', () {
    final c = parseDepositoryCas(_wrapped);

    test('an IN30 DP ID names NSDL', () {
      expect(c.depository, Depository.nsdl);
    });

    test('a mixed-case NCD whose name wraps mid-word', () {
      final h = _by(c, 'INE999B07022');
      expect(h.security, DebtSecurity.corporateBond);
      expect(h.units, 150);
      expect(h.valueMinor, 15150000);
      expect(h.couponBps, 940);
      expect(h.maturesOn, CalDate(2030, 6, 20));
    });

    test('"PERP" run into the price is the perpetual mark', () {
      final h = _by(c, 'INE999C08033');
      expect(h.perpetual, isTrue);
      expect(h.units, 2);
      expect(h.valueMinor, 201000000);
      expect(h.couponBps, 890);
    });

    test('an NSE gold bond code ("SGBMAR29 IV-GB") is a gold bond', () {
      final h = _by(c, 'IN0020299911');
      expect(h.security, DebtSecurity.goldBond);
      expect(h.units, 10);
      expect(h.couponBps, 250);
    });

    test('guard: shares and funds stay out', () {
      expect(c.holdings.map((h) => h.isin), [
        'INE999B07022',
        'INE999C08033',
        'IN0020299911',
      ]);
      expect(c.warnings, isEmpty);
    });
  });

  group('paged fixed-width rows with empty cells', () {
    final c = parseDepositoryCas(_paged);

    test('a gold bond row with no face value keeps its figures in place', () {
      final h = _by(c, 'IN0020299922');
      expect(h.security, DebtSecurity.goldBond);
      expect(h.units, 4);
      expect(h.couponBps, 250);
      expect(h.maturesOn, CalDate(2030, 8, 12));
      expect(h.valueMinor, 4800000);
    });

    test('a year in a floating rate bond\'s name is never its units', () {
      final h = _by(c, 'IN0020299933');
      expect(h.units, 1500);
      expect(h.faceValueMinor, 10000);
      expect(h.maturesOn, CalDate(2031, 3, 10));
    });

    test('guard: the share row stays out', () {
      expect(c.holdings.length, 2);
    });
  });

  group('summary-first: the name above "ISIN  Qty n @ p = v"', () {
    final c = parseDepositoryCas(_summary);

    test('an NCD with its coupon and maturity from the name', () {
      final h = _by(c, 'INE999F07066');
      expect(h.units, 100);
      expect(h.valueMinor, 10010000);
      expect(h.couponBps, 925);
      expect(h.maturesOn, CalDate(2031, 9, 10));
    });

    test('a government security\'s coupon before "GS" and a spaced date', () {
      final h = _by(c, 'IN0020299944');
      expect(h.security, DebtSecurity.government);
      expect(h.units, 2000);
      expect(h.couponBps, 730);
      expect(h.maturesOn, CalDate(2041, 4, 17));
    });

    test('a treasury bill pays no coupon', () {
      final h = _by(c, 'IN002027X977');
      expect(h.couponBps, 0);
      expect(h.maturesOn, CalDate(2027, 5, 20));
    });

    test('a labelled redemption date after the figures', () {
      final h = _by(c, 'INE999G08077');
      expect(h.units, 3);
      expect(h.couponBps, 875);
      expect(h.maturesOn, CalDate(2029, 7, 15));
    });

    test('guard: the equity stays out and no heading is a name', () {
      expect(c.holdings.length, 4);
      expect(c.holdings.any((h) => h.name.contains('DEBT SECURITIES')), false);
      expect(c.depository, Depository.cdsl);
    });
  });

  group('key/value blocks that print the name first', () {
    final c = parseDepositoryCas(_blocks);

    test('each block keeps its own name, coupon and maturity', () {
      final sdl = _by(c, 'IN1920299955');
      expect(sdl.couponBps, 744);
      expect(sdl.maturesOn, CalDate(2035, 6, 18));
      final bond = _by(c, 'INE999K07100');
      expect(bond.couponBps, 910);
      expect(bond.maturesOn, CalDate(2029, 2, 5));
      expect(bond.units, 25);
      expect(bond.faceValueMinor, 100000);
    });

    test('a "DTB" bill pays no coupon and keeps its own maturity', () {
      final h = _by(c, 'IN002027X988');
      expect(h.couponBps, 0);
      expect(h.maturesOn, CalDate(2027, 3, 12));
    });

    test('guard: the equity block stays out, a BO ID stays CDSL', () {
      expect(c.holdings.length, 3);
      expect(c.depository, Depository.cdsl);
    });
  });

  group('"You hold n grams of ..." sentences', () {
    final c = parseDepositoryCas(_sentences);

    test('a gold bond counted in grams', () {
      final h = _by(c, 'IN0020299966');
      expect(h.security, DebtSecurity.goldBond);
      expect(h.units, 8);
      expect(h.valueMinor, 9600000);
      expect(h.couponBps, 250);
      expect(h.maturityYear, 2031);
    });

    test('guard: shares in a sentence stay out', () {
      expect(c.holdings.length, 1);
    });
  });
}
