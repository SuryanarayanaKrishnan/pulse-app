import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/deposit_mail.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/engine/mail_wealth.dart';

/// FD advice classes from the second unseen batch (#630), written as fresh
/// variants of each class (not copies of the batch): one-paragraph advices,
/// spaced dash label rows, one-line opened/renewed advices, maturity notices
/// that show only the payout, and an Arabic first line. Synthetic only.

DepositAdvice? _read(String from, String subject, String body) =>
    detectDepositAdvice(from: from, subject: subject, body: body);

ManualHolding _fd(String id, {int principal = 20000000}) => ManualHolding(
  id: id,
  kind: DepositMeta.kind,
  name: 'HSBC UAE',
  currency: 'AED',
  meta: DepositMeta(
    bank: 'HSBC UAE',
    principalMinor: principal,
    rateBps: 400,
    startOn: const CalDate(2025, 12, 1),
    maturesOn: const CalDate(2026, 12, 1),
  ).toJson(),
);

const _received = CalDate(2026, 12, 3);

void main() {
  group('one-paragraph advices', () {
    test('booking sentence with start and maturity in prose', () {
      final a = _read(
        'Kotak Mahindra Bank <fd.alerts@kotak.com>',
        'Fixed deposit booked',
        'Dear Customer,\n\nThis is to confirm the booking of your fixed '
            'deposit of INR 2,00,000.00 for 400 days at 7.25% p.a., '
            'commencing on 03/12/2026 and maturing on 07/01/2028.\n'
            'FD number ending 5521.\n\nRegards,\nKotak Mahindra Bank',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 20000000);
      expect(a.rateBps, 725);
      expect(a.startOn, const CalDate(2026, 12, 3));
      expect(a.maturityDate, const CalDate(2028, 1, 7));
      expect(a.last4, '5521');
      expect(depositMetaFromAdvice(a), isNotNull);
    });

    test('renewal sentence: start date read after "starting"', () {
      final a = _read(
        'RAKBANK <deposits@rakbank.ae>',
        'Deposit rolled over',
        'Dear Client, we confirm the renewal of your term deposit of '
            'AED 80,000.00 for 6 months at 3.90% p.a., starting 14 Jan 2027 '
            'and maturing on 14 Jul 2027. Deposit reference ending 0042.',
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(a.startOn, const CalDate(2027, 1, 14));
      expect(a.maturityDate, const CalDate(2027, 7, 14));
      expect(a.principalMinor, 8000000);
    });

    test('"will be opened" is not an opened advice', () {
      expect(
        _read(
          'ADCB <alerts@adcb.com>',
          'Your request',
          'Dear Customer, your fixed deposit XXXX4411 will be opened on '
              '12 Jan 2027 once the funds of AED 10,000 reach your account.',
        ),
        isNull,
      );
    });
  });

  group('spaced dash label rows', () {
    test('principal and maturity value are never swapped', () {
      final a = _read(
        'Federal Bank <fd@federalbank.co.in>',
        'Deposit renewed',
        [
          'Dear Customer,',
          'Your deposit has been renewed on the terms below.',
          'Deposit No – XXXXXX7310',
          'Principal Amount – Rs. 1,50,000.00',
          'ROI – 7.40%',
          'Period – 2 Years',
          'Start Date – 01-12-2026',
          'Maturity Value – Rs. 1,73,270.00',
          'Regards,',
          'Federal Bank',
        ].join('\n'),
      )!;
      expect(a.kind, DepositAdviceKind.renewed);
      expect(a.principalMinor, 15000000);
      expect(a.maturityAmountMinor, 17327000);
      expect(a.rateBps, 740);
      expect(a.startOn, const CalDate(2026, 12, 1));
      expect(a.maturityDate, const CalDate(2028, 12, 1));
      expect(a.last4, '7310');
    });

    test('a sentence with a dash in it is not a label', () {
      final a = _read(
        'Emirates NBD <noreply@emiratesnbd.com>',
        'Fixed deposit opened',
        [
          'Your Fixed Deposit has been opened - thank you for banking with us.',
          'Deposit Number - XXXX9001',
          'Deposit Amount - AED 40,000.00',
          'Rate - 4.00%',
          'Value Date - 2 December 2026',
          'Maturity Date - 2 June 2027',
        ].join('\n'),
      )!;
      expect(a.principalMinor, 4000000);
      expect(a.startOn, const CalDate(2026, 12, 2));
      expect(a.maturityDate, const CalDate(2027, 6, 2));
    });
  });

  group('one-line advices', () {
    test('renewed/opened with an amount, advice attached', () {
      final a = _read(
        'Axis Bank <alerts@axisbank.com>',
        'Term deposit advice',
        'Dear Customer,\nFixed Deposit of INR 75,000 renewed/opened under '
            'a/c XXXXXX5521; advice attached (password protected).\n'
            'Regards, Axis Bank',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.openedOrRenewed, isTrue);
      expect(a.principalMinor, 7500000);
      expect(a.last4, '5521');
    });

    test('opened today with no money: detected, never a holding', () {
      final a = _read(
        'Emirates Islamic <noreply@emiratesislamic.ae>',
        'Your deposit advice',
        'Dear Customer, the advice for your Wakala deposit XXXXXX8890 '
            'opened today is attached.',
      )!;
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.last4, '8890');
      expect(a.hasPrincipal, isFalse);
      expect(a.principal, isNull);
      expect(depositMetaFromAdvice(a, fallbackStart: _received), isNull);
    });

    test('no money and no deposit number is not an advice', () {
      expect(
        _read(
          'Emirates Islamic <noreply@emiratesislamic.ae>',
          'Your deposit advice',
          'Dear Customer, your fixed deposit has been opened/renewed.',
        ),
        isNull,
      );
    });
  });

  group('maturity notices that show only the payout', () {
    const body =
        'Dear Customer,\n\nYour term deposit ending 4321 matured on 01 Dec '
        '2026 and AED 208,000.00 has been credited to your account ending '
        '9876.\n\nRegards,\nHSBC UAE';

    test('reads the payout and the deposit number, not the account', () {
      final a = _read('HSBC UAE <alerts@hsbc.ae>', 'Deposit matured', body)!;
      expect(a.kind, DepositAdviceKind.matured);
      expect(a.maturityAmountMinor, 20800000);
      expect(a.hasPrincipal, isFalse);
      expect(a.last4, '4321');
      expect(depositMetaFromAdvice(a, fallbackStart: _received), isNull);
    });

    test('closes the matched deposit, never adds one', () {
      final a = _read('HSBC UAE <alerts@hsbc.ae>', 'Deposit matured', body)!;
      expect(
        planDepositAdvice(a, const [], const {}, received: _received),
        isA<NoDepositAction>(),
      );
      // Same bank but no key and the principal unknown: no guess.
      expect(
        planDepositAdvice(a, [_fd('h1')], const {}, received: _received),
        isA<NoDepositAction>(),
      );
      final keyed = planDepositAdvice(
        a,
        [_fd('h1'), _fd('h2', principal: 5000000)],
        {'hsbc uae|4321': 'h2'},
        received: _received,
      );
      expect((keyed as DepositCloseOffer).holding.id, 'h2');
      expect(keyed.advice.maturityAmountMinor, 20800000);
    });

    test('a reminder that proceeds will be credited is not a maturity', () {
      expect(
        _read(
          'HSBC UAE <alerts@hsbc.ae>',
          'Your deposit',
          'Dear Customer, the maturity proceeds of AED 208,000.00 for term '
              'deposit XXXX4321 will be credited on 01 Dec 2026.',
        ),
        isNull,
      );
    });
  });

  test('an Arabic first line before the English body', () {
    final a = _read(
      'United Arab Bank <info@uab.ae>',
      'Deposit confirmation',
      'نشكركم على ثقتكم\nDear Customer,\nWe confirm the opening of your '
          'Term Deposit.\nDeposit Number: XXXX2468\nDeposit Amount: '
          'AED 60,000.00\nProfit Rate: 4.10%\nStart Date: 05/12/2026\n'
          'Maturity Date: 05/12/2027',
    )!;
    expect(a.kind, DepositAdviceKind.opened);
    expect(a.principalMinor, 6000000);
    expect(a.rateBps, 410);
    expect(a.startOn, const CalDate(2026, 12, 5));
    expect(a.maturityDate, const CalDate(2027, 12, 5));
  });
}
