// Depository CAS parser (#760): classes from the eighteenth unseen batch,
// written as fresh variants in new wording, column orders and label sets.
// Fixed-width tables that print the name before the ISIN, read by the
// heading row's own character positions (two headings packed one space
// apart are two columns; a name wrapped onto the next line joins its row);
// summary-first holdings ("ISIN NAME" over "Units x @ price = value");
// coupon and maturity from compact names ("8.15% ... OCT30", "6.90GS2041",
// "7.10 GS 2034", "7.95 PERP AT1", "NCD 2031 SERIES QX", a wrapped
// "22MAY29"); a sentence's face value and market value by their own words;
// the statement's date from a sentence, "Period ending" and a bare "As
// on". Each class has an overreach guard. All text is synthetic (made-up
// issuers, ISIN-shaped codes, round numbers).
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/depository_cas.dart';

DepositoryHolding _by(DepositoryCas c, String isin) =>
    c.holdings.singleWhere((h) => h.isin == isin);

const _nameFirst = '''
NATIONAL SECURITIES DEPOSITORY LIMITED
                 Holding statement as at 31-01-2027
DP ID: IN301122   Client ID: 10002000
==========================================================================================
Name of Security                          ISIN             FV   Units      Rate      Value (Rs)
==========================================================================================
SAMPLE HOUSING FINANCE LTD SR IV 9.40%    INE999K07011  1,000.00     120  1,012.50   1,21,500.00
  NCD 15JUL2031
SAMPLE CEMENT LTD                         INE999L01022              300    950.00   2,85,000.00
GOVT OF INDIA LOAN 7.18% 2037             IN0020299044    100.00   2,000    101.20   2,02,400.00
SAMPLE LIQUID FUND DIRECT                 INF999M01033           750.250     20.00      15,005.00
SAMPLE BANK 7.95 PERP AT1 SR Q            INE999N08044  1,00,000.00    1  99,500.00     99,500.00
==========================================================================================
''';

const _packed = '''
CDSL - Central Depository Services (India) Ltd
Statement as on 28-02-2027
BO ID: 1209000011112222

Security Description                ISIN             Face Val    Balance Market Value
SAMPLE POWER CORP 7.65 TF BOND      INE999P07055     1,000.00        40    41,200.00
  MAR34
SAMPLE TEXTILES LTD                 INE999Q01066                    150  4,50,000.00
''';

const _summaryFirst = '''
NSDL - National Securities Depository Ltd
Consolidated Account Statement as of 31-Jan-2027
A SAMPLE HOLDER

PORTFOLIO SUMMARY
Equity                     3,00,000.00
Debt (Bonds & G-Secs)      3,12,620.00
Total                      6,12,620.00

HOLDING DETAILS
INE999R07077  8.15% SAMPLE INFRA NCD 2031
    Qty 120 @ 1,010.00 = 1,21,200.00
INE999S01088  SAMPLE STEEL LTD
    Qty 300 @ 1,000.00 = 3,00,000.00
IN0020299077  6.90GS2041
    Units 1,900 @ Rs 100.75 = Rs 1,91,425.00
''';

const _compactNames = '''
CDSL CONSOLIDATED ACCOUNT STATEMENT
Period ending 31/01/2027   Holder: A SAMPLE HOLDER

ISIN         | DESCRIPTION                          | QTY        | PRICE      | VALUE
INE999T07011 | 8.15% SAMPLE INFRA NCD OCT30         | 100        | 1,001.00   | 1,00,100.00
IN0020299088 | GS2049                               | 1,000      | 98.50      | 98,500.00
IN0020299099 | 7.10 GS 2034                         | 1,500      | 100.10     | 1,50,150.00
INE999U07022 | 9.40% SAMPLE MICRO FINANCE LTD SR II | 25         | 1,004.00   | 25,100.00
             | NCD 22MAY29                          |            |            |
INE999V07033 | SAMPLE NBFC 9.10 NCD 2031 SERIES QX  | 10         | 1,000.00   | 10,000.00
INE999W07044 | SAMPLE NBFC 9.75% NCD 2023 SR-IV     | 10         | 1,000.00   | 10,000.00
INE999X07055 | SAMPLE ROADS 7.20 TF BOND OCT20      | 5          | 1,000.00   | 5,000.00
''';

const _sentences = '''
Dear Investor,

Here is a summary of the securities held in your NSDL demat account as on 31 January 2027.

- 500 units of 6.90GS2041 (ISIN IN0020299111), nominal value Rs 100.00, maturing on 10 June 2041, market value Rs 51,250.00.
- 3 units of SAMPLE BANK 7.95 PERP AT1 SR Q (ISIN INE999N08122), face value Rs 1,00,00,000.00, valued at Rs 3,01,500,000.00.
- 200 units of SAMPLE STEEL LTD (ISIN INE999S01133), valued at Rs 2,00,000.00.

Issued by NSDL - National Securities Depository Ltd.
''';

const _bareAsOn = '''
NSDL e-CAS
As on 31-01-2027
Holder: A SAMPLE HOLDER

ISIN: INE999Y07066
Name of Security: SAMPLE CAPITAL LTD 8.30% TAXFREE SR-1 09AUG36
Type: Corporate Bond / Debenture
Face Value: 1,000.00
Quantity: 50
Rate: 1,020.00
Value: Rs. 51,000.00
''';

void main() {
  group('fixed width, the name before the ISIN', () {
    final c = parseDepositoryCas(_nameFirst);

    test('bonds read by the heading\'s columns, wrapped names joined', () {
      expect(c.holdings.map((h) => h.isin).toSet(), {
        'INE999K07011',
        'IN0020299044',
        'INE999N08044',
      });
      final ncd = _by(c, 'INE999K07011');
      expect(ncd.security, DebtSecurity.corporateBond);
      expect(ncd.units, 120);
      expect(ncd.valueMinor, 12150000);
      expect(ncd.faceValueMinor, 100000);
      expect(ncd.couponBps, 940);
      expect(ncd.maturesOn, CalDate(2031, 7, 15));
      final gs = _by(c, 'IN0020299044');
      expect(gs.security, DebtSecurity.government);
      expect(gs.units, 2000);
      expect(gs.valueMinor, 20240000);
      expect(gs.couponBps, 718);
      expect(gs.maturityYear, 2037);
      final at1 = _by(c, 'INE999N08044');
      expect(at1.couponBps, 795);
      expect(at1.perpetual, isTrue);
      expect(at1.faceValueMinor, 10000000);
      expect(at1.valueMinor, 9950000);
    });

    test('guard: the share and the fund are skipped, not read as bonds', () {
      expect(c.skippedEquities, 1);
      expect(c.skippedFunds, 1);
      expect(c.statementDate, CalDate(2027, 1, 31));
    });

    test('"Balance Market Value": two headings packed one space apart', () {
      final p = parseDepositoryCas(_packed);
      expect(p.holdings, hasLength(1));
      final b = _by(p, 'INE999P07055');
      expect(b.units, 40);
      expect(b.valueMinor, 4120000);
      expect(b.faceValueMinor, 100000);
      expect(b.couponBps, 765);
      expect(b.maturityYear, 2034);
      expect(p.skippedEquities, 1);
    });

    test('guard: "Coupon Rate" is one heading, never split', () {
      // A heading with no units next to a figure heading stays whole: the
      // ISIN-first table reads as before.
      const t = '''
NSDL Statement of holdings as on 31-01-2027
ISIN          Security Name               Coupon Rate   Units   Value
INE999Z07077  SAMPLE FINANCE NCD 2030          9.25%      10   10,100.00
''';
      final p = parseDepositoryCas(t);
      final h = _by(p, 'INE999Z07077');
      expect(h.couponBps, 925);
      expect(h.units, 10);
      expect(h.valueMinor, 1010000);
    });
  });

  group('summary first: figures on the line under the name', () {
    final c = parseDepositoryCas(_summaryFirst);

    test('Qty and Units lines with "@ price = value"', () {
      expect(c.holdings.map((h) => h.isin).toSet(), {
        'INE999R07077',
        'IN0020299077',
      });
      final ncd = _by(c, 'INE999R07077');
      // Never the year at the end of the name.
      expect(ncd.units, 120);
      expect(ncd.valueMinor, 12120000);
      expect(ncd.marketPriceMinor, 101000);
      expect(ncd.couponBps, 815);
      expect(ncd.maturityYear, 2031);
      final gs = _by(c, 'IN0020299077');
      expect(gs.units, 1900);
      expect(gs.valueMinor, 19142500);
      expect(gs.couponBps, 690);
      expect(gs.maturityYear, 2041);
    });

    test('guard: the share is skipped and the summary is no holding', () {
      expect(c.skippedEquities, 1);
      expect(c.holdings, hasLength(2));
      expect(c.statementDate, CalDate(2027, 1, 31));
    });
  });

  group('coupon and maturity from compact names', () {
    final c = parseDepositoryCas(_compactNames);

    test('"OCT30", "GS2049", "7.10 GS 2034", a wrapped "22MAY29"', () {
      expect(c.statementDate, CalDate(2027, 1, 31));
      final a = _by(c, 'INE999T07011');
      expect(a.couponBps, 815);
      expect(a.maturityYear, 2030);
      final b = _by(c, 'IN0020299088');
      expect(b.couponBps, isNull);
      expect(b.maturityYear, 2049);
      final d = _by(c, 'IN0020299099');
      expect(d.couponBps, 710);
      expect(d.maturityYear, 2034);
      final e = _by(c, 'INE999U07022');
      expect(e.couponBps, 940);
      expect(e.maturesOn, CalDate(2029, 5, 22));
      expect(e.name, contains('NCD 22MAY29'));
    });

    test('a year after the bond word and before its series', () {
      expect(_by(c, 'INE999V07033').maturityYear, 2031);
      expect(_by(c, 'INE999V07033').couponBps, 910);
    });

    test('guard: an issue year or a past month code is no maturity', () {
      // "NCD 2023 SR-IV" on a 2027 statement, "OCT20": empty over wrong.
      expect(_by(c, 'INE999W07044').maturityYear, isNull);
      expect(_by(c, 'INE999X07055').maturityYear, isNull);
    });
  });

  group('sentences: face value and market value by their own words', () {
    final c = parseDepositoryCas(_sentences);

    test('"nominal value" and "face value" are never the value', () {
      final gs = _by(c, 'IN0020299111');
      expect(gs.units, 500);
      expect(gs.valueMinor, 5125000);
      expect(gs.faceValueMinor, 10000);
      expect(gs.couponBps, 690);
      expect(gs.maturesOn, CalDate(2041, 6, 10));
      final at1 = _by(c, 'INE999N08122');
      expect(at1.valueMinor, 30150000000);
      expect(at1.faceValueMinor, 1000000000);
      expect(at1.couponBps, 795);
      expect(at1.perpetual, isTrue);
    });

    test('the statement date from the sentence that dates the holdings', () {
      expect(c.statementDate, CalDate(2027, 1, 31));
    });

    test('guard: a sentence with only a face value gives no value', () {
      final g = parseDepositoryCas('''
NSDL demat account summary as on 31 January 2027.
- 10 units of SAMPLE NBFC 9.10% NCD 2031 (ISIN INE999V07188), face value Rs 1,000.00.
''');
      for (final h in g.holdings) {
        expect(h.valueMinor, isNot(100000));
      }
    });
  });

  group('statement date', () {
    test('a bare "As on" line under the title, and "Name of Security"', () {
      final c = parseDepositoryCas(_bareAsOn);
      expect(c.statementDate, CalDate(2027, 1, 31));
      final h = _by(c, 'INE999Y07066');
      expect(h.couponBps, 830);
      expect(h.maturesOn, CalDate(2036, 8, 9));
    });

    test('guard: the statement\'s own date line wins over a later "as on"', () {
      const t = '''
NSDL Consolidated Account Statement
Statement date: 28-02-2027
Pledge created as on 15-01-2027 for ISIN INE999Y07199
ISIN          Security Name               Units   Value
INE999Y07066  SAMPLE CAPITAL NCD 2031        10   10,100.00
''';
      expect(parseDepositoryCas(t).statementDate, CalDate(2027, 2, 28));
    });
  });
}
