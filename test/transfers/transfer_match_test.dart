import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/account_digits.dart';
import 'package:pulse/core/engine/bill_match.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/transfer_match.dart';
import 'package:pulse/core/engine/types.dart';

void main() {
  final t0 = DateTime.utc(2026, 11, 10, 8);
  const live = MoveRate(23.1, live: true);
  const stale = MoveRate(23.5, live: false);

  MoveLine out(
    int minor,
    String text, {
    String ccy = 'AED',
    String account = 'uae',
    String? last4 = '1234',
    bool shop = false,
  }) => MoveLine(
    id: 'out-$account-$minor',
    accountId: account,
    direction: Direction.debit,
    amountMinor: minor,
    currency: ccy,
    at: t0,
    text: text,
    last4: last4,
    isShop: shop,
  );
  MoveLine into(
    int minor,
    String text, {
    String ccy = 'INR',
    String account = 'nre',
    String? last4 = '4321',
    Duration after = const Duration(hours: 5),
    bool pay = false,
  }) => MoveLine(
    id: 'in-$account-$minor',
    accountId: account,
    direction: Direction.credit,
    amountMinor: minor,
    currency: ccy,
    at: t0.add(after),
    text: text,
    last4: last4,
    isPay: pay,
  );

  group('across currencies', () {
    test('the amount the transfer named is what arrived: sure', () {
      final m = matchMove(
        out(1000000, 'AED 10,000.00 sent. Beneficiary gets INR 2,31,000.00'),
        into(23100000, 'INR 2,31,000.00 credited to A/c XX4321 NEFT'),
        rate: live,
      );
      expect(m.fit, TransferFit.sure);
      expect(m.rate, closeTo(23.1, 0.001));
    });

    test('the same bank reference on both sides: sure', () {
      final m = matchMove(
        out(1000000, 'Outward remittance AED 10,000 Ref FT2631500912'),
        into(22850000, 'Inward remittance INR 2,28,500 Ref FT2631500912'),
        rate: stale,
      );
      expect(m.fit, TransferFit.sure);
    });

    test('only the rate fits: asks', () {
      final m = matchMove(
        out(1000000, 'AED 10,000.00 overseas transfer from XXXX1234'),
        into(22900000, 'INR 2,29,000 credited by NEFT inward remittance'),
        rate: live,
      );
      expect(m.fit, TransferFit.ask);
    });

    test('a built-in rate alone never makes it sure', () {
      final m = matchMove(
        out(1000000, 'Transfer to own account AED 10,000'),
        into(22900000, 'INR 2,29,000 credited by NEFT'),
        rate: stale,
      );
      expect(m.fit, isNot(TransferFit.sure));
    });

    test('a rate that does not fit: no', () {
      final m = matchMove(
        out(1000000, 'AED 10,000.00 overseas transfer'),
        into(15000000, 'INR 1,50,000 credited by NEFT'),
        rate: live,
      );
      expect(m.fit, TransferFit.no);
    });

    test('salary, interest and maturity are never the other side', () {
      for (final text in [
        'INR 2,31,000 credited SALARY NOV',
        'INR 2,31,000 credited FD maturity proceeds',
        'INR 2,31,000 credited refund from MERIDIAN AIR',
      ]) {
        expect(
          matchMove(
            out(1000000, 'AED 10,000 overseas transfer'),
            into(23100000, text),
            rate: live,
          ).fit,
          TransferFit.no,
          reason: text,
        );
      }
    });
  });

  group('one currency', () {
    test('a shared IMPS reference, fee taken: sure, with the fee', () {
      final m = matchMove(
        out(100590, 'IMPS 634512345678 A KUMAR', ccy: 'INR', account: 'nre'),
        into(
          100000,
          'Received by IMPS Ref 634512345678',
          account: 'sav',
          last4: '8765',
        ),
      );
      expect(m.fit, TransferFit.sure);
      expect(m.feeMinor, 590);
    });

    test('same amount, no proof: asks', () {
      final m = matchMove(
        out(5000000, 'IMPS to A KUMAR', ccy: 'INR', account: 'nre'),
        into(5000000, 'IMPS from A KUMAR', account: 'sav', last4: '8765'),
      );
      expect(m.fit, TransferFit.ask);
    });

    test('to one friend, from another, same amount: no', () {
      final m = matchMove(
        out(5000000, 'IMPS to RAHUL VERMA', ccy: 'INR', account: 'nre'),
        into(5000000, 'IMPS from PRIYA NAIR', account: 'sav', last4: '8765'),
      );
      expect(m.fit, TransferFit.no);
    });

    test('a purchase is never one side', () {
      final m = matchMove(
        out(50000, 'Purchase of AED 500 at CARREFOUR'),
        into(50000, 'AED 500 transfer received', ccy: 'AED'),
      );
      expect(m.fit, TransferFit.no);
    });

    test('the debit names an account that is not this one: no', () {
      final m = matchMove(
        out(50000, 'AED 500 transfer to account ending 3052'),
        into(50000, 'Inward transfer AED 500', ccy: 'AED', last4: '7701'),
      );
      expect(m.fit, TransferFit.no);
    });
  });

  test('two accounts fit equally well: asks instead of picking', () {
    final hit = pickOtherSide(
      out(1000000, 'Transfer to own account AED 10,000'),
      [
        into(1000000, 'transfer from own account', ccy: 'AED', account: 'a'),
        into(1000000, 'transfer from own account', ccy: 'AED', account: 'b'),
      ],
    );
    expect(hit!.match.fit, TransferFit.ask);
  });

  test('a route confirmed before needs no question', () {
    final hit = pickOtherSide(
      out(1000000, 'AED 10,000 overseas transfer'),
      [into(23000000, 'INR 2,30,000 credited NEFT inward')],
      rateFor: (_, _) => live,
      knownRoute: (a, b) => a == 'uae' && b == 'nre',
    );
    expect(hit!.match.fit, TransferFit.sure);
  });

  group('card bills', () {
    OpenBill bill(String id, int total, int min, {int paid = 0}) => OpenBill(
      accountId: id,
      currency: 'AED',
      dueOn: const CalDate(2026, 11, 25),
      statementOn: const CalDate(2026, 11, 1),
      totalMinor: total,
      minMinor: min,
      paidMinor: paid,
    );
    BillAnswer match(int minor, List<OpenBill> bills, {String? named}) =>
        matchCardBill(
          amountMinor: minor,
          currency: 'AED',
          on: const CalDate(2026, 11, 20),
          bills: bills,
          cardIds: [for (final b in bills) b.accountId],
          namedCardId: named,
        );

    test('the card whose bill is exactly that', () {
      final a = match(245000, [
        bill('a', 245000, 12250),
        bill('b', 90000, 5000),
      ]);
      expect(a.match!.accountId, 'a');
      expect(a.match!.kind, BillPaymentKind.full);
    });
    test('the minimum of one card', () {
      final a = match(5000, [bill('a', 245000, 12250), bill('b', 90000, 5000)]);
      expect(a.match!.accountId, 'b');
      expect(a.match!.kind, BillPaymentKind.minimum);
    });
    test('two cards owe the same: both are offered', () {
      final a = match(90000, [bill('a', 90000, 4500), bill('b', 90000, 5000)]);
      expect(a.match, isNull);
      expect(a.choices, ['a', 'b']);
    });
    test('named card: part, then the rest, then too much', () {
      final b = [bill('a', 245000, 12250), bill('b', 1, 1)];
      expect(match(100000, b, named: 'a').match!.kind, BillPaymentKind.part);
      expect(
        match(145000, [
          bill('a', 245000, 12250, paid: 100000),
        ], named: 'a').match!.kind,
        BillPaymentKind.full,
      );
      expect(match(300000, b, named: 'a').match!.kind, BillPaymentKind.over);
    });
  });

  group('whose account a message is about', () {
    for (final (text, dir, want) in [
      (
        'You have sent AED 15,000.00 to your account ending 3390 in India '
            'from account ***1146.',
        Direction.debit,
        '1146',
      ),
      (
        'Paid from: Account XXXXXXX052001 Paid to: Credit Card XXXX3346',
        Direction.debit,
        '2001',
      ),
      ('Your ADIB A/C XXX618 has been debited', Direction.debit, '618'),
      (
        'INR 1,000 CREDITED to XXXX8702 by Sender A/c XXXX1200',
        Direction.credit,
        '8702',
      ),
    ]) {
      test(text, () => expect(ownAccountDigits(text, dir), want));
    }

    test('one message, both own accounts', () {
      final n = parseOwnTransferNotice(
        'AED 2,000.00 has been transferred from your account ending 5678 to '
        'your account ending 9012.',
      )!;
      expect(n.amountMinor, 200000);
      expect((n.fromDigits, n.toDigits), ('5678', '9012'));
    });
    test('scheduled, failed and to a card: not one', () {
      for (final s in [
        'AED 2,000 will be transferred from your account 5678 to your account 9012',
        'Transfer of AED 2,000 from your account 5678 to your account 9012 failed',
        'AED 700.00 has been transferred from your account 5678 to your credit card 4321',
      ]) {
        expect(parseOwnTransferNotice(s), isNull, reason: s);
      }
    });
  });
}
