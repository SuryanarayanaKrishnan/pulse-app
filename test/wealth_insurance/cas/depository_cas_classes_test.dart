// Depository CAS parser (#630): statement date and wrapped-name classes
// from the second unseen batch, written as fresh variants. All text is
// synthetic (made-up issuers, ISIN-shaped codes, round numbers).
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/depository_cas.dart';

DepositoryHolding _by(DepositoryCas c, String isin) =>
    c.holdings.singleWhere((h) => h.isin == isin);

const _debtTable = '''
Corporate Bonds
ISIN | Security | Maturity Date | Coupon | No. of Bonds | Face Value | Market Value
INE111A07AA1 | SAMPLE HOUSING LTD 9.10% NCD | 10-10-2029 | 9.10% | 25 | 1,000.00 | 25,500.00
''';

void main() {
  group('statement date', () {
    test('"for the period ... to ..." takes the end', () {
      final cas = parseDepositoryCas(
        'NSDL Consolidated Account Statement\n'
        'For the period 01-Oct-2026 to 31-Oct-2026\n$_debtTable',
      );
      expect(cas.statementDate, const CalDate(2026, 10, 31));
    });

    test('a period with spaced dates and a dash between them', () {
      final cas = parseDepositoryCas(
        'NSDL Consolidated Account Statement\n'
        'Statement period: 1 Jul 2026 - 30 Sep 2026\n$_debtTable',
      );
      expect(cas.statementDate, const CalDate(2026, 9, 30));
    });

    test('"statement as on dd-mm-yyyy"', () {
      final cas = parseDepositoryCas(
        'NATIONAL SECURITIES DEPOSITORY LIMITED\n'
        'Consolidated Account Statement as on 15-11-2026\n$_debtTable',
      );
      expect(cas.statementDate, const CalDate(2026, 11, 15));
    });

    test('holdings valued "as on" a date when nothing else dates it', () {
      final cas = parseDepositoryCas(
        'NSDL Consolidated Account Statement\n'
        'Value of your holdings as on 28-Feb-2027\n$_debtTable',
      );
      expect(cas.statementDate, const CalDate(2027, 2, 28));
    });

    test('a period line without two dates dates nothing', () {
      final cas = parseDepositoryCas(
        'NSDL Consolidated Account Statement\n'
        'Holding period - see notes\n$_debtTable',
      );
      expect(cas.statementDate, isNull);
    });
  });

  group('a wrapped bond name', () {
    test('pipe row whose name ends on the next line keeps the holding', () {
      final cas = parseDepositoryCas('''
NSDL Consolidated Account Statement as on 31-12-2026
Debt Securities - Bonds / Debentures
ISIN | Security | Maturity Date | Coupon | No. of Bonds | Face Value (₹) | Market Value (₹)
INE222B07BB2 | SAMPLE RURAL ELECTRIFICATION CORPORATION LIMITED | 15-02-2034 | 7.35% | 40 | 1,000.00 | 41,200.00
SERIES 2025 TAX FREE
INE333C07CC3 | DEMO INFRA LTD 8.20% NCD | 01-06-2031 | 8.20% | 10 | 1,000.00 | 10,150.00
Equity Shares
ISIN | Company | Quantity | Market Price | Market Value (₹)
INE444D01DD4 | SAMPLE STEEL LIMITED | 15 | 500.00 | 7,500.00
''');
      expect(cas.holdings.map((h) => h.isin), ['INE222B07BB2', 'INE333C07CC3']);
      final a = _by(cas, 'INE222B07BB2');
      expect(a.security, DebtSecurity.corporateBond);
      expect(a.units, 40);
      expect(a.couponBps, 735, reason: 'a "7.35%" cell is the coupon');
      expect(a.maturesOn, const CalDate(2034, 2, 15));
      expect(a.valueMinor, 4120000);
      expect(a.name, contains('TAX FREE'));
      expect(cas.skippedEquities, 1);
    });

    test('a bond name wrapped with no section heading is still a bond', () {
      final cas = parseDepositoryCas('''
NSDL Consolidated Account Statement as on 31-12-2026
ISIN | Security | Maturity Date | Coupon | No. of Bonds | Market Value (₹)
INE555E07EE5 | SAMPLE POWER FINANCE CORPORATION LIMITED SERIES | 10-01-2036 | 7.60% | 100 | 1,02,500.00
2026 TAX FREE
''');
      final a = _by(cas, 'INE555E07EE5');
      expect(a.security, DebtSecurity.corporateBond);
      expect(a.couponBps, 760);
    });

    test('a header line after a row is not glued to its name', () {
      final cas = parseDepositoryCas('''
NSDL Consolidated Account Statement as on 31-12-2026
Corporate Bonds
ISIN | Security | Maturity Date | Coupon | No. of Bonds | Market Value (₹)
INE666F07FF6 | SAMPLE CAPITAL LTD 9.00% NCD | 10-01-2030 | 9.00% | 5 | 5,100.00
NSDL DEMAT ACCOUNT - 2
''');
      expect(_by(cas, 'INE666F07FF6').name, 'SAMPLE CAPITAL LTD 9.00% NCD');
    });
  });
}
