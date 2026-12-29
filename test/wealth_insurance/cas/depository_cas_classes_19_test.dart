// Depository CAS parser (#761): classes from the nineteenth unseen batch,
// written as fresh variants in new wording, column orders and label sets.
// ISIN printed on its own line below its row (paired with the nearest row
// above that has figures); transaction statements whose holding is each
// security's closing balance; tables printed one cell per line, rebuilt
// from the heading's cell count (a year in the name is never the units);
// debt column tables (coupon, maturity, face value, quantity) where the
// face value is never the units and a "-" face value keeps the row. Each
// class has an overreach guard. All text is synthetic (made-up issuers,
// ISIN-shaped codes, round numbers).
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/depository_cas.dart';

DepositoryHolding _by(DepositoryCas c, String isin) =>
    c.holdings.singleWhere((h) => h.isin == isin);

const _isinBelow = '''
NSDL Consolidated Account Statement
Statement for the period from 01-Mar-2027 to 31-Mar-2027

HOLDINGS  (Valuation as on 31 Mar 2027)
--------------------------------------------------------------------------------
Security                                                Units     Price        Value
--------------------------------------------------------------------------------
SAMPLE PAINTS LIMITED                                      40   2500.00    100000.00
  ISIN: INE999A01011
9.10% SAMPLE CAPITAL LTD SEC NCD                           50   1005.00     50250.00
  SR VI
  ISIN: INE999B07022
7.15% SAMPLE POWER CORP TAX FREE BONDS 2033               200   1100.00    220000.00
  ISIN: INE999C07033
SAMPLE GROWTH FUND DIRECT                              120.500    50.00      6025.00
  ISIN: INF999D01044
--------------------------------------------------------------------------------
''';

const _transactions = '''
NSDL Consolidated Account Statement
Statement for the period from 01-Apr-2027 to 30-Apr-2027

Transactions for the period ending 30-Apr-2027

INE999E07055 - 8.80% SAMPLE HOUSING FINANCE NCD SR III
   Opening Balance                                        10
   12-Apr-2027  By Market Purchase / Credit             15
   20-Apr-2027  To Market Sale / Debit                   5
   Closing Balance                                        20   Value as on 30-Apr-2027: Rs. 20,300.00

IN0020299066 - GOI 7.25% 2040 G-SEC
   Opening Balance                                       500
   15-Apr-2027  By Market Purchase / Credit            250
   Closing Balance                                       750   Value as on 30-Apr-2027: Rs. 76,125.00

INE999F01066 - SAMPLE MOTORS LIMITED
   Opening Balance                                        12
   Closing Balance                                        12   Value as on 30-Apr-2027: Rs. 9,600.00
''';

const _oneCell = '''
CDSL Consolidated Account Statement
HOLDING STATEMENT AS ON 30-04-2027
ISIN
Security Name
Quantity
Lock-in Qty
Rate
Market Value (Rs)
INE999G01077
SAMPLE CEMENT LTD
30
0
900.00
27,000.00
INE999H08088
8.05% SAMPLE INFRA BONDS 2031
3
0
1,01,250.00
3,03,750.00
IN0020299077
SGB 2020-21 SERIES V
12
0
9,850.00
1,18,200.00
''';

const _debtCols = '''
Central Depository Services (India) Limited
For the period 01-04-2027 to 30-04-2027

B. DEBT INSTRUMENTS (BONDS / DEBENTURES / GOVERNMENT SECURITIES)
  ISIN          Instrument                                  Coupon     Maturity          FV     Qty          Value
  IN0020299088  7.30% GOI 2045                               7.30%   10/05/2045         100     900      91,800.00
  INE999J07099  8.40% SAMPLE FINANCE LTD SEC NCD SR II       8.40%   21/09/2030       1,000      45      45,900.00
  IN0020299099  SGB 2.50% 2031 SR IV                         2.50%   09/11/2031           -      20    2,02,000.00
  IN0020299101  GOI FRB 2033                                   VAR   22/09/2033         100     600      60,450.00
''';

void main() {
  group('ISIN printed below its row', () {
    test('each ISIN pairs with the nearest row above that has figures', () {
      final c = parseDepositoryCas(_isinBelow);
      expect(c.holdings.map((h) => h.isin).toSet(), {
        'INE999B07022',
        'INE999C07033',
      });
      final ncd = _by(c, 'INE999B07022');
      expect(ncd.units, 50);
      expect(ncd.valueMinor, 5025000);
      expect(ncd.couponBps, 910);
      final tf = _by(c, 'INE999C07033');
      expect(tf.units, 200);
      expect(tf.valueMinor, 22000000);
      expect(tf.couponBps, 715);
      expect(c.skippedEquities, 1);
      expect(c.skippedFunds, 1);
    });

    test('guard: one ISIN after a total line is no such layout', () {
      final c = parseDepositoryCas('''
NSDL Consolidated Account Statement
Statement for the period from 01-Mar-2027 to 31-Mar-2027
ISIN          Security                                  Units      Value
INE999C07033  7.15% SAMPLE POWER CORP TAX FREE BONDS 2033  200  220000.00
Total portfolio value (Rs.)    220000.00   5
ISIN: INE999K07111
''');
      expect(c.holdings.single.isin, 'INE999C07033');
      expect(c.holdings.single.units, 200);
    });

    test('guard: a key / value card that starts with its ISIN is a card', () {
      final c = parseDepositoryCas('''
CDSL Consolidated Account Statement
Holdings valued as on : 31 Mar 2027

ISIN                : INE999C07033
Security            : 7.15% SAMPLE POWER CORP TAX FREE BONDS 2033
Balance             : 200
Valuation (Rs.)     : 2,20,000.00

ISIN                : INE999B07022
Security            : 9.10% SAMPLE CAPITAL LTD SEC NCD SR VI
Balance             : 50
Valuation (Rs.)     : 50,250.00
''');
      expect(_by(c, 'INE999C07033').units, 200);
      expect(_by(c, 'INE999B07022').units, 50);
      expect(_by(c, 'INE999B07022').valueMinor, 5025000);
    });
  });

  group('transaction statements: the closing balance is the holding', () {
    test('closing balance and its value, never the opening or a credit', () {
      final c = parseDepositoryCas(_transactions);
      expect(c.statementDate, CalDate(2027, 4, 30));
      final ncd = _by(c, 'INE999E07055');
      expect(ncd.units, 20);
      expect(ncd.valueMinor, 2030000);
      expect(ncd.couponBps, 880);
      final g = _by(c, 'IN0020299066');
      expect(g.units, 750);
      expect(g.valueMinor, 7612500);
      expect(g.maturityYear, 2040);
      expect(c.holdings, hasLength(2));
      expect(c.skippedEquities, 1);
    });

    test('guard: a block with no closing balance gives no holding', () {
      final c = parseDepositoryCas('''
NSDL Consolidated Account Statement
Statement for the period from 01-Apr-2027 to 30-Apr-2027

INE999E07055 - 8.80% SAMPLE HOUSING FINANCE NCD SR III
   Opening Balance                                        10
   12-Apr-2027  By Market Purchase / Credit             15

IN0020299066 - GOI 7.25% 2040 G-SEC
   Opening Balance                                       500
   Closing Balance                                       750   Value as on 30-Apr-2027: Rs. 76,125.00
''');
      expect(c.holdings.map((h) => h.isin), isNot(contains('INE999E07055')));
      expect(_by(c, 'IN0020299066').units, 750);
      // The opening balance is never read as a holding.
      for (final h in c.holdings) {
        expect(h.units, isNot(10));
        expect(h.units, isNot(25));
      }
    });
  });

  group('one cell per line, rebuilt from the heading', () {
    test('units and value by column, never a year in the name', () {
      final c = parseDepositoryCas(_oneCell);
      final b = _by(c, 'INE999H08088');
      expect(b.units, 3);
      expect(b.valueMinor, 30375000);
      expect(b.couponBps, 805);
      expect(b.maturityYear, 2031);
      final sgb = _by(c, 'IN0020299077');
      expect(sgb.units, 12);
      expect(sgb.valueMinor, 11820000);
      expect(c.skippedEquities, 1);
    });

    test('guard: a holding with a cell missing is never read wrong', () {
      final c = parseDepositoryCas('''
CDSL Consolidated Account Statement
HOLDING STATEMENT AS ON 30-04-2027
ISIN
Security Name
Quantity
Lock-in Qty
Rate
Market Value (Rs)
INE999H08088
8.05% SAMPLE INFRA BONDS 2031
3
0
3,03,750.00
IN0020299077
SGB 2020-21 SERIES V
12
0
9,850.00
1,18,200.00
''');
      for (final h in c.holdings) {
        // Never the year from the name, never a price as units.
        expect(h.units, isNot(2031));
        expect(h.units, isNot(2020));
        if (h.isin == 'INE999H08088') {
          expect(h.valueMinor, anyOf(0, 30375000));
        }
      }
    });
  });

  group('debt columns: coupon, maturity, face value, quantity', () {
    test('quantity is the units, face value its own column', () {
      final c = parseDepositoryCas(_debtCols);
      final g = _by(c, 'IN0020299088');
      expect(g.units, 900);
      expect(g.faceValueMinor, 10000);
      expect(g.couponBps, 730);
      expect(g.maturesOn, CalDate(2045, 5, 10));
      expect(g.valueMinor, 9180000);
      final ncd = _by(c, 'INE999J07099');
      expect(ncd.units, 45);
      expect(ncd.faceValueMinor, 100000);
      expect(ncd.valueMinor, 4590000);
      final frb = _by(c, 'IN0020299101');
      expect(frb.units, 600);
      expect(frb.couponBps, isNull);
      expect(frb.name, isNot(contains('VAR')));
    });

    test('a "-" face value keeps the row', () {
      final c = parseDepositoryCas(_debtCols);
      final sgb = _by(c, 'IN0020299099');
      expect(sgb.security, DebtSecurity.goldBond);
      expect(sgb.units, 20);
      expect(sgb.valueMinor, 20200000);
      expect(sgb.couponBps, 250);
      expect(sgb.maturesOn, CalDate(2031, 11, 9));
    });

    test('guard: a year read as units with a tiny value is dropped', () {
      final c = parseDepositoryCas('''
NSDL Consolidated Account Statement
Statement for the period from 01-Mar-2027 to 31-Mar-2027
ISIN          Security                                  Units      Value
INE999L08122  7.90% SAMPLE BANK BONDS 2029               2029     500.00
''');
      expect(
        c.holdings.where((h) => h.isin == 'INE999L08122' && h.units == 2029),
        isEmpty,
      );
    });
  });
}
