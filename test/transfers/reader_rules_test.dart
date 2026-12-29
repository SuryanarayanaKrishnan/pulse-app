import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/account_digits.dart';
import 'package:pulse/core/engine/boilerplate.dart';
import 'package:pulse/core/engine/owner_name.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/core/engine/statement_card.dart';
import 'package:pulse/core/engine/statement_parser.dart';
import 'package:pulse/core/engine/transfer_match.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/local/returned_moves.dart';

/// Every name, number and amount here is made up (#699, #702, #706).
void main() {
  final at = DateTime.utc(2026, 12, 10, 9);
  (int, Direction, String?)? read(String t, [String from = 'a@adcb.com']) {
    final p = defaultParserRegistry.parse(t, sender: from, receivedAt: at);
    return p == null ? null : (p.amountMinor, p.direction, p.last4);
  }

  test('the digits before a mask are never the account', () {
    expect(tidyMasks('a/c 101-XXX-5520'), 'a/c XXXX5520');
    expect(tidyMasks('card 4567 12XX XXXX 8093'), 'card XXXX8093');
    expect(tidyMasks('card 5268********9273'), 'card 5268********9273');
  });

  test('the payee has digits too', () {
    expect(payeeDigits('sent to OMAR DEMO (IBAN ending 9917)'), '9917');
    expect(payeeDigits('sent to your account (ending 9917)'), isNull);
  });

  test('the person at both ends', () {
    expect(greetedName('Dear NOOR TESTA, your transfer'), 'noor testa');
    expect(greetedName('Dear Customer, your transfer'), isNull);
    expect(greetedName('Hi Noor, your transfer'), isNull);
    expect(otherEndIs('NEFT Cr from NOOR TESTA', 'noor testa'), isTrue);
    expect(otherEndIs('Dear NOOR TESTA, paid to DEWA', 'noor testa'), isFalse);
  });

  test('a bank named in full, short or by its code', () {
    expect(namesBank('NEFT/FDRL/2291', 'Federal Bank'), isTrue);
    expect(namesBank('Beneficiary bank: Emirates NBD', 'ENBD'), isTrue);
    expect(namesBank('Beneficiary: SBIDEMO', 'SBI'), isFalse);
  });

  test('standing lines under a mail are set aside, its own never', () {
    expect(
      withoutBoilerplate(
        'AED 20.00 was spent on card ending 1122. '
        'Demo Bank will never ask you for your password or one-time codes. '
        'Replies to this address are not read.',
      ),
      'AED 20.00 was spent on card ending 1122.',
    );
    expect(isOtpMessage('Use 482913 to pay AED 50. Never share it.'), isTrue);
  });

  test('a card receipt over the bank\'s standing lines is money in', () {
    expect(
      read(
        'Thank you for your Credit Card bill payment. Demo Bank. Dear NOOR, '
        'Payment of AED 1250.50 towards your Credit Card ending 1122 on '
        '09/12/2026 was received through Online Banking. In our emails, we '
        'will never ask you for confidential information. If you believe you '
        'received a fraudulent email please click below.',
      ),
      (125050, Direction.credit, '1122'),
    );
  });

  test('fields with no colons, and a row under its headings', () {
    expect(
      read(
        'Card transaction. Card Visa Gold **** 1122 Merchant Demo Cafe '
        'Amount AED 18.50 Date 09/12/2026 10:11 Status Approved',
      ),
      (1850, Direction.debit, '1122'),
    );
    expect(
      read(
        'Account credited. Credit notification Account Amount Remitter '
        'Value date XXXX3344 AED 900.00 NOOR TESTA 09/12/2026',
      ),
      (90000, Direction.credit, '3344'),
    );
  });

  test('offers, approvals and cancelled transfers are no payments', () {
    for (final t in [
      'Fast cash. Get AED 9,000 transferred to your account from the limit '
          'on your Credit Card ending 1122. Repay AED 800.00 per month.',
      'Your transaction needs your approval. Merchant: DEMO SHOP Amount: '
          'AED 119.00 Card: XXXX1122',
      'Your fund transfer was cancelled. No funds have left your account. '
          'Transferred from: Your account XXXX1122 Amount: AED 650.00',
      'Your year in spending. In 2026 you spent AED 18,412.00 with us.',
    ]) {
      expect(read(t), isNull, reason: t);
    }
  });

  test('a returned transfer is on the account it came back to', () {
    const t =
        'Your transfer to RAKBANK account ****5096 was returned by the '
        'beneficiary bank. AED 230.00 has been credited back to your CBD '
        'account ****2741 on 09.12.2026.';
    expect(read(t, 'alerts@cbd.ae'), (23000, Direction.credit, '2741'));
    expect(saysCameBack(t), isTrue);
    expect(saysCameBack('Refund of AED 230.00 credited'), isFalse);
  });

  test('one message about both accounts, two currencies', () {
    final n = parseOwnTransferNotice(
      'Your transfer between your own accounts was successful. From: '
      '101XXXXXX7719 (AED) Amount debited: AED 735.00 To: 101XXXXXX7727 (USD) '
      'Amount credited: USD 200.00 Exchange rate: 1 USD = 3.6750 AED',
    )!;
    expect((n.fromDigits, n.amountMinor, n.currency), ('7719', 73500, 'AED'));
    expect(
      (n.toDigits, n.arrivedMinor, n.arrivedCurrency),
      ('7727', 20000, 'USD'),
    );
  });

  test('a name either way round, and one a firm calls "yourself"', () {
    expect(otherEndIs('credited from TESTA NOOR', 'noor testa'), isTrue);
    expect(
      greetedName('You are sending 500.00 INR to NOOR TESTA (yourself).'),
      'noor testa',
    );
  });

  group('card statements by their totals', () {
    test('a box beside the rows does not lend its figures', () {
      final rows = cardRowsByTotals('''
Date         Details                        AED
03/11/2026   DEMO FASHION                640.00        Your limits
06/11/2026   PAYMENT                   2,754.10 CR     Total     25,000.00
08/11/2026   DEMO CAFE                    73.45        Cash      10,000.00
Previous balance 2,754.10    New charges 713.45    Payments 2,754.10
''');
      expect(
        [for (final r in rows!) (r.amountMinor, r.direction)],
        [
          (64000, Direction.debit),
          (275410, Direction.credit),
          (7345, Direction.debit),
        ],
      );
    });

    test('nothing adds up: nothing is guessed', () {
      expect(
        cardRowsByTotals('''
03/11/2026   DEMO FASHION                640.00
06/11/2026   DEMO SHOES                  100.00
08/11/2026   DEMO CAFE                    73.45
Previous balance 2,754.10    New charges 999.00    Payments 0.00
'''),
        isNull,
      );
    });
  });

  test('of a booking day and a purchase day, the purchase counts', () {
    final s = parseStatement('''
Demo Bank  Account number 0123456789
Posting Date Transaction Date Description    Debit   Credit   Balance
Opening Balance                                               1,000.00
05/09/2026   03/09/2026       SHOP          200.00              800.00
08/09/2026   08/09/2026       SALARY                 500.00   1,300.00
''');
    expect(
      [for (final l in s!.lines) l.postedOn.toIso()],
      ['2026-09-03', '2026-09-08'],
    );
  });

  test('a hotel folio and a premium schedule are no statements', () {
    expect(
      parseStatements('''
DEMO RESORT   GUEST FOLIO
Date        Description        Charges AED   Credits AED
22-10-26    Accommodation           740.00
23-10-26    Visa Card                             740.00
'''),
      isEmpty,
    );
  });
}
