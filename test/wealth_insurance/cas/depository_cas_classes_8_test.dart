// Depository CAS parser (#680): classes from the eighth unseen batch,
// written as fresh variants in new wording: CDSL government names that
// print the coupon as a bare figure next to the year ("GOI 6.95 2031",
// "7.38 GS 2027", "KA SDL 7.20 2036"); a balance split into current, free,
// pledged and frozen columns (the current balance is the holding, pledged
// units included); tables printed with a pipe at both ends of each row,
// with or without a serial cell; rows that label their own figures
// ("Shares: 40  Price: ...  Value: ..."); and a page break inside a row
// whose name wrapped. Each class has an overreach guard. All text is
// synthetic (made-up issuers, ISIN-shaped codes, round numbers).
import 'package:flutter_test/flutter_test.dart';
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
  group('government names with a bare coupon figure', () {
    const text =
        '${_cdslHead}Holding statement as on 31/01/2027\n'
        'ISIN          Security Name                    Curr. Bal   '
        'Free Bal   Rate        Value\n'
        'IN0020310055  GOI 6.95 2031                     300.000    '
        '300.000     99.40    29,820.00\n'
        'IN0020270066  7.38 GS 2027                      100.000    '
        '100.000    100.60    10,060.00\n'
        'IN1920360077  KA SDL 7.20 2036                  200.000    '
        '200.000    101.10    20,220.00\n'
        'IN0020330088  GS 2033                            50.000     '
        '50.000     98.00     4,900.00\n'
        'IN002027X099  GOI TBILL 182D 12MR27             400.000    '
        '400.000     97.90    39,160.00\n';
    final cas = parseDepositoryCas(text);

    test('the figure next to the year is the coupon', () {
      expect(_by(cas, 'IN0020310055').couponBps, 695);
      expect(_by(cas, 'IN0020310055').maturityYear, 2031);
      expect(_by(cas, 'IN0020270066').couponBps, 738);
      expect(_by(cas, 'IN1920360077').couponBps, 720);
      expect(_by(cas, 'IN1920360077').maturityYear, 2036);
    });

    test('guard: a name with no figure has no coupon; a T-bill is zero', () {
      expect(_by(cas, 'IN0020330088').couponBps, isNull);
      expect(_by(cas, 'IN002027X099').couponBps, 0);
    });
  });

  group('balance split into current, free, pledged and frozen', () {
    test('the current balance is the holding, pledged units included', () {
      const text =
          '${_cdslHead}HOLDING STATEMENT AS ON 31-01-2027\n'
          'ISIN          SECURITY                                 CURRENT   '
          'FREE   PLEDGED   FROZEN   PRICE (Rs)   VALUE (Rs)\n'
          'INE900X07AB1  SAMPLE FINANCE 9.40 SEC NCD 14JN29 FVRS1000  '
          '120.000  45.000   75.000    0.000     1,010.00   1,21,200.00\n'
          'INE901X01CD2  EXAMPLE STEEL LIMITED - EQ                    '
          '50.000  50.000    0.000    0.000       810.00     40,500.00\n';
      final cas = parseDepositoryCas(text);
      final h = _by(cas, 'INE900X07AB1');
      expect(h.units, 120);
      expect(h.valueMinor, 12120000);
      expect(h.couponBps, 940);
      expect(cas.skippedEquities, 1);
    });

    test('a free column printed before the current one', () {
      const text =
          '${_cdslHead}HOLDING STATEMENT AS ON 31-01-2027\n'
          'ISIN          SECURITY                                 FREE   '
          'LOCK-IN   CURRENT   PRICE (Rs)   VALUE (Rs)\n'
          'INE902X07EF3  DEMO CAPITAL 8.75 NCD 30SP28 FVRS1000          '
          '10.000    0.000    30.000    1,000.00     30,000.00\n';
      expect(_by(parseDepositoryCas(text), 'INE902X07EF3').units, 30);
    });

    test('guard: a plain current balance table is read as before', () {
      const text =
          '${_cdslHead}Holding statement as on 31/01/2027\n'
          'ISIN          Security Name                    Curr. Bal   '
          'Free Bal   Pledge Bal   Rate        Value\n'
          'INE903X07GH4  PLAIN NBFC 9.10 NCD 05MY29 FVRS1000   25.000     '
          '25.000       0.000   1,002.00    25,050.00\n';
      final h = _by(parseDepositoryCas(text), 'INE903X07GH4');
      expect(h.units, 25);
      expect(h.valueMinor, 2505000);
    });
  });

  group('pipe tables with a pipe at both ends', () {
    const text =
        '${_nsdlHead}Summary of value of holdings as on 31-Jan-2027\n'
        '| Asset class | Value (Rs) | % |\n'
        '| Equities | 1,20,000.00 | 60 |\n'
        '| Corporate Bonds | 50,500.00 | 25 |\n'
        '| Mutual Funds | 30,000.00 | 15 |\n'
        '\n'
        'Equity Shares\n'
        '| ISIN | Symbol | Company Name | Face Value (Rs) | Shares | '
        'Market Price (Rs) | Value (Rs) |\n'
        '| INE910X01AA1 | SAMPLE | SAMPLE MOTORS LIMITED | 5.00 | 40 | '
        '1,500.00 | 60,000.00 |\n'
        '| INE911X01BB2 | DEMO | DEMO FOODS LIMITED | 1.00 | 100 | 600.00 | '
        '60,000.00 |\n'
        '| | | Sub Total | | | | 1,20,000.00 |\n'
        '\n'
        'Corporate Bonds\n'
        '| Sr | ISIN | Security | Coupon | Maturity | Units | Value (Rs) |\n'
        '| 1 | INE912X07CC3 | EXAMPLE HOUSING 8.60% NCD | 8.60% | 10-Oct-2029 '
        '| 50 | 50,500.00 |\n'
        '\n'
        'Mutual Fund Folios\n'
        '| ISIN | Scheme Name | Units | NAV (Rs) | Value (Rs) |\n'
        '| INF912X01DD4 | Sample Corporate Bond Fund - Direct Growth | '
        '1000.000 | 30.0000 | 30,000.00 |\n';
    final cas = parseDepositoryCas(text);

    test('shares and funds are counted, the bond row is read', () {
      expect(cas.skippedEquities, 2);
      expect(cas.skippedFunds, 1);
      final h = _by(cas, 'INE912X07CC3');
      expect(h.units, 50);
      expect(h.valueMinor, 5050000);
      expect(h.couponBps, 860);
      expect(h.maturesOn.toString(), '2029-10-10');
    });

    test('guard: the summary table and a fund named "bond" are no '
        'holdings', () {
      expect(cas.holdings.map((h) => h.isin), ['INE912X07CC3']);
    });
  });

  group('rows that label their own figures', () {
    const text =
        '${_nsdlHead}NSDL DEMAT ACCOUNT\n'
        'Equity Shares\n'
        'INE920X01AA5   SAMPLE BANK LIMITED   Shares: 120   Price: 410.00   '
        'Value: 49,200.00\n'
        'INE921X01BB6   DEMO SOFTWARE LIMITED   Shares: 15   Price: 3,200.00   '
        'Value: 48,000.00\n'
        'Corporate Bonds\n'
        'INE922X07CC7   EXAMPLE POWER 7.90% BONDS 2031   Units: 10   '
        'Price: 1,015.00   Value: 10,150.00\n'
        'Transactions\n'
        'INE922X07CC7   EXAMPLE POWER 7.90% BONDS 2031   Credit: 10\n';
    final cas = parseDepositoryCas(text);

    test('shares are counted and a bond row becomes a holding', () {
      expect(cas.skippedEquities, 2);
      final h = _by(cas, 'INE922X07CC7');
      expect(h.units, 10);
      expect(h.valueMinor, 1015000);
      expect(h.couponBps, 790);
      expect(h.maturityYear, 2031);
    });

    test('guard: a line without units and value is no holding', () {
      expect(cas.holdings, hasLength(1));
    });
  });

  group('a page break inside a wrapped row', () {
    test('the row goes on after the page counter', () {
      const text =
          '${_nsdlHead}Corporate Bonds (C)\n'
          'ISIN Company Name Coupon Rate Maturity Date Face Value No. of '
          'Bonds Market Price Value\n'
          'INE930X08AA8 SAMPLE BANK LIMITED 8.30% BASEL III\n'
          'Page 1 of 2\n'
          'COMPLIANT AT1 PERPETUAL BONDS SERIES II\n'
          '8.30 Perpetual 1,00,00,000.00 1 1,00,20,000.00 1,00,20,000.00\n';
      final h = _by(parseDepositoryCas(text), 'INE930X08AA8');
      expect(h.perpetual, isTrue);
      expect(h.units, 1);
      expect(h.couponBps, 830);
    });

    test('guard: a page counter after a complete row ends it', () {
      const text =
          '${_nsdlHead}Corporate Bonds (C)\n'
          'ISIN Company Name Coupon Rate Maturity Date Face Value No. of '
          'Bonds Market Price Value\n'
          'INE931X07BB9 DEMO NBFC 9.00% NCD 9.00 15-Mar-2029 1,000.00 20 '
          '1,005.00 20,100.00\n'
          'Page 1 of 2\n'
          'Equities (E)\n';
      final cas = parseDepositoryCas(text);
      expect(_by(cas, 'INE931X07BB9').units, 20);
      expect(cas.holdings, hasLength(1));
    });
  });
}
