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
