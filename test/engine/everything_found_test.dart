import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/everything_found.dart';

/// Synthetic only. "Today" is Saturday 2026-12-12; weeks start Monday.
const today = CalDate(2026, 12, 12);

FoundEntry e(
  String id,
  String merchant,
  String cat,
  int fils,
  CalDate date, {
  Set<FoundSource> sources = const {FoundSource.email},
  bool income = false,
  bool excluded = false,
  double confidence = 1,
  bool guess = false,
}) => FoundEntry(
  id: id,
  merchant: merchant,
  categoryId: cat,
  categoryLabel: cat,
  amountMinor: fils,
  date: date,
  sources: sources,
  isIncome: income,
  excluded: excluded,
  confidence: confidence,
  guess: guess,
);

void main() {
  group('everythingFound weekly grouping (synthetic)', () {
    test('groups This week / Last week / N weeks ago, newest first', () {
      final r = everythingFound([
        e('a', 'Carrefour', 'groceries', 12000, const CalDate(2026, 12, 11)),
        e('b', 'Talabat', 'dining', 6000, const CalDate(2026, 12, 7)),
        e('c', 'Vox', 'entertainment', 5000, const CalDate(2026, 12, 6)),
        e('d', 'Noon', 'shopping', 9000, const CalDate(2026, 11, 20)),
      ], today: today);
      expect(r.weeks.map((w) => w.label), [
        'This week',
        'Last week',
        '3 weeks ago',
      ]);
      expect(r.weeks.first.entries.map((x) => x.id), ['a', 'b']);
      expect(r.weeks.first.spendMinor, 18000);
      expect(r.totalFound, 4);
      expect(r.spendMinor, 32000);
    });

    test('30-day window: older and future entries left out', () {
      final r = everythingFound([
        e('in', 'A', 'groceries', 100, const CalDate(2026, 11, 13)),
        e('old', 'B', 'groceries', 100, const CalDate(2026, 11, 12)),
        e('future', 'C', 'groceries', 100, const CalDate(2026, 12, 13)),
      ], today: today);
      expect(r.totalFound, 1);
      expect(r.weeks.single.entries.single.id, 'in');
    });

    test('category order counts per week, biggest spend first', () {
      final r = everythingFound([
        e('1', 'Carrefour', 'groceries', 10000, today),
        e('2', 'Spinneys', 'groceries', 5000, today),
        e('3', 'Lulu', 'groceries', 5000, today),
        e('4', 'Talabat', 'dining', 30000, today),
      ], today: today);
      final cats = r.weeks.single.categories;
      expect(cats.map((c) => (c.categoryId, c.count, c.totalMinor)), [
        ('dining', 1, 30000),
        ('groceries', 3, 20000),
      ]);
    });

    test('income, excluded and refunds never inflate spend', () {
      final r = everythingFound([
        e('pay', 'Salary', 'salary', 1000000, today, income: true),
        e('gone', 'Shop', 'shopping', 7000, today, excluded: true),
        e('buy', 'Noon', 'shopping', 10000, today),
        e('back', 'Noon', 'shopping', -4000, today),
      ], today: today);
      expect(r.spendMinor, 6000);
      // Excluded stays listed (removal is reversible), income stays listed.
      expect(r.totalFound, 4);
      expect(r.weeks.single.entries.length, 4);
    });
  });

  group('provenance chips (#339)', () {
    test('deduped entry carries every source, canonical order', () {
      final r = everythingFound([
        e(
          'x',
          'Carrefour',
          'groceries',
          12000,
          today,
          sources: {FoundSource.wallet, FoundSource.sms, FoundSource.email},
        ),
        e('y', 'Vox', 'entertainment', 5000, today),
      ], today: today);
      final x = r.weeks.single.entries.firstWhere((v) => v.id == 'x');
      expect(x.sourceChips.map((s) => s.label), ['Email', 'SMS', 'Wallet']);
      expect(r.dedupedCount, 1);
      expect(r.sourceCounts, {
        FoundSource.email: 2,
        FoundSource.sms: 1,
        FoundSource.wallet: 1,
      });
    });

    test('wire names map to chips; unknown is null, never guessed', () {
      expect(FoundSource.fromWire('apple_shortcut'), FoundSource.wallet);
      expect(FoundSource.fromWire('walletNotification'), FoundSource.wallet);
      expect(FoundSource.fromWire('voice'), FoundSource.voice);
      expect(FoundSource.fromWire('import'), FoundSource.imported);
      expect(FoundSource.fromWire('carrier_pigeon'), isNull);
      expect(FoundSource.fromWire(null), isNull);
    });
  });

  group('where you spent most + needs a look', () {
    test('top merchants: total, count, share, dominant category', () {
      final r = everythingFound([
        e('1', 'Carrefour', 'groceries', 30000, today),
        e('2', 'carrefour', 'groceries', 10000, today),
        e('3', 'Talabat', 'dining', 40000, today),
        e('4', 'Vox', 'entertainment', 20000, today),
        e('5', 'Noon', 'shopping', 10000, today),
      ], today: today);
      expect(r.topMerchants.map((m) => m.merchant), [
        'Carrefour',
        'Talabat',
        'Vox',
      ]);
      expect(r.topMerchants.first.count, 2);
      expect(r.topMerchants.first.shareBps, 3636); // 40000/110000
      expect(r.topMerchants.first.categoryId, 'groceries');
    });

    test('needs-a-look: uncategorised, guess, low confidence, big first', () {
      final r = everythingFound([
        e('ok', 'Carrefour', 'groceries', 90000, today),
        e('other', 'Mystery', 'other', 5000, today),
        e('guess', 'Noon', 'shopping', 20000, today, guess: true),
        e('unsure', 'Shop', 'shopping', 8000, today, confidence: 0.4),
        e('gone', 'Mystery2', 'other', 99000, today, excluded: true),
      ], today: today);
      expect(r.needsALook.map((x) => x.id), ['guess', 'unsure', 'other']);
      expect(r.categorisedCount, 3);
      expect(r.categorisedShare, closeTo(0.6, 1e-9));
    });

    test('empty input is a clean empty model', () {
      final r = everythingFound([], today: today);
      expect(r.isEmpty, isTrue);
      expect(r.weeks, isEmpty);
      expect(r.categorisedShare, 1);
      expect(r.spendMinor, 0);
    });
  });
}
