// Depository CAS parser (#644): classes from the fifth unseen batch,
// written as fresh variants in new wording: the ISIN's security type code
// decides before any word of the name (an equity called "... BONDS LTD" or
// "... DEBT ..." is an equity, an unnamed 08 code is a bond, a "Corporate
// Bond Fund" is a fund), gold bond units with "(grams)", a face value and
// maturity written in a type column, and a maturity year inside a bond's
// name. Each class has an overreach guard. All text is synthetic (made-up
// issuers, ISIN-shaped codes, round numbers).
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/depository_cas.dart';

DepositoryHolding _by(DepositoryCas c, String isin) =>
    c.holdings.singleWhere((h) => h.isin == isin);

const _cdslHead = '''
CDSL - Central Depository Services (India) Limited
Consolidated Account Statement
Statement for the period 01-02-2027 to 28-02-2027
HOLDING STATEMENT AS ON 28-02-2027
''';

const _nsdlHead = '''
NSDL Consolidated Account Statement
Statement for the period 01-02-2027 to 28-02-2027
''';

void main() {
  group('the ISIN security code before the name', () {
    test('equities named BONDS, DEBT or GILT are equities', () {
      final cas = parseDepositoryCas(
        '$_cdslHead'
        'ISIN | Security Name | Quantity | Rate (Rs) | Value (Rs)\n'
        'INE501K01017 | SURE BONDS AND FINANCE LTD | 100 | 210.00 | 21,000.00\n'
        'INE502L01025 | GILT CHEMICALS LIMITED | 40 | 500.00 | 20,000.00\n'
        'INE503M01033 | DEBT RELIEF SERVICES LTD | 10 | 90.00 | 900.00\n'
        'INE504N07041 | 8.40% ORION HOUSING FINANCE LTD NCD 15MAR2030 | 20 '
        '| 1,005.00 | 20,100.00\n',
      );
      expect(cas.holdings.map((h) => h.isin), ['INE504N07041']);
      expect(cas.skippedEquities, 3);
      final b = _by(cas, 'INE504N07041');
      expect(b.security, DebtSecurity.corporateBond);
      expect(b.couponBps, 840);
      expect(b.maturesOn, const CalDate(2030, 3, 15));
    });

    test('an 08 code is a bond even when its name has no bond word', () {
      final cas = parseDepositoryCas(
        '$_cdslHead'
        'ISIN | Security Name | Quantity | Rate (Rs) | Value (Rs)\n'
        'INE605P08052 | 9.00% LOTUS POWER LTD SR XI 30SEP2031 | 3 | '
        '1,01,000.00 | 3,03,000.00\n',
      );
      final b = _by(cas, 'INE605P08052');
      expect(b.security, DebtSecurity.corporateBond);
      expect(b.maturesOn, const CalDate(2031, 9, 30));
    });

    test('a "Corporate Bond Fund" with a fund ISIN is a fund', () {
      final cas = parseDepositoryCas(
        '$_nsdlHead'
        'Mutual Fund Folios (F)\n'
        'Scheme Name | ISIN | Folio No. | Closing Units | NAV (₹) | Value (₹)\n'
        'RIVERSIDE CORPORATE BOND FUND - DIRECT - GROWTH | INF888Z01AA1 | '
        '1234567/89 | 1000.000 | 25.50 | 25,500.00\n',
      );
      expect(cas.holdings, isEmpty);
      expect(cas.skippedFunds, 1);
    });

    test('guard: under a debt heading an 01 code with a coupon stays a bond', () {
      // Old or made-up statements put an equity-looking code on an NCD.
      final cas = parseDepositoryCas(
        '$_nsdlHead'
        'Corporate Bonds (CB)\n'
        'ISIN | ISIN Description | Coupon Rate | Maturity Date | '
        'Face Value per bond (₹) | No. of Bonds | Market Price (₹) | Value (₹)\n'
        'INE706Q01061 | 9.25% SUNRISE CAPITAL LTD NCD | 9.25% | 20-Jun-2029 | '
        '1,000.00 | 10 | 1,002.00 | 10,020.00\n',
      );
      final b = _by(cas, 'INE706Q01061');
      expect(b.security, DebtSecurity.corporateBond);
      expect(b.maturesOn, const CalDate(2029, 6, 20));
    });
  });

  group('gold bond units', () {
    test('"8 (grams)" and "5 gms" in the units column read as grams', () {
      final cas = parseDepositoryCas(
        '$_nsdlHead'
        'Government Securities (GS)\n'
        'ISIN | Security Name | Coupon | Maturity | Face Value (₹) | '
        'No. of Units | Market Price (₹) | Value (₹)\n'
        'IN0020210111 | SOVEREIGN GOLD BOND 2.50% 2021-22 SR-II | 2.50 | '
        '12-May-2029 | - | 8 (grams) | 7,500.00 | 60,000.00\n'
        'IN0020220222 | SGB 2.50% 2022-23 SR-I | 2.50 | 20-Jun-2030 | - | '
        '5 gms | 7,400.00 | 37,000.00\n',
      );
      final a = _by(cas, 'IN0020210111');
      expect(a.security, DebtSecurity.goldBond);
      expect(a.units, 8);
      expect(a.valueMinor, 6000000);
      expect(a.maturesOn, const CalDate(2029, 5, 12));
      final b = _by(cas, 'IN0020220222');
      expect(b.units, 5);
      expect(b.valueMinor, 3700000);
      expect(cas.warnings, isEmpty);
    });

    test('guard: a units cell with no number at all still does not read', () {
      final cas = parseDepositoryCas(
        '$_nsdlHead'
        'Government Securities (GS)\n'
        'ISIN | Security Name | Coupon | Maturity | Face Value (₹) | '
        'No. of Units | Market Price (₹) | Value (₹)\n'
        'IN0020210333 | SGB 2.50% 2021-22 SR-IV | 2.50 | 12-May-2029 | - | '
        'grams | 7,500.00 | 60,000.00\n',
      );
      expect(cas.holdings, isEmpty);
      expect(cas.warnings, hasLength(1));
    });
  });

  group('face value and maturity in a type column', () {
    test('"SECURED NCD FV 10000 MAT 15-09-2030" gives both', () {
      final cas = parseDepositoryCas(
        '$_cdslHead'
        'ISIN | Security Name | Type | Quantity | Rate (Rs) | Value (Rs)\n'
        'INE807R07079 | 8.75% MERIDIAN FINVEST LTD NCD | SECURED NCD FV 10000 '
        'MAT 15-09-2030 | 4 | 10,050.00 | 40,200.00\n'
        'INE808S01087 | MERIDIAN BONDS HOLDINGS LTD | EQUITY SHARES | 25 | '
        '400.00 | 10,000.00\n',
      );
      final b = _by(cas, 'INE807R07079');
      expect(b.faceValueMinor, 1000000);
      expect(b.maturesOn, const CalDate(2030, 9, 15));
      expect(b.couponBps, 875);
      // Guard: the equity whose type cell says so stays skipped.
      expect(cas.holdings, hasLength(1));
      expect(cas.skippedEquities, 1);
    });

    test('guard: a type cell with no FV or maturity adds neither', () {
      final cas = parseDepositoryCas(
        '$_cdslHead'
        'ISIN | Security Name | Type | Quantity | Rate (Rs) | Value (Rs)\n'
        'INE909T07095 | 9.10% ATLAS LEASING LTD NCD | DEBENTURES | 6 | '
        '1,000.00 | 6,000.00\n',
      );
      final b = _by(cas, 'INE909T07095');
      expect(b.faceValueMinor, isNull);
      expect(b.maturesOn, isNull);
      expect(b.maturityYear, isNull);
    });
  });

  group('maturity year inside a bond name', () {
    test('"8.10% ... 2032 BONDS" and "... NCD 2034" give the year', () {
      final cas = parseDepositoryCas(
        '$_cdslHead'
        'ISIN | Security | Face Value | Balance | Price | Value\n'
        'INE111U08AB1 | 8.10% HILLSIDE POWER CORPORATION LTD 2032 BONDS | '
        '1,00,000.00 | 1.000 | 1,00,800.00 | 1,00,800.00\n'
        'INE222V07CD2 | 7.90% COASTAL RAIL FINANCE LTD NCD 2034 | 1,000.00 | '
        '50.000 | 1,001.00 | 50,050.00\n',
      );
      expect(_by(cas, 'INE111U08AB1').maturityYear, 2032);
      expect(_by(cas, 'INE222V07CD2').maturityYear, 2034);
    });

    test('guard: an issue year or a series year is not the maturity', () {
      final cas = parseDepositoryCas(
        '$_cdslHead'
        'ISIN | Security | Face Value | Balance | Price | Value\n'
        'INE333W08EF3 | 8.25% RIDGE FINANCE LTD BONDS SERIES 2024-25 | '
        '1,000.00 | 10.000 | 1,000.00 | 10,000.00\n'
        'INE444X07GH4 | 8.60% DELTA CREDIT LTD 2023 SR-IV NCD | 1,000.00 | '
        '10.000 | 1,000.00 | 10,000.00\n',
      );
      expect(_by(cas, 'INE333W08EF3').maturityYear, isNull);
      expect(_by(cas, 'INE444X07GH4').maturityYear, isNull);
    });
  });
}
