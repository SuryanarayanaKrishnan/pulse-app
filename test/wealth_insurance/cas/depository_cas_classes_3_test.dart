// Depository CAS parser (#641): classes from the third unseen batch,
// written as fresh variants in new wording: CDSL "Debentures" rows with
// labelled coupon, maturity and face value cells after the value, and
// government security names that carry only a coupon and a year. Each
// class has an overreach guard. All text is synthetic (made-up issuers,
// ISIN-shaped codes, round numbers).
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/depository_cas.dart';

DepositoryHolding _by(DepositoryCas c, String isin) =>
    c.holdings.singleWhere((h) => h.isin == isin);

const _cdslHead = '''
Central Depository Services (India) Limited
CDSL Consolidated Account Statement
Statement for the period 01-11-2026 to 30-11-2026
CDSL DEMAT ACCOUNT
HOLDING STATEMENT AS ON 30-11-2026
''';

const _nsdlHead = '''
National Securities Depository Limited
NSDL Consolidated Account Statement
Statement for the period 01-11-2026 to 30-11-2026
''';

void main() {
  group('CDSL debentures with labelled cells after the value', () {
    test('coupon rate, maturity date and FV in another order', () {
      final cas = parseDepositoryCas(
        '$_cdslHead'
        'Debentures\n'
        'ISIN  Security Name  Current Bal  Frozen Bal  Pledge Bal  Free Bal  '
        'Market Price  Value\n'
        'INE900Z07AA1  SAMPLE CREDIT LTD 8.40% NCD 2029  20.000  0.000  '
        '0.000  20.000  505.00  10,100.00  FV 500.00  Coupon Rate 8.40%  '
        'Maturity Date 15-Jun-2029\n'
        'INE901Z07BB2  DEMO HOUSING FINANCE 9.20% NCD 2030  12.000  0.000  '
        '0.000  12.000  1,010.00  12,120.00  Coupon 9.20%  Maturity '
        '01/04/2030  FV 1,000.00\n',
      );
      final a = _by(cas, 'INE900Z07AA1');
      expect(a.security, DebtSecurity.corporateBond);
      expect(a.units, 20);
      expect(a.valueMinor, 1010000);
      expect(a.marketPriceMinor, 50500);
      expect(a.couponBps, 840);
      expect(a.faceValueMinor, 50000);
      expect(a.maturesOn, const CalDate(2029, 6, 15));
      expect(a.name, 'SAMPLE CREDIT LTD 8.40% NCD 2029');
      final b = _by(cas, 'INE901Z07BB2');
      expect(b.units, 12);
      expect(b.valueMinor, 1212000);
      expect(b.couponBps, 920);
      expect(b.faceValueMinor, 100000);
      expect(b.maturesOn, const CalDate(2030, 4, 1));
      expect(bondMetaFromHolding(b), isNotNull);
    });

    test('guard: a name\'s own "FV RS 1000" stays in the name', () {
      final cas = parseDepositoryCas(
        '$_cdslHead'
        'ISIN Security Current Bal Frozen Bal Market Price / Face Value '
        'Value\n'
        'INE902Z07CC3 EXAMPLE LEASING SEC RED NCD 9.00% 01APR2030 FV RS 1000 '
        '15.000 0.000 1,020.00 15,300.00\n',
      );
      final h = _by(cas, 'INE902Z07CC3');
      expect(h.units, 15);
      expect(h.valueMinor, 1530000);
      expect(h.faceValueMinor, 100000);
      expect(h.couponBps, 900);
      expect(h.maturesOn, const CalDate(2030, 4, 1));
    });

    test('guard: shares above the debentures stay skipped', () {
      final cas = parseDepositoryCas(
        '$_cdslHead'
        'Equity Shares\n'
        'ISIN  Security Name  Current Bal  Frozen Bal  Pledge Bal  Free Bal  '
        'Market Price  Value\n'
        'INE903Z01011  SAMPLE MOTORS LIMITED  10.000  0.000  0.000  10.000  '
        '900.00  9,000.00\n'
        'Debentures\n'
        'ISIN  Security Name  Current Bal  Frozen Bal  Pledge Bal  Free Bal  '
        'Market Price  Value\n'
        'INE900Z07AA1  SAMPLE CREDIT LTD 8.40% NCD 2029  20.000  0.000  '
        '0.000  20.000  505.00  10,100.00  Coupon 8.40%  Maturity '
        '15/06/2029  FV 500.00\n',
      );
      expect(cas.holdings.map((h) => h.isin), ['INE900Z07AA1']);
      expect(cas.skippedEquities, 1);
      expect(cas.warnings, isEmpty);
    });
  });

  group('government security names with a coupon and a year', () {
    test('with a face value column: coupon, year and face value', () {
      final cas = parseDepositoryCas(
        '$_nsdlHead'
        'Government Securities\n'
        'ISIN  Security Name  Face Value (Rs.)  Quantity  Market Price (Rs.)  '
        'Value (Rs.)\n'
        'IN0099990011  GOI 6.54% 2032  100.00  150  97.80  14,670.00\n'
        'IN0099990022  7.10% GS 2034  100.00  80  101.20  8,096.00\n'
        'IN1099990033  8.05% EXAMPLE STATE SDL 2031  100.00  40  103.50  '
        '4,140.00\n',
      );
      final g = _by(cas, 'IN0099990011');
      expect(g.security, DebtSecurity.government);
      expect(g.couponBps, 654);
      expect(g.maturityYear, 2032);
      expect(g.faceValueMinor, 10000);
      expect(g.units, 150);
      expect(g.valueMinor, 1467000);
      expect(g.name, 'GOI 6.54% 2032');
      final gs = _by(cas, 'IN0099990022');
      expect(gs.couponBps, 710);
      expect(gs.maturityYear, 2034);
      final sdl = _by(cas, 'IN1099990033');
      expect(sdl.couponBps, 805);
      expect(sdl.maturityYear, 2031);
      expect(bondMetaFromHolding(g)!.maturesOn, const CalDate(2032, 12, 31));
    });

    test('without a face value column the year still ends the name', () {
      final cas = parseDepositoryCas(
        '$_nsdlHead'
        'Government Securities\n'
        'ISIN  Security Name  Quantity  Market Price  Value\n'
        'IN0099990044  GOI 7.30% 2053  50  98.40  4,920.00\n',
      );
      final g = _by(cas, 'IN0099990044');
      expect(g.couponBps, 730);
      expect(g.maturityYear, 2053);
      expect(g.units, 50);
      expect(g.valueMinor, 492000);
    });

    test('guard: an empty face value cell never takes the year', () {
      final cas = parseDepositoryCas(
        '$_nsdlHead'
        'Government Securities\n'
        'ISIN  Security Name  Face Value (Rs.)  Quantity  Market Price (Rs.)  '
        'Value (Rs.)\n'
        'IN0099990055  GOI 7.18% 2037  300  102.15  30,645.00\n',
      );
      final g = _by(cas, 'IN0099990055');
      expect(g.maturityYear, 2037);
      expect(g.faceValueMinor, 10000, reason: 'the usual Rs 100, not 2037');
      expect(g.units, 300);
    });

    test('guard: an issue year written as a financial year is no maturity', () {
      final cas = parseDepositoryCas(
        '$_nsdlHead'
        'Government Securities\n'
        'ISIN  Security Name  Quantity  Market Price  Value\n'
        'IN0099990066  GOI FLOATING RATE BOND 2023-24  10  100.00  1,000.00\n',
      );
      expect(_by(cas, 'IN0099990066').maturityYear, isNull);
    });
  });
}
