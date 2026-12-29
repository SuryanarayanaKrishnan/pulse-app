// Depository CAS parser (#758): classes from the seventeenth unseen batch,
// written as fresh variants in new wording, column orders and label sets.
// Comma separated exports with RFC 4180 quoting (a header row, any column
// order, empty cells in place, a comma, a doubled quote or a line break
// inside a quoted cell), unquoted exports too; coupon and maturity printed
// in a holding's sentence ("ISIN ...; coupon x%, maturing on ...", "ISIN
// ..., coupon rate 9.10% p.a., matures on 2031-06-30"); the depository is
// the statement's issuer, named in its title, never the first account it
// lists. Guards: shares and funds in an export or a sentence stay out, a
// coupon in a share's sentence makes no bond, a statement whose title names
// no depository still goes by its account lines. All text is synthetic
// (made-up issuers, ISIN-shaped codes, round numbers).
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/depository_cas.dart';

DepositoryHolding _by(DepositoryCas c, String isin) =>
    c.holdings.singleWhere((h) => h.isin == isin);

const _quotedCsv = '''
National Securities Depository Limited
Consolidated Account Statement
Holding statement as on 31-Jan-2027

DP ID: IN301122   Client ID: 10002000

"Market Value (Rs)","Qty","ISIN","Security Name","Type","Maturity Date","Coupon (%)"
"1,20,500.00","120","INE999K07011","ACME ""SR II"" SECURED NCD, 2031","Corporate Bond","30-06-2031","9.10"
"2,04,000.00","2000","IN0020299044","GOVT OF INDIA LOAN 2034","Government Security","15-03-2034","7.18"
"3,10,000.00","1000","INE999L01022","SAMPLE CEMENT LTD","Equity","",""
"55,000.00","5","IN0020299055","SOVEREIGN GOLD BOND
2024-25 SR I","Gold Bond","12-08-2032","2.50"
"1,50,000.00","750.250","INF999M01033","SAMPLE LIQUID FUND - DIRECT","Mutual Fund","",""
"98,000.00","1","INE999N08044","SAMPLE BANK AT1 PERPETUAL BOND","Corporate Bond","PERPETUAL","8.40"

Note: values are indicative.
''';

const _plainCsv = '''
Central Depository Services (India) Limited
Statement for the period from 01-Jan-2027 to 31-Jan-2027
BO ID: 1209000011112222

ISIN,Name,Asset Type,Units,Coupon,Maturity,Value
IN0020299066,364 DTB 20AUG2027,Government Security,3000,,2027-08-20,"2,92,500.00"
INE999P07055,SAMPLE FINANCE LTD NCD SR IV,Corporate Bond,40,8.75,2029-11-01,"40,820.00"
INE999Q01066,SAMPLE PAINTS LTD,Equity,150,,,"4,50,000.00"
''';

const _sentences = '''
NSDL Consolidated Account Statement
Statement for the period from 01-Jan-2027 to 31-Jan-2027

NSDL Demat Account   DP ID: IN300777   Client ID: 55556666

Summary of your holdings
You hold 120 units of SAMPLE CAPITAL LTD NCD (ISIN INE999R07077, coupon rate 9.10% p.a., matures on 2031-06-30) valued at Rs. 1,20,500.00.
You hold 4000 units of GOVT OF INDIA LOAN 2033 (ISIN IN0020299077; coupon 7.26%; maturing on 14 Jan 2033) valued at Rs. 4,06,400.00 at a market price of Rs. 101.60.
You hold 300 equity shares of SAMPLE STEEL LTD (ISIN INE999S01088; coupon 8.00%, maturing on 01-01-2030) valued at Rs. 3,00,000.00.
You hold 1200.500 units of SAMPLE GILT FUND (ISIN INF999T01099) valued at Rs. 60,025.00.
''';

const _cdslListsNsdlFirst = '''
CDSL Consolidated Account Statement
Holding statement as on 31-01-2027

SAMPLE HOLDER
1 Example Road, Sample City

NSDL Demat Account   DP Name: SAMPLE SECURITIES LTD   DP ID: IN300999   Client ID: 77778888
ISIN          Description                                    Qty        Rate          Amount
INE999U07011  Sample Housing 9.20% NCD 10-10-2030              10   1,000.00       10,000.00

CDSL Demat Account   DP Name: SAMPLE BROKING LTD   BO ID: 1208000033334444
ISIN          Description                                    Qty        Rate          Amount
INE999V01022  SAMPLE FOODS LTD                                100     500.00       50,000.00
''';

const _nsdlListsCdslFirst = '''
NSDL e-CAS
Statement for the period from 01-Jan-2027 to 31-Jan-2027

SAMPLE HOLDER

CDSL Demat Account   DP Name: SAMPLE BROKING LTD   BO ID: 1208000033334444
ISIN          Description                                    Qty        Rate          Amount
INE999W07033  Sample Finance 8.80% NCD 05-05-2029              20   1,000.00       20,000.00

NSDL Demat Account   DP Name: SAMPLE SECURITIES LTD   DP ID: IN300999   Client ID: 77778888
ISIN          Description                                    Qty        Rate          Amount
INE999X01044  SAMPLE MOTORS LTD                               100     500.00       50,000.00
''';

const _noTitle = '''
Consolidated Account Statement
Statement for the period from 01-Jan-2027 to 31-Jan-2027
BO ID: 1208000055556666

ISIN          Description                                    Qty        Rate          Amount
INE999Y07055  Sample Finance 8.80% NCD 05-05-2029              20   1,000.00       20,000.00
''';

void main() {
  group('comma separated exports', () {
    test('quoted cells in any column order: a comma, a doubled quote and a '
        'line break inside quotes, empty cells kept in place', () {
      final c = parseDepositoryCas(_quotedCsv);
      expect(c.depository, Depository.nsdl);
      expect(c.statementDate, const CalDate(2027, 1, 31));
      expect(c.holdings.map((h) => h.isin), [
        'INE999K07011',
        'IN0020299044',
        'IN0020299055',
        'INE999N08044',
      ]);
      final ncd = _by(c, 'INE999K07011');
      expect(ncd.security, DebtSecurity.corporateBond);
      expect(ncd.units, 120);
      expect(ncd.valueMinor, 12050000);
      expect(ncd.couponBps, 910);
      expect(ncd.maturesOn, const CalDate(2031, 6, 30));
      final gs = _by(c, 'IN0020299044');
      expect(gs.security, DebtSecurity.government);
      expect(gs.units, 2000);
      expect(gs.valueMinor, 20400000);
      expect(gs.couponBps, 718);
      expect(gs.maturesOn, const CalDate(2034, 3, 15));
      final sgb = _by(c, 'IN0020299055');
      expect(sgb.security, DebtSecurity.goldBond);
      expect(sgb.units, 5);
      expect(sgb.valueMinor, 5500000);
      expect(sgb.couponBps, 250);
      expect(sgb.maturesOn, const CalDate(2032, 8, 12));
      final perp = _by(c, 'INE999N08044');
      expect(perp.perpetual, isTrue);
      expect(perp.maturesOn, isNull);
      expect(perp.couponBps, 840);
      expect(perp.valueMinor, 9800000);
    });

    test('an unquoted export: a T-bill at coupon 0, an empty coupon cell '
        'never shifts the maturity', () {
      final c = parseDepositoryCas(_plainCsv);
      expect(c.depository, Depository.cdsl);
      expect(c.holdings.map((h) => h.isin), ['IN0020299066', 'INE999P07055']);
      final tb = _by(c, 'IN0020299066');
      expect(tb.security, DebtSecurity.government);
      expect(tb.units, 3000);
      expect(tb.valueMinor, 29250000);
      expect(tb.couponBps, 0);
      expect(tb.maturesOn, const CalDate(2027, 8, 20));
      final ncd = _by(c, 'INE999P07055');
      expect(ncd.couponBps, 875);
      expect(ncd.maturesOn, const CalDate(2029, 11, 1));
      expect(ncd.valueMinor, 4082000);
    });

    test('guard: shares and funds in an export are no holdings', () {
      final c = parseDepositoryCas(_quotedCsv);
      expect(c.holdings.any((h) => h.isin == 'INE999L01022'), isFalse);
      expect(c.holdings.any((h) => h.isin == 'INF999M01033'), isFalse);
      final p = parseDepositoryCas(_plainCsv);
      expect(p.holdings.any((h) => h.isin == 'INE999Q01066'), isFalse);
    });
  });

  group('coupon and maturity in a holding sentence', () {
    test('"ISIN ..., coupon rate 9.10% p.a., matures on 2031-06-30" and '
        '"ISIN ...; coupon 7.26%; maturing on 14 Jan 2033"', () {
      final c = parseDepositoryCas(_sentences);
      expect(c.holdings.map((h) => h.isin), ['INE999R07077', 'IN0020299077']);
      final ncd = _by(c, 'INE999R07077');
      expect(ncd.security, DebtSecurity.corporateBond);
      expect(ncd.units, 120);
      expect(ncd.valueMinor, 12050000);
      expect(ncd.couponBps, 910);
      expect(ncd.maturesOn, const CalDate(2031, 6, 30));
      expect(ncd.name, 'SAMPLE CAPITAL LTD NCD');
      final gs = _by(c, 'IN0020299077');
      expect(gs.security, DebtSecurity.government);
      expect(gs.units, 4000);
      expect(gs.valueMinor, 40640000);
      expect(gs.couponBps, 726);
      expect(gs.maturesOn, const CalDate(2033, 1, 14));
    });

    test('guard: a coupon in a share\'s sentence makes no bond; a fund '
        'stays out', () {
      final c = parseDepositoryCas(_sentences);
      expect(c.holdings.any((h) => h.isin == 'INE999S01088'), isFalse);
      expect(c.holdings.any((h) => h.isin == 'INF999T01099'), isFalse);
    });
  });

  group('the depository is the statement\'s issuer', () {
    test('a CDSL statement that lists an NSDL account first is CDSL', () {
      final c = parseDepositoryCas(_cdslListsNsdlFirst);
      expect(c.depository, Depository.cdsl);
      expect(_by(c, 'INE999U07011').couponBps, 920);
    });

    test('an NSDL statement that lists a CDSL account first is NSDL', () {
      final c = parseDepositoryCas(_nsdlListsCdslFirst);
      expect(c.depository, Depository.nsdl);
    });

    test('guard: a title that names no depository goes by the account '
        'lines (a CDSL BO ID)', () {
      expect(parseDepositoryCas(_noTitle).depository, Depository.cdsl);
    });
  });
}
