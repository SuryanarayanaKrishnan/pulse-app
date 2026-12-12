import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/everything_found.dart';
import 'package:pulse/data/everything_found_providers.dart';
import 'package:pulse/data/models.dart';

import '../features/onboarding/found_fixture.dart';

/// Synthetic only: how ledger rows become "Everything found" entries.
void main() {
  group('foundSourcesOf', () {
    test('stored channels win, in canonical chip order', () {
      final tx = foundTx(
        'a',
        'Carrefour',
        10,
        SpendCategory.groceries,
        1,
        sources: ['walletNotification', 'email', 'sms'],
      );
      expect(foundEntryOf(tx).sourceChips, [
        FoundSource.email,
        FoundSource.sms,
        FoundSource.wallet,
      ]);
      expect(foundEntryOf(tx).deduped, isTrue);
    });

    test('no stored list: the primary source stands alone', () {
      for (final (s, f) in [
        (TxSource.statement, FoundSource.statement),
        (TxSource.sms, FoundSource.sms),
        (TxSource.walletNotification, FoundSource.wallet),
        (TxSource.applePayShortcut, FoundSource.wallet),
        (TxSource.email, FoundSource.email),
        (TxSource.manual, FoundSource.manual),
      ]) {
        final tx = foundTx(
          'a',
          'X',
          1,
          SpendCategory.other,
          0,
          sources: const [],
          source: s,
        );
        expect(foundSourcesOf(tx), {f}, reason: s.name);
      }
    });

    test('unknown wire names are left out, never guessed', () {
      final tx = foundTx(
        'a',
        'X',
        1,
        SpendCategory.other,
        0,
        sources: ['carrier-pigeon', 'import'],
      );
      expect(foundSourcesOf(tx), {FoundSource.imported});
    });
  });

  group('foundEntryOf', () {
    test('a refund lowers spend; income is flagged, not spend', () {
      final refund = foundEntryOf(
        foundTx('r', 'Noon', 50, SpendCategory.shopping, 1, refund: true),
      );
      expect(refund.amountMinor, -5000);
      final pay = foundEntryOf(
        foundTx('p', 'Salary', 100, SpendCategory.salary, 1, income: true),
      );
      expect(pay.isIncome, isTrue);
      expect(pay.amountMinor, 10000);
    });

    test('what you already looked at is never unsure', () {
      final looked = foundEntryOf(
        foundTx(
          'g',
          'Noon',
          10,
          SpendCategory.shopping,
          1,
          confidence: 0.2,
          guess: true,
        ),
      );
      expect(looked.confidence, 1);
      expect(looked.guess, isFalse);
      final unsure = foundEntryOf(
        foundTx(
          'g',
          'Noon',
          10,
          SpendCategory.shopping,
          1,
          reviewed: false,
          confidence: 0.2,
          guess: true,
        ),
      );
      expect(unsure.confidence, 0.2);
      expect(unsure.guess, isTrue);
    });

    test('card payments and other money moves stay out of the totals', () {
      final e = foundEntryOf(
        foundTx('c', 'Card payment', 900, SpendCategory.cardPayments, 1),
      );
      expect(e.excluded, isTrue);
    });
  });

  group('buildFoundView', () {
    test('the fixture: 13 in 30 days, two unsure, top three merchants', () {
      final v = buildFoundView(foundFixture(), today: foundToday);
      expect(v.lookbackDays, 30);
      expect(v.model.totalFound, 13);
      expect(v.model.needsALook.map((e) => e.id), ['noon-1', 'pos-1']);
      expect(v.model.topMerchants.map((t) => t.merchant), [
        'DEWA',
        'Carrefour',
        'Noon',
      ]);
      expect(v.hasFound, isTrue);
      expect(v.txById['carrefour-1']!.merchant, 'Carrefour');
    });

    test('only typed-in payments: nothing "found" to offer', () {
      final v = buildFoundView([
        foundTx(
          'm',
          'Starbucks',
          24,
          SpendCategory.dining,
          1,
          sources: ['manual'],
          source: TxSource.manual,
        ),
      ], today: foundToday);
      expect(v.model.totalFound, 1);
      expect(v.hasFound, isFalse);
    });

    test('empty 30 days with an older month: widens to 60 days', () {
      final v = buildFoundView([
        foundTx('a', 'Lulu', 80, SpendCategory.groceries, 40),
      ], today: foundToday);
      expect(v.lookbackDays, 60);
      expect(v.model.totalFound, 1);
      final none = buildFoundView([
        foundTx('a', 'Lulu', 80, SpendCategory.groceries, 75),
      ], today: foundToday);
      expect(none.lookbackDays, 30);
      expect(none.model.isEmpty, isTrue);
    });
  });

  test('offered for the first 30 days only', () {
    const since = CalDate(2026, 12, 1);
    expect(withinFoundOffer(since, since), isTrue);
    expect(withinFoundOffer(since, since.addDays(29)), isTrue);
    expect(withinFoundOffer(since, since.addDays(30)), isFalse);
  });
}
