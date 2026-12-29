// Depository CAS parser (#626): layouts beyond the original samples. All
// text is synthetic (made-up issuers, ISIN-shaped codes, round numbers).
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/depository_cas.dart';

DepositoryHolding _by(DepositoryCas c, String isin) =>
    c.holdings.singleWhere((h) => h.isin == isin);

void main() {
  test('NSDL pipe table read by its column names, in any order', () {
    final cas = parseDepositoryCas('''
NSDL Consolidated Account Statement
Statement Date: 31/12/2026
NSDL Demat Account - 1
Corporate Bonds
ISIN | Security Name | Quantity | Face Value | Coupon Rate | Maturity Date | Market Price | Market Value
INE000Z07AA1 | SAMPLE NBFC LIMITED SR V NCD | 20 | 1,000.00 | 9.60 | 15-03-2029 | 1,010.00 | 20,200.00
INE000Z08BB2 | DEMO BANK LIMITED AT1 BONDS | 1 | 10,00,000.00 | 8.40 | Perpetual | 9,95,000.00 | 9,95,000.00
''');
    expect(cas.depository, Depository.nsdl);
    expect(cas.statementDate, const CalDate(2026, 12, 31));
    expect(cas.warnings, isEmpty);
    final a = _by(cas, 'INE000Z07AA1');
    expect(a.units, 20);
    expect(a.faceValueMinor, 100000);
    expect(a.couponBps, 960);
    expect(a.maturesOn, const CalDate(2029, 3, 15));
    expect(a.valueMinor, 2020000);
    final p = _by(cas, 'INE000Z08BB2');
    expect(p.perpetual, isTrue);
    expect(p.couponBps, 840, reason: 'the coupon comes from its column');
    expect(p.maturesOn, isNull);
    expect(bondMetaFromHolding(p)!.maturesOn, perpetualMaturity);
  });

  test('pipe table without coupon or maturity: both from the name', () {
    final cas = parseDepositoryCas('''
NSDL CONSOLIDATED ACCOUNT STATEMENT
For the half year ended 31 March 2027
Corporate Bonds
ISIN | Security | No. of Bonds | Market Price (Rs.) | Value (Rs.)
INE111Y07CC3 | MOCK FINANCE LIMITED SR II 9.90 NCD 15MR29 FVRS1000 | 12 | 1,002.50 | 12,030.00
Government Securities
ISIN | Security | No. of Units | Market Price (Rs.) | Value (Rs.)
IN0022222229 | GOI 6.54% 2032 | 500 | 97.10 | 48,550.00
''');
    expect(cas.statementDate, const CalDate(2027, 3, 31));
    final b = _by(cas, 'INE111Y07CC3');
    expect(b.couponBps, 990);
    expect(b.faceValueMinor, 100000);
    expect(b.maturesOn, const CalDate(2029, 3, 15));
    final g = _by(cas, 'IN0022222229');
    expect(g.security, DebtSecurity.government);
    expect(g.couponBps, 654);
    expect(g.maturesOn, isNull);
    expect(g.maturityYear, 2032);
    // Year only: 31 December of that year, an estimate the user can change.
    expect(bondMetaFromHolding(g)!.maturesOn, const CalDate(2032, 12, 31));
  });

  test('NSDL gold bond table with no face value column', () {
    final cas = parseDepositoryCas('''
NSDL
National Securities Depository Limited
Statement for the period from 01-Dec-2026 to 31-Dec-2026
Sovereign Gold Bonds (S)
ISIN Security Name Coupon Rate Maturity Date No. of Units (grams) Market Price per unit(₹) Value in ₹
IN0033333334 SGB 2.50% 2031 SR-III 2.50 12-06-2031 10 13,000.00 130,000.00
''');
    final s = _by(cas, 'IN0033333334');
    expect(s.security, DebtSecurity.goldBond);
    expect(s.units, 10);
    expect(s.couponBps, 250);
    expect(s.maturesOn, const CalDate(2031, 6, 12));
    expect(s.valueMinor, 13000000);
  });

  test('all caps CDSL header and years in names', () {
    final cas = parseDepositoryCas('''
CENTRAL DEPOSITORY SERVICES (INDIA) LIMITED
CONSOLIDATED ACCOUNT STATEMENT
HOLDING STATEMENT AS ON 30-11-2026
ISIN Security Current Bal Free Bal Market Price / Face Value Value (`)
IN0044444445 7.18% KERALA SDL 2034 300.000 300.000 101.20 30,360.00
IN0055555556 SGB 2.50% 2029 SR-II 5.000 5.000 13,100.00 65,500.00
''');
    expect(cas.depository, Depository.cdsl);
    expect(_by(cas, 'IN0044444445').maturityYear, 2034);
    final gold = _by(cas, 'IN0055555556');
    expect(gold.security, DebtSecurity.goldBond);
    expect(gold.maturityYear, 2029);
  });

  test('an issue year written as a financial year is not a maturity year', () {
    final cas = parseDepositoryCas('''
NSDL Consolidated Account Statement
Statement Date: 30/11/2026
Sovereign Gold Bonds
ISIN | Security | Units | Market Price (Rs.) | Value (Rs.)
IN0066666667 | SOVEREIGN GOLD BONDS 2022-23 SR I 2.50% | 8 | 13,000.00 | 1,04,000.00
''');
    final g = _by(cas, 'IN0066666667');
    // Eight years from the 2022 issue, never "2022" or "2023" itself.
    expect(g.maturityYear, 2030);
  });
}
