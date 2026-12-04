import 'package:flutter/painting.dart' show Color;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/cap_tracker.dart';
import 'package:pulse/core/engine/catalog.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/rewards.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/why_number.dart';

Transaction tx(
  String id,
  double amount,
  DateTime date, {
  SpendCategory? category,
  TxSource source = TxSource.sms,
  String card = 'c1',
  bool income = false,
  bool excluded = false,
  String? transfer,
  String? receipt,
  bool reviewed = true,
}) => Transaction(
  id: id,
  merchant: 'M$id',
  amount: amount,
  category: category ?? SpendCategory.other,
  date: date,
  source: source,
  cardId: card,
  accountLabel: 'Card',
  isIncome: income,
  excluded: excluded,
  transferKind: transfer,
  receiptRef: receipt,
  reviewed: reviewed,
);

SpendCategory cat(String id) =>
    SpendCategory.defaults.firstWhere((c) => c.id == id);

void main() {
  whyTreeTests();
  whyCashSplitTests();
  const today = CalDate(2026, 11, 20);
  final d = DateTime.utc(2026, 11, 10, 8);

  group('whySpent', () {
    test('lists only what counts, newest first, and reconciles', () {
      final all = [
        tx('a', 100, d, category: cat('dining')),
        tx('b', 50, d.add(const Duration(days: 2)), category: cat('dining')),
        tx('hidden', 999, d, excluded: true),
        tx('own', 500, d, transfer: 'card_bill'),
        tx('in', 700, d, income: true),
        tx('old', 20, DateTime.utc(2026, 10, 30, 8)),
      ];
      final w = whySpent(all, today: today, total: 150);
      expect(w.lines.map((l) => l.tx.id), ['b', 'a']);
      expect(w.itemised, 150);
      expect(w.hasGap, isFalse);
    });

    test('a category filters, and a difference is shown as a gap', () {
      final all = [
        tx('a', 100, d, category: cat('dining')),
        tx('b', 60, d, category: cat('groceries')),
      ];
      final w = whySpent(all, today: today, total: 120, categoryId: 'dining');
      expect(w.lines.single.tx.id, 'a');
      expect(w.gap, 20);
      expect(w.hasGap, isTrue);
    });

    test('source shares add up and a receipt counts as email', () {
      final all = [
        tx('a', 100, d, source: TxSource.sms),
        tx('b', 50, d, source: TxSource.statement),
        tx('c', 30, d, source: TxSource.manual),
        tx('e', 20, d, source: TxSource.manual, receipt: 'r1'),
      ];
      final w = whySpent(all, today: today, total: 200);
      final by = {for (final s in w.bySource) s.evidence: s};
      expect(by[Evidence.sms]!.amount, 100);
      expect(by[Evidence.manual]!.count, 1);
      expect(by[Evidence.email]!.amount, 20);
      expect(w.bySource.first.evidence, Evidence.sms);
      // Everything but the typed 30 was read by Pulse.
      expect(w.autoShare, closeTo(170 / 200, 1e-9));
    });

    test('counts unreviewed payments', () {
      final w = whySpent(
        [tx('a', 10, d, reviewed: false), tx('b', 10, d)],
        today: today,
        total: 20,
      );
      expect(w.unreviewed, 1);
    });
  });

  group('whyCap', () {
    final sib = CardCatalog.fromJson(
      jsonDecode(File('assets/catalog/cards.json').readAsStringSync())
          as Map<String, Object?>,
    ).byId('sib-cashback')!;

    CardCapStatus statusOf(List<Spend> spends) {
      final (a, b, basis) = resolveCycle(sib.spec, today, null);
      return cardCapStatus(
        cardId: 'sib1',
        title: 'SIB',
        spec: sib.spec,
        spends: spends,
        cycleStart: a,
        cycleEnd: b,
        basis: basis,
      );
    }

    test('each payment earns its share, stopping at the cap', () {
      final all = [
        tx('a', 2000, d, category: cat('shopping'), card: 'sib1'),
        tx(
          'b',
          2000,
          d.add(const Duration(days: 1)),
          category: cat('shopping'),
          card: 'sib1',
        ),
        // another card and a non-earning category do not count
        tx('x', 500, d, category: cat('shopping'), card: 'other'),
        tx('y', 500, d, category: cat('groceries'), card: 'sib1'),
      ];
      final status = statusOf([
        const Spend(200000, 'shopping'),
        const Spend(200000, 'shopping'),
      ]);
      final m = status.meters.single;
      final w = whyCap(all, status, m);
      expect(w.lines.map((l) => l.tx.id), ['b', 'a']);
      final a = w.lines.firstWhere((l) => l.tx.id == 'a');
      final b = w.lines.firstWhere((l) => l.tx.id == 'b');
      expect(a.amount, closeTo(200, 0.01));
      expect(b.amount, closeTo(100, 0.01));
      expect(b.overCap, isTrue);
      expect(w.itemised, closeTo(m.earnedAed, 0.01));
      expect(w.estimate, isTrue);
      expect(w.hasGap, isFalse);
    });
  });
}

void whyTreeTests() {
  group('whyNetWorth', () {
    const nw = NetWorth(
      total: 9000,
      series: [9000],
      changePct: 0,
      changeAed: 0,
    );
    final assets = [
      const Asset(
        id: 'account:1',
        name: 'ENBD current',
        kind: AssetKind.cash,
        value: 5000,
        note: 'Account balance',
        editable: true,
      ),
      const Asset(
        id: 'fund:abc',
        name: 'Index fund',
        kind: AssetKind.funds,
        value: 6000,
      ),
      const Asset(
        id: 'card:1',
        name: 'SIB Cashback',
        kind: AssetKind.liability,
        value: 2000,
        note: 'Card balance',
      ),
    ];

    test('assets minus debts reconcile and each holding says how', () {
      final w = whyNetWorth(assets, nw);
      expect(w.sections.map((s) => s.title), [
        'Mutual funds',
        'Bank and cash',
        'You owe',
      ]);
      expect(w.negative, {'You owe'});
      expect(w.itemised, 9000);
      expect(w.hasGap, isFalse);
      final fund = w.sections.first.rows.single;
      expect(fund.basis, ValueBasis.market);
      expect(w.sections[1].rows.single.basis, ValueBasis.balance);
      expect(w.sections[2].rows.single.basis, ValueBasis.owed);
    });

    test('a figure that differs from the holdings shows a gap', () {
      const off = NetWorth(
        total: 9500,
        series: [9500],
        changePct: 0,
        changeAed: 0,
      );
      final w = whyNetWorth(assets, off);
      expect(w.gap, 500);
      expect(w.hasGap, isTrue);
    });
  });

  test('whyRewards lists cards, biggest first, and drops zeros', () {
    final w = whyRewards([('A', 10), ('B', 40), ('C', 0)], total: 50);
    expect(w.sections.single.rows.map((r) => r.title), ['B', 'A']);
    expect(w.estimate, isTrue);
    expect(w.hasGap, isFalse);
  });
}

void whyCashSplitTests() {
  test(
    'cash flow: cash minus promised minus typical spend equals the figure',
    () {
      final w = whyCashFlow(
        accounts: const [WhyRow('Current', 10000)],
        dues: const [WhyRow('SIB card', 2000)],
        cashNow: 10000,
        committed: 3500,
        projectedEnd: 4000,
      );
      expect(w.sections.map((s) => s.title), [
        'Cash today',
        'Still to go out',
        'Typical spending still to come',
      ]);
      // bills = 3500 - 2000 = 1500 shown as its own row
      expect(w.sections[1].rows.map((r) => r.amount), [2000, 1500]);
      expect(w.sections[2].rows.single.amount, 2500);
      expect(w.itemised, 4000);
      expect(w.hasGap, isFalse);
    },
  );

  test('splits: per group balances, owed minus owe', () {
    const me = Member('me', 'Me', Color(0xFF000000));
    const you = Member('u', 'Sam', Color(0xFF111111));
    SplitGroup g(String name, String paidBy) => SplitGroup(
      id: name,
      name: name,
      emoji: '',
      members: const [me, you],
      expenses: [
        SplitExpense(
          id: 'e$name',
          title: 'Dinner',
          paidBy: paidBy,
          amount: 100,
          participants: const ['me', 'u'],
          date: DateTime(2026, 11, 1),
        ),
      ],
    );
    final w = whySplits([g('Trip', 'me'), g('Flat', 'u')]);
    expect(w.sections.map((s) => s.title), ['You are owed', 'You owe']);
    expect(w.total, 0);
    expect(w.sections.first.rows.single.amount, 50);
    expect(w.hasGap, isFalse);
  });
}
