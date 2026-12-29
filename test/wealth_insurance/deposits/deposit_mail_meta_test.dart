import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/deposit_mail.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';

/// Deposit advice -> holding details (#555). Synthetic mails only.
void main() {
  test('tenure adds calendar months, clamped, then days', () {
    expect(
      addTenure(const CalDate(2026, 1, 31), 1, 0),
      const CalDate(2026, 2, 28),
    );
    expect(
      addTenure(const CalDate(2026, 5, 10), 12, 0),
      const CalDate(2027, 5, 10),
    );
    expect(
      addTenure(const CalDate(2026, 5, 10), 0, 444),
      const CalDate(2027, 7, 28),
    );
  });

  test('plain text Indian advice with tenure only becomes a holding', () {
    final a = detectDepositAdvice(
      from: 'HDFC Bank InstaAlerts <alerts@hdfcbank.net>',
      subject: 'Fixed Deposit booked',
      body: [
        'Dear Customer,',
        'Your Fixed Deposit has been booked successfully.',
        'FD No.: XXXXXXX4321',
        'Deposit Amount: Rs. 1,50,000.00',
        'Rate of Interest: 7.10% p.a.',
        'Value Date: 05-11-2026',
        'Tenure: 1 Year 3 Months',
        'Interest Payout: Quarterly',
      ].join('\n'),
    )!;
    expect(a.kind, DepositAdviceKind.opened);
    expect(a.bank, 'HDFC Bank');
    expect(a.country, 'IN');
    expect(a.currency, 'INR');
    expect(a.principalMinor, 15000000);
    expect(a.rateBps, 710);
    expect(a.tenureMonths, 15);
    expect(a.maturesOn, isNull);
    expect(a.maturityDate, const CalDate(2028, 2, 5));
    expect(a.matchKey, 'hdfc bank|4321');
    final m = depositMetaFromAdvice(a)!;
    expect(m.principalMinor, 15000000);
    expect(m.startOn, const CalDate(2026, 11, 5));
    expect(m.maturesOn, const CalDate(2028, 2, 5));
    expect(m.compounding, Compounding.quarterly);
    expect(m.payout, DepositPayout.periodic);
    expect(m.bank, 'HDFC Bank');
  });

  test('UAE advice defaults to interest at maturity', () {
    final a = detectDepositAdvice(
      from: 'Emirates NBD <noreply@emiratesnbd.com>',
      subject: 'Your Fixed Deposit has been renewed',
      body:
          '<p>Your Fixed Deposit XXXX9876 has been renewed for AED 80,000.00 '
          'at 4.10% p.a. from 2nd March 2026 till 2nd March 2027.</p>'
          '<p>Grow your savings: rates up to 5% p.a. T&amp;C apply.</p>',
    )!;
    expect(a.kind, DepositAdviceKind.renewed);
    expect(a.rateBps, 410);
    expect(a.startOn, const CalDate(2026, 3, 2));
    expect(a.maturesOn, const CalDate(2027, 3, 2));
    final m = depositMetaFromAdvice(a)!;
    expect(m.compounding, Compounding.atMaturity);
    expect(m.payout, DepositPayout.cumulative);
  });

  test('no holding without a rate or a start date', () {
    const a = DepositAdvice(
      kind: DepositAdviceKind.matured,
      bank: 'ADCB',
      country: 'AE',
      currency: 'AED',
      principalMinor: 100,
      maturesOn: CalDate(2027, 1, 1),
    );
    expect(depositMetaFromAdvice(a), isNull);
    expect(
      depositMetaFromAdvice(
        const DepositAdvice(
          kind: DepositAdviceKind.opened,
          bank: 'ADCB',
          country: 'AE',
          currency: 'AED',
          principalMinor: 100,
          rateBps: 400,
          tenureMonths: 6,
        ),
        fallbackStart: const CalDate(2026, 12, 1),
      )?.maturesOn,
      const CalDate(2027, 6, 1),
    );
  });

  test('a rate promotion with a deposit number is still not an advice', () {
    expect(
      detectDepositAdvice(
        from: 'ADCB <adcb.alerts@adcb.com>',
        subject: 'Special rates on Term Deposits',
        body:
            '<p>Book a Term Deposit today at 4.75% p.a.</p>'
            '<table><tr><td>Tenure</td><td>12 Months</td></tr>'
            '<tr><td>Minimum Amount</td><td>AED 10,000</td></tr></table>',
      ),
      isNull,
    );
  });
}
