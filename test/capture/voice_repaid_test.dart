import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/split_settle.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/core/engine/voice_entry.dart';

/// "Got 200 back from Omar", typed or said. The choice, kept the same as for
/// a bank transfer from a friend: the line is saved as money in (Other
/// Income, never Salary). When Omar owes me on a split, the app settles it
/// (with an Undo) and the line stops counting as income; when the match is
/// unsure it asks once; with nothing open it stays money in.
void main() {
  const people = ['Omar', 'Sara'];
  const cases = <(String, double, String)>[
    ('got 200 back from Omar', 200, 'Omar'),
    ('Omar paid me back 150', 150, 'Omar'),
    ('received 50 from omar', 50, 'Omar'),
    ('got 30 dirhams back from Sara for dinner', 30, 'Sara'),
    ('omar sent me 80 yesterday', 80, 'Omar'),
    ('I got 120 back from my sister', 120, 'Sister'),
    ('sara gave me back aed 45', 45, 'Sara'),
  ];
  for (final (said, amount, who) in cases) {
    test('"$said" is money in from $who', () {
      final d = parseVoiceEntry(said, knownPeople: people);
      expect(d.amount, amount);
      expect(d.income, isTrue);
      expect(d.repaidBy, who);
      expect(d.merchant, who);
      expect(d.categoryId, 'other_income');
      expect(d.isSplit, isFalse);
    });
  }

  test('money back from a shop is a refund, not a person', () {
    final d = parseVoiceEntry('got 50 back from noon');
    expect(d.income, isTrue);
    expect(d.repaidBy, isNull);
  });

  test('pay and spending are unchanged', () {
    final pay = parseVoiceEntry('got paid 3000');
    expect(pay.income, isTrue);
    expect(pay.categoryId, 'salary');
    expect(pay.repaidBy, isNull);
    final spend = parseVoiceEntry('spent 50 at carrefour');
    expect(spend.income, isFalse);
    expect(spend.repaidBy, isNull);
    final split = parseVoiceEntry('kp paid 100 at vox split');
    expect(split.paidBy, 'KP');
    expect(split.repaidBy, isNull);
  });

  group('settling a split with it', () {
    SettleDecision decide(int minor, List<SplitContact> contacts) =>
        decideSettlement(
          counterparty: const Counterparty(
            name: 'Omar',
            direction: Direction.credit,
          ),
          amountMinor: minor,
          contacts: contacts,
        );
    const omarOwes = SplitContact(
      groupId: 'g1',
      memberId: 'm1',
      name: 'Omar',
      balanceMinor: 20000,
    );

    test('Omar owes 200: settled', () {
      expect(decide(20000, const [omarOwes]), isA<AutoSettle>());
    });
    test('Omar owes nothing: stays money in', () {
      expect(decide(20000, const []), isA<NoSettle>());
    });
    test('more than Omar owes: stays money in', () {
      expect(decide(30000, const [omarOwes]), isA<NoSettle>());
    });
  });
}
