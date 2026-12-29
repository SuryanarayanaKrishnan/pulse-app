import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/deposit_mail.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/engine/mail_wealth.dart';

/// FD advice classes from the third unseen batch (#641), written as fresh
/// variants of each class in new wording (not copies of the batch): a
/// matured deposit that "has been closed", header-row-then-value-row
/// tables read by column, "previous rate" rows, proceeds in one-line
/// advices, deposit numbers in " - " rows and a matured advice with no
/// principal. Each class has an overreach guard. Synthetic only.

DepositAdvice? _read(String from, String subject, String body) =>
    detectDepositAdvice(from: from, subject: subject, body: body);

const _received = CalDate(2026, 12, 5);

ManualHolding _fd(String id, {int principal = 15000000}) => ManualHolding(
  id: id,
  kind: DepositMeta.kind,
  name: 'Mashreq',
  currency: 'AED',
  meta: DepositMeta(
    bank: 'Mashreq',
    principalMinor: principal,
    rateBps: 410,
    startOn: const CalDate(2025, 12, 1),
    maturesOn: const CalDate(2026, 12, 1),
  ).toJson(),
);

String _table(List<String> heads, List<String> vals) =>
    '<table><tr>${[for (final h in heads) '<th>$h</th>'].join()}</tr>'
    '<tr>${[for (final v in vals) '<td>$v</td>'].join()}</tr></table>';

void main() {
  group('matured, not closed early', () {
    test('"matured on ... and the account has been closed" is matured', () {
      final a = _read(
        'Mashreq <alerts@mashreq.com>',
        'Your deposit',
        'Dear Client,\nYour fixed deposit matured on 01-12-2026 and the '
            'account has been closed.\nDeposit Number: XXXX4410\n'
            'Principal: AED 150,000.00\nMaturity Value: AED 156,150.00\n',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.maturityAmountMinor, 15615000);
      expect(a.last4, '4410');
    });

    test('"reached its maturity date ... and was closed" is matured', () {
      final a = _read(
        'HDFC Bank <alerts@hdfcbank.net>',
        'FD update',
        'Dear Customer, FD XXXX2207 of Rs 2,50,000 reached its maturity '
            'on 30/11/2026 and was closed. The proceeds of Rs 2,68,400.00 '
            'have been credited to your account XXXX9911.',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.last4, '2207');
      expect(a.maturityAmountMinor, 26840000);
    });

    test('guard: "premature closure before maturity" stays premature', () {
      final a = _read(
        'Mashreq <alerts@mashreq.com>',
        'Deposit closure',
        'Dear Client,\nPremature closure of your fixed deposit before '
            'maturity has been processed and the deposit has been closed.\n'
            'Deposit Number: XXXX4410\nPrincipal: AED 150,000.00\n'
            'Amount Credited: AED 151,020.00\n',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
    });

    test('guard: "would have matured on" is a closure', () {
      final a = _read(
        'Mashreq <alerts@mashreq.com>',
        'Deposit closure',
        'Dear Client,\nYour fixed deposit XXXX4410, which would have matured '
            'on 10 Jan 2027, has been closed.\nPrincipal: AED 150,000.00\n'
            'Amount Credited: AED 151,020.00\n',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
    });
  });

  test('guard: "closed before it reached maturity" is a closure', () {
    final a = _read(
      'Mashreq <alerts@mashreq.com>',
      'Deposit closure',
      'Dear Client,\nYour fixed deposit XXXX4410 was closed before it '
          'reached maturity.\nPrincipal: AED 150,000.00\n'
          'Amount Credited: AED 151,020.00\n',
    )!;
    expect(a.kind, DepositAdviceKind.closed);
  });

  group('header row then value row, read by column', () {
    test('unknown columns are skipped; the payout account is not the deposit', () {
      final a = _read(
        'Emirates NBD <alerts@emiratesnbd.com>',
        'Fixed deposit confirmation',
        '<html><body><p>We confirm the placement of your Fixed Deposit.</p>'
            '${_table(['Deposit No.', 'Principal', 'Interest Rate (% p.a.)', 'Value Date', 'Maturity Date', 'Maturity Value', 'Payout Account', 'Branch'], ['550011227734', 'AED 90,000.00', '4.15%', '02-Dec-2026', '02-Jun-2027', 'AED 91,862.50', 'XXXX0521', 'Deira'])}'
            '</body></html>',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 9000000);
      expect(a.rateBps, 415);
      expect(a.startOn, const CalDate(2026, 12, 2));
      expect(a.maturityDate, const CalDate(2027, 6, 2));
      expect(a.maturityAmountMinor, 9186250);
      expect(a.last4, '7734');
    });

    test('a closure table with penalty and credit columns', () {
      final a = _read(
        'Axis Bank <alerts@axisbank.com>',
        'Deposit closed',
        '<html><body><p>Your Fixed Deposit has been closed prematurely as '
            'requested.</p>'
            '${_table(['FD Number', 'Deposit Amount', 'Date of premature closure', 'Penalty rate', 'Net amount paid', 'Credit account', 'Customer ID'], ['918273645501', 'Rs. 4,00,000.00', '01-12-2026', '0.50%', 'Rs. 4,11,250.75', 'XXXX7781', '55443322'])}'
            '</body></html>',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.principalMinor, 40000000);
      expect(a.maturityAmountMinor, 41125075);
      expect(a.rateBps, isNull, reason: 'a penalty rate is not the rate');
      expect(a.last4, '5501');
    });

    test('guard: with no deposit number column, the credit account is '
        'never taken', () {
      final a = _read(
        'Mashreq <alerts@mashreq.com>',
        'Term deposit booked',
        '<html><body><p>Your term deposit has been booked successfully.</p>'
            '${_table(['Amount', 'Rate', 'Start Date', 'Maturity Date', 'Credit Account'], ['AED 40,000.00', '4.00%', '03-12-2026', '03-12-2027', 'XXXX6612'])}'
            '</body></html>',
      )!;
      expect(a.principalMinor, 4000000);
      expect(a.startOn, const CalDate(2026, 12, 3));
      expect(a.last4, isNull);
    });
  });

  group('rows about the term that ended', () {
    test('"Old Rate" and "Earlier maturity date" rows are ignored', () {
      final a = _read(
        'ADCB <alerts@adcb.com>',
        'Deposit renewal confirmation',
        'Dear Customer,\nYour fixed deposit has been renewed.\n'
            'Deposit Number: XXXX3021\nEarlier maturity date: 01 Dec 2026\n'
            'Old Rate: 4.40%\nPrincipal: AED 120,000.00\n'
            'Revised Rate: 4.05%\nStart Date: 01 Dec 2026\n'
            'Maturity Date: 01 Jun 2027\n',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(a.rateBps, 405);
      expect(a.maturityDate, const CalDate(2027, 6, 1));
    });

    test('a previous rate in a header table is skipped by column', () {
      final a = _read(
        'Federal Bank <alerts@federalbank.co.in>',
        'FD renewed',
        '<html><body><p>Your FD has been renewed on maturity.</p>'
            '${_table(['FD No', 'Old rate', 'Earlier maturity date', 'Amount', 'ROI', 'Renewal Date', 'Due Date'], ['XXXX8842', '7.30%', '05-12-2026', 'INR 3,00,000.00', '6.90% p.a.', '05-12-2026', '05-12-2027'])}'
            '</body></html>',
      )!;
      expect(a.rateBps, 690);
      expect(a.startOn, const CalDate(2026, 12, 5));
      expect(a.maturityDate, const CalDate(2027, 12, 5));
      expect(a.last4, '8842');
    });

    test('in prose, the rate after "previous rate of" is not taken', () {
      final a = _read(
        'RAKBANK <alerts@rakbank.ae>',
        'Deposit rolled over',
        'Dear Client, against a previous rate of 4.60%, your term deposit '
            'XXXX1903 of AED 75,000.00 has been rolled over at 4.20% p.a. '
            'for 6 months starting 02 Dec 2026.',
      )!;
      expect(a.rateBps, 420);
      expect(a.last4, '1903');
    });
  });

  group('proceeds in one-line advices', () {
    test('matured one-liner: "net proceeds ... paid"', () {
      final a = _read(
        'Mashreq <alerts@mashreq.com>',
        'Deposit matured',
        'Term deposit ...7781 for AED 60,000.00 matured on 02/12/2026; net '
            'proceeds AED 61,230.50 paid to your account XXXX0012.',
      )!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.principalMinor, 6000000);
      expect(a.maturityAmountMinor, 6123050);
      expect(a.last4, '7781');
    });

    test('closure one-liner: amount "was credited" after it', () {
      final a = _read(
        'Kotak Mahindra Bank <alerts@kotak.com>',
        'FD closed',
        'FD XXXX3390 of INR 5,00,000 closed before maturity on 01-12-2026. '
            'INR 5,12,400.00 was credited to your savings account.',
      )!;
      expect(a.kind, DepositAdviceKind.closed);
      expect(a.principalMinor, 50000000);
      expect(a.maturityAmountMinor, 51240000);
    });

    test('guard: an opening one-liner with "debited" keeps the principal', () {
      final a = _read(
        'Kotak Mahindra Bank <alerts@kotak.com>',
        'FD booked',
        'FD XXXX6640 of INR 1,50,000 has been booked on 02-12-2026 at 7.00% '
            'p.a. INR 1,50,000 debited from a/c XXXX1234.',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 15000000);
      expect(a.maturityAmountMinor, isNull);
      expect(a.last4, '6640');
    });
  });

  group('deposit number in " - " rows', () {
    test('"FD Account No - <full number>" and "Deposit Ref - XXXX"', () {
      final a = _read(
        'Bank of Baroda <alerts@bankofbaroda.co.in>',
        'Term deposit opened',
        'Dear Customer,\nYour term deposit has been opened.\n'
            'FD Account No - 334400778812\nAmount - INR 2,00,000.00\n'
            'Rate - 7.15%\nOpening Date - 01.12.2026\nTenure - 2 Years\n'
            'Debited from account - XXXX4466\n',
      )!;
      expect(a.last4, '8812');
      expect(a.maturityDate, const CalDate(2028, 12, 1));
      final b = _read(
        'Bank of Baroda <alerts@bankofbaroda.co.in>',
        'Term deposit opened',
        'Dear Customer,\nYour term deposit has been opened.\n'
            'Deposit Ref - XXXX6631\nAmount - INR 2,00,000.00\n'
            'Opening Date - 01.12.2026\n',
      )!;
      expect(b.last4, '6631');
    });

    test('guard: a "Debited from account - " row is never the deposit', () {
      final a = _read(
        'Bank of Baroda <alerts@bankofbaroda.co.in>',
        'Term deposit opened',
        'Dear Customer,\nYour term deposit has been opened.\n'
            'Debited from account - XXXX4466\nAmount - INR 2,00,000.00\n'
            'Opening Date - 01.12.2026\n',
      )!;
      expect(a.last4, isNull);
    });
  });

  group('matured advice with no principal', () {
    const body =
        'Dear Customer,\nYour deposit has matured and has been closed.\n'
        'Deposit A/c No. - XXXX7710\nMaturity Date - 01-12-2026\n'
        'Proceeds - AED 156,150.00\nCredited to account - XXXX0099\n';

    test('is read, with no principal and no holding of its own', () {
      final a = _read('Mashreq <alerts@mashreq.com>', 'Deposit matured', body)!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.hasPrincipal, isFalse);
      expect(a.maturityAmountMinor, 15615000);
      expect(a.last4, '7710');
      expect(depositMetaFromAdvice(a, fallbackStart: _received), isNull);
    });

    test('closes only a matched deposit, never adds one', () {
      final a = _read('Mashreq <alerts@mashreq.com>', 'Deposit matured', body)!;
      expect(
        planDepositAdvice(a, const [], const {}, received: _received),
        isA<NoDepositAction>(),
      );
      final keyed = planDepositAdvice(
        a,
        [_fd('h1'), _fd('h2', principal: 9000000)],
        {'mashreq|7710': 'h1'},
        received: _received,
      );
      expect((keyed as DepositCloseOffer).holding.id, 'h1');
    });
  });

  group('overreach: still not advices', () {
    test('an FD rate table in a promotion', () {
      expect(
        _read(
          'Mashreq <offers@mashreq.com>',
          'Fixed deposit rates for December',
          '<html><body><p>Grow your savings with a new fixed deposit.</p>'
              '<table><tr><th>Tenure</th><th>Interest Rate (% p.a.)</th>'
              '<th>Senior Citizen Rate</th></tr>'
              '<tr><td>1 year</td><td>4.25%</td><td>4.75%</td></tr>'
              '<tr><td>2 years</td><td>4.10%</td><td>4.60%</td></tr></table>'
              '<p>Book now in the app.</p></body></html>',
        ),
        isNull,
      );
    });

    test('an illustration table with an amount but no deposit', () {
      expect(
        _read(
          'Canara Bank <info@canarabank.com>',
          'See how your money can grow',
          '<html><body><p>Open a new fixed deposit today.</p>'
              '${_table(['Deposit Amount', 'Tenure', 'Rate', 'Maturity Value'], ['INR 1,00,000', '1 year', '7.00%', 'INR 1,07,190'])}'
              '</body></html>',
        ),
        isNull,
      );
    });

    test('a maturity reminder with a header table', () {
      expect(
        _read(
          'Emirates NBD <alerts@emiratesnbd.com>',
          'Your deposit',
          '<html><body><p>Your fixed deposit is maturing soon.</p>'
              '${_table(['Deposit No.', 'Principal', 'Maturity Date'], ['XXXX7734', 'AED 90,000.00', '02-Jun-2027'])}'
              '</body></html>',
        ),
        isNull,
      );
    });
  });
}
