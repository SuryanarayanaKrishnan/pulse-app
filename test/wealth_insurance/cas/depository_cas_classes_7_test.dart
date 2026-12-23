// Depository CAS parser (#647): classes from the seventh unseen batch,
// written as fresh variants in new wording: a Sovereign Gold Bonds table
// with "Interest (%)", "Issue Date" and "Redemption Date" columns, a gold
// bond whose CDSL name runs its words together, holdings printed as
// vertical "Key: value" blocks, a CDSL table numbered by a serial column, a
// face value in words ("FV 1 LAKH") with a year-only maturity, a statement
// dated by "For the month of ... (date to date)", and headings in capitals.
// Each class has an overreach guard. All text is synthetic (made-up
// issuers, ISIN-shaped codes, round numbers).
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
CDSL - Central Depository Services (India) Ltd.
Consolidated Account Statement for the period 01/01/2027 to 31/01/2027
''';

void main() {
  group('gold bond tables', () {
    const text =
        '${_nsdlHead}Holdings as on 31-Jan-2027\n'
        'Sovereign Gold Bonds (SGB)\n'
        'ISIN           Security                               '
        'Interest (%)  Issue Date   Redemption Date  Units (grams)  '
        'Price per gram (Rs.)  Value (Rs.)\n'
        'IN0020211122  SOVEREIGN GOLD BOND 2.50% 2029 SR V          2.50  '
        '12-Aug-2021      12-Aug-2029             15             12,800.00  '
        '1,92,000.00\n'
        'Equities (E)\n'
        'ISIN           Company Name                 Face Value (Rs.)  '
        'No. of Shares  Market Price (Rs.)  Value (Rs.)\n'
        'INE771K01019  GOLD BONDS TRADING LIMITED            10.00        '
        '40          250.00     10,000.00\n';

    test('interest, issue and redemption columns read', () {
      final c = parseDepositoryCas(text);
      final h = _by(c, 'IN0020211122');
      expect(h.security, DebtSecurity.goldBond);
      expect(h.units, 15);
      expect(h.valueMinor, 19200000);
      expect(h.couponBps, 250);
      expect(h.maturesOn, const CalDate(2029, 8, 12));
      expect(h.faceValueMinor, isNull);
    });

    test('guard: a company called "Gold Bonds Trading" is a share', () {
      final c = parseDepositoryCas(text);
      expect(c.holdings.map((h) => h.isin), isNot(contains('INE771K01019')));
      expect(c.skippedEquities, 1);
    });
  });

  group('names run together', () {
    const text =
        '${_cdslHead}HOLDING STATEMENT AS ON 31-01-2027\n'
        'ISIN Security Current Bal Frozen Bal Pledge Bal Free Bal '
        'Market Price / Face Value Value (`)\n'
        'IN0020199907 2.50%GOLDBONDS2028SR-II 10.000 0.000 0.000 10.000 '
        '12,900.00 1,29,000.00\n'
        'INF204K01ZZ1 SAMPLE GOLDBONDS FUND 100.000 0.000 0.000 100.000 '
        '20.00 2,000.00\n';

    test('"2.50%GOLDBONDS2028SR-II" is a gold bond maturing in 2028', () {
      final h = _by(parseDepositoryCas(text), 'IN0020199907');
      expect(h.security, DebtSecurity.goldBond);
      expect(h.couponBps, 250);
      expect(h.maturesOn?.year ?? h.maturityYear, 2028);
      expect(h.faceValueMinor, isNull);
    });

    test('guard: a fund with gold bonds in its name is a fund', () {
      final c = parseDepositoryCas(text);
      expect(c.holdings.length, 1);
      expect(c.skippedFunds, 1);
    });
  });

  group('vertical blocks', () {
    const text =
        '${_nsdlHead}HOLDINGS AS ON 31 JANUARY 2027\n\n'
        'Holding 1\n'
        'ISIN: INE610X07118\n'
        'Security name: DEMO FINVEST 9.10% SECURED NCD\n'
        'Type: Debenture\n'
        'Coupon: 9.10% p.a.\n'
        'Maturity: 21-Oct-2029\n'
        'Face value per unit: Rs. 1,000.00\n'
        'Units held: 40\n'
        'Market value: Rs. 40,880.00\n\n'
        'Holding 2\n'
        'ISIN: IN0020300041\n'
        'Security name: GOI 7.10% 2034\n'
        'Type: Government security\n'
        'Units held: 100\n'
        'Market price: Rs. 101.20\n'
        'Market value: Rs. 10,120.00\n\n'
        'Holding 3\n'
        'ISIN: INE118Z01021\n'
        'Security name: SAMPLE PERPETUAL BOND HOUSE LTD\n'
        'Type: Equity shares\n'
        'Shares held: 50\n'
        'Market value: Rs. 5,500.00\n\n'
        'Holding 4\n'
        'ISIN: INE610X07200\n'
        'Security name: DEMO FINVEST 9.25% NCD\n'
        'Type: Debenture\n'
        'Coupon: 9.25% p.a.\n';

    test('an NCD and a government security read from their blocks', () {
      final c = parseDepositoryCas(text);
      final n = _by(c, 'INE610X07118');
      expect(n.security, DebtSecurity.corporateBond);
      expect(n.units, 40);
      expect(n.valueMinor, 4088000);
      expect(n.couponBps, 910);
      expect(n.faceValueMinor, 100000);
      expect(n.maturesOn, const CalDate(2029, 10, 21));
      final g = _by(c, 'IN0020300041');
      expect(g.security, DebtSecurity.government);
      expect(g.couponBps, 710);
      expect(g.maturityYear, 2034);
      expect(c.statementDate, const CalDate(2027, 1, 31));
    });

    test('guard: a share block and a block with no figures are skipped', () {
      final c = parseDepositoryCas(text);
      final isins = c.holdings.map((h) => h.isin).toList();
      expect(isins, isNot(contains('INE118Z01021')));
      expect(isins, isNot(contains('INE610X07200')));
      expect(c.skippedEquities, 1);
    });
  });

  group('serial numbered tables', () {
    const text =
        '${_cdslHead}Statement of holdings as on 31/01/2027\n\n'
        'S.No.  ISIN          Security Name                       Face Value  '
        'Balance   Closing Price   Market Value\n'
        '1      INE550P01011  NATIONAL BOND TRADERS LTD                10.00     '
        '200          120.00       24,000.00\n'
        '2      INE721R07045  SAMPLE CAPITAL 8.60% NCD 15MAR2030     1,000.00     '
        ' 30        1,004.00       30,120.00\n'
        '3      IN1520210088  8.15% TAMIL NADU SDL 2032                100.00     '
        '150          101.00       15,150.00\n';

    test('rows read past the serial column, equities counted', () {
      final c = parseDepositoryCas(text);
      expect(c.holdings.map((h) => h.isin).toSet(), {
        'INE721R07045',
        'IN1520210088',
      });
      final b = _by(c, 'INE721R07045');
      expect(b.units, 30);
      expect(b.valueMinor, 3012000);
      expect(b.couponBps, 860);
      expect(b.maturesOn, const CalDate(2030, 3, 15));
      expect(_by(c, 'IN1520210088').maturityYear, 2032);
      expect(c.skippedEquities, 1);
    });

    test('guard: a serial number is never read as units or a name', () {
      final c = parseDepositoryCas(text);
      expect(_by(c, 'IN1520210088').units, 150);
      expect(_by(c, 'IN1520210088').name, isNot(startsWith('3')));
    });
  });

  group('face value in words and a year-only maturity', () {
    const text =
        '${_cdslHead}HOLDING STATEMENT AS ON 31-01-2027\n'
        'ISIN Security Current Bal Frozen Bal Pledge Bal Free Bal '
        'Market Price / Face Value Value (`)\n'
        'INE881L07330 ORBIT HOMES 9.90% SEC NCD 2030 FV 1 LAKH 3.000 0.000 '
        '0.000 3.000 1,00,400.00 3,01,200.00\n'
        'INE881L07448 ORBIT HOMES 9.75% NCD 2023 SR-IV FV 10 LAKH 1.000 0.000 '
        '0.000 1.000 10,02,000.00 10,02,000.00\n';

    test('"FV 1 LAKH" with the year before it', () {
      final h = _by(parseDepositoryCas(text), 'INE881L07330');
      expect(h.faceValueMinor, 10000000);
      expect(h.maturityYear, 2030);
      expect(h.couponBps, 990);
    });

    test('guard: a year followed by a series is no maturity', () {
      final h = _by(parseDepositoryCas(text), 'INE881L07448');
      expect(h.faceValueMinor, 100000000);
      expect(h.maturityYear, isNull);
      expect(h.maturesOn, isNull);
    });
  });

  group('statement date', () {
    test('"For the month of ... (date to date)"', () {
      final c = parseDepositoryCas(
        'NSDL\nCONSOLIDATED ACCOUNT STATEMENT\n'
        'For the month of January 2027 (01-Jan-2027 to 31-Jan-2027)\n'
        'Summary\n',
      );
      expect(c.statementDate, const CalDate(2027, 1, 31));
    });

    test('guard: "holding statement as on" wins over a date pair', () {
      final c = parseDepositoryCas(
        'CDSL\nCentral Depository Services (India) Limited\n'
        'HOLDING STATEMENT AS ON 31-01-2027\n'
        'Transactions for the period 01-01-2027 to 15-01-2027\n',
      );
      expect(c.statementDate, const CalDate(2027, 1, 31));
    });
  });

  group('headings in capitals', () {
    test('an NSDL debt table with capital headings keeps its face value', () {
      final c = parseDepositoryCas(
        '${_nsdlHead}CORPORATE BONDS (C)\n'
        'ISIN COMPANY NAME COUPON RATE MATURITY DATE FACE VALUE NO. OF BONDS '
        'MARKET PRICE VALUE\n'
        'INE909Q07219 SAMPLE POWER LIMITED 8.20% NCD 8.20 10-11-2029 '
        '1,000.00 20 1,010.00 20,200.00\n',
      );
      final h = _by(c, 'INE909Q07219');
      expect(h.faceValueMinor, 100000);
      expect(h.couponBps, 820);
      expect(h.maturesOn, const CalDate(2029, 11, 10));
      expect(h.units, 20);
    });
  });
}
