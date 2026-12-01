import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/splits_util.dart';

void main() {
  const a = Member('a', 'A', Color(0xFF000000));
  const b = Member('b', 'B', Color(0xFF000000));
  const c = Member('c', 'C', Color(0xFF000000));
  final d = DateTime(2026);

  test('equal split balances sum to zero', () {
    final e = [
      SplitExpense(
        id: '1',
        title: 'x',
        paidBy: 'a',
        amount: 90,
        participants: const ['a', 'b', 'c'],
        date: d,
      ),
      SplitExpense(
        id: '2',
        title: 'y',
        paidBy: 'b',
        amount: 30,
        participants: const ['a', 'b'],
        date: d,
      ),
    ];
    final bal = computeBalances(e, const [a, b, c]);
    expect(bal['a'], 45.0); // +90 -30 -15
    expect(bal['b'], -15.0); // +30 -30 -15
    expect(bal['c'], -30.0);
    expect(bal.values.fold<double>(0, (x, y) => x + y).abs() < 0.01, isTrue);
  });

  test('simplifyDebts settles everyone', () {
    final plan = simplifyDebts({'a': 45, 'b': -15, 'c': -30});
    expect(plan.length, 2);
    expect(plan.fold<double>(0, (s, p) => s + p.amount), 45);
    expect(plan.every((p) => p.to == 'a'), isTrue);
  });

  test('only confirmed settlements move balances', () {
    final e = [
      SplitExpense(
        id: '1',
        title: 'x',
        paidBy: 'a',
        amount: 90,
        participants: const ['a', 'b', 'c'],
        date: d,
      ),
    ];
    final pending = SettlementRecord(
      id: 's',
      from: 'b',
      to: 'a',
      amount: 30,
      date: d,
      status: SettlementStatus.awaitingConfirmation,
    );
    final g = SplitGroup(
      id: 'g',
      name: 'G',
      emoji: '',
      members: const [a, b, c],
      expenses: e,
      settlements: [pending],
    );
    expect(groupBalances(g)['b'], -30);
    expect(pendingSettlement(g, 'b', 'a'), same(pending));
    final done = g.copyWith(
      settlements: [pending.copyWith(status: SettlementStatus.confirmed)],
    );
    expect(groupBalances(done)['b'], 0);
    expect(groupBalances(done)['a'], 30);
    expect(simplifyDebts(groupBalances(done)).single.from, 'c');
  });

  test(
    'peopleBalances adds a friend up across groups and drops settled ones',
    () {
      const me = Member('me', 'Me', Color(0xFF000000));
      const sara1 = Member('s1', 'Sara', Color(0xFF000000));
      const sara2 = Member('s2', 'sara', Color(0xFF000000));
      const omar = Member('o', 'Omar', Color(0xFF000000));
      SplitExpense ex(String id, String paidBy, double amt, List<String> who) =>
          SplitExpense(
            id: id,
            title: id,
            paidBy: paidBy,
            amount: amt,
            participants: who,
            date: d,
          );
      final groups = [
        SplitGroup(
          id: 'g1',
          name: 'Trip',
          emoji: 'x',
          members: const [me, sara1],
          expenses: [
            ex('1', 'me', 100, const ['me', 's1']),
          ],
        ),
        SplitGroup(
          id: 'g2',
          name: 'Flat',
          emoji: 'x',
          members: const [me, sara2, omar],
          expenses: [
            ex('2', 's2', 30, const ['me', 's2']),
            ex('3', 'me', 40, const ['me', 'o']),
            ex('4', 'o', 40, const ['me', 'o']),
          ],
        ),
      ];
      final p = peopleBalances(groups);
      expect(p.length, 1);
      expect(p.first.$1.name, 'Sara');
      expect(p.first.$2, 35.0); // owed 50 in Trip, owes 15 in Flat
    },
  );
}
