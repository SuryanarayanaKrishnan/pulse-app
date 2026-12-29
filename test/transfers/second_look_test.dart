import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/account_roles.dart';
import 'package:pulse/core/engine/message_sense.dart';
import 'package:pulse/core/engine/second_look.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/core/engine/statement_any.dart';
import 'package:pulse/core/engine/types.dart';

const _own = [
  OwnEnd(id: 'a', digits: '4406', currency: 'AED', isCard: false, bank: 'cbd'),
  OwnEnd(id: 'b', digits: '4417', currency: 'AED', isCard: false, bank: 'cbd'),
  OwnEnd(
    id: 'n',
    digits: '3318',
    currency: 'INR',
    isCard: false,
    bank: 'icici',
  ),
];

ParsedTransaction? _look(ParsedTransaction? p, String text, String sender) =>
    secondLook(
      p,
      text,
      sender: sender,
      own: _own,
      receivedAt: DateTime.utc(2026, 12, 13),
      knownSender: true,
    );

void main() {
  group('the model', () {
    test('says which way, and when nothing moved', () {
      final out = MessageSense.of(
        'AED 250.00 was debited from your account XXXX4406 on 13/12/2026.',
      );
      expect(out.moved, greaterThan(.9));
      expect(out.way, Direction.debit);
      final came = MessageSense.of(
        'Your salary of AED 9,000.00 has been credited to account XXXX4406.',
      );
      expect(came.way, Direction.credit);
      expect(
        MessageSense.of('123456 is your OTP for AED 250.00. Do not share it.')
            .nothing,
        greaterThan(.9),
      );
    });
  });

  group('which account did what', () {
    test('both ends by the words beside each', () {
      final n = moveBetween(
        'Transfer done. AED 2,225.00, acct *4406 > acct *4417, 13Dec26.',
        _own,
      )!;
      expect(
        (n.fromDigits, n.toDigits, n.amountMinor),
        ('4406', '4417', 222500),
      );
    });

    test('each side in its own currency', () {
      final n = moveBetween(
        'AED 1,000.00 taken from account 4406; INR 24,300.00 paid into account '
        '3318. Rate 24.30. Balance AED 9,000.00',
        _own,
      )!;
      expect((n.amountMinor, n.arrivedMinor), (100000, 2430000));
    });

    test('two sums in one currency are no answer', () {
      expect(
        moveBetween('AED 100.00 and AED 5.00 from a/c 4406 to a/c 4417', _own),
        isNull,
      );
    });

    test('"Credit Card" is not money coming in', () {
      final e = ownEndsIn('levied on your Credit Card XX4406', const [
        OwnEnd(id: 'c', digits: '4406', currency: 'AED', isCard: true),
      ]);
      expect(e.single.way, isNot(Direction.debit));
    });
  });

  group('the second look', () {
    test('digits at another bank are the other end', () {
      final read = ParsedTransaction(
        amountMinor: 100000,
        currency: 'AED',
        direction: Direction.debit,
        last4: '3318',
        confidence: .6,
      );
      final p = _look(
        read,
        'AED 1,000.00 sent from account 4406 to your ICICI account ending 3318.',
        'cbd',
      )!;
      expect(p.last4, '4406');
    });

    test('nothing is read from a message that tells of no payment', () {
      for (final t in [
        'Your transfer of AED 1,000.00 from account 4406 was declined.',
        '482913 is your OTP to approve AED 1,000.00 from account 4406.',
        'Reminder: AED 1,000.00 is due on your account 4406 on 20 Dec.',
      ]) {
        expect(_look(null, t, 'cbd'), isNull, reason: t);
      }
    });
  });

  group('a statement of any shape', () {
    test('is read when the balances prove it', () {
      final rows = provenRows('''
Previous balance AED 980.60
01 Dec 26  Transfer received
  Credit 4,500.00   Balance 5,480.60
02 Dec 26  Cheque
  Debit 4,300.00   Balance 1,180.60
05 Dec 26  Purchase
  Debit 96.40   Balance 1,084.20
''', card: false)!;
      expect([for (final r in rows) r.amountMinor], [450000, 430000, 9640]);
      expect(rows.first.direction, Direction.credit);
    });

    test('is left alone when they do not', () {
      expect(
        provenRows('''
Previous balance AED 980.60
01 Dec 26  Transfer received
  Credit 4,500.00   Balance 5,480.60
02 Dec 26  Cheque
  Debit 4,300.00   Balance 1,280.60
05 Dec 26  Purchase
  Debit 96.40   Balance 1,084.20
''', card: false),
        isNull,
      );
    });
  });
}
