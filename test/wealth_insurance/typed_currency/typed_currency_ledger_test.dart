import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/apple_shortcut.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/features/transactions/payment_currency.dart';

import '../../flows/flow_harness.dart';

/// #633 on the real provider graph: a typed payment is kept in the currency
/// picked (AED or INR), counted in the home currency at today's rate, and
/// matched against a tap or alert in that same currency (one purchase, one
/// row), never against the same number in the other currency. Synthetic
/// rates and data only.
void main() {
  final at = dubai(2026, 12, 20, 10);
  final ts = '${at.millisecondsSinceEpoch ~/ 1000}';

  Future<Flow> open(HomeCurrency home) async {
    final f = await Flow.open(
      now: at,
      payday: 25,
      overrides: [kvStoreProvider.overrideWithValue(MemoryKvStore())],
    );
    await f.c.read(homeCurrencyProvider.notifier).set(home);
    return f;
  }

  Future<List<TxRow>> rows(Flow f) =>
      (f.db.select(f.db.transactions)
            ..where((t) => t.deletedAt.isNull())
            ..orderBy([(t) => OrderingTerm.asc(t.postedAt)]))
          .get();

  Future<Transaction> typed(
    Flow f,
    String merchant,
    double amount,
    String? currency, {
    String? accountId,
  }) async {
    final t = await f.repo.addManualTransaction(
      merchant: merchant,
      amount: amount,
      category: await f.category('dining'),
      date: at,
      currency: currency,
      accountId: accountId,
    );
    f.refresh();
    return t;
  }

  Future<void> tap(Flow f, Map<String, String> q) async {
    final tx = ShortcutTransaction.tryParse(
      Uri(scheme: 'pulse', host: 'ingest', queryParameters: q),
      now: at,
      fallbackCurrency: f.c.read(homeCurrencyProvider).code,
    )!;
    final queue = f.c.read(ingestQueueProvider);
    await queue.enqueue(tx.toPending(at));
    await queue.flush();
    f.refresh();
  }

  Future<PriceBook> book(Flow f) => (f.repo as LocalPulseRepository).fxBook();

  group('kept as picked', () {
    test('INR home: AED 40 is kept in AED and counts in ₹', () async {
      final f = await open(HomeCurrency.inr);
      await typed(f, 'Example Diner', 40, 'AED');
      final r = (await rows(f)).single;
      expect('${r.currency} ${r.amountMinor}', 'AED 4000');
      final rate = (await book(f)).fxTo('AED', 'INR')!;
      final t = (await f.repo.transactions()).single;
      expect(t.shownCurrency, 'AED');
      expect(t.homeAmount, closeTo(40 * rate, 0.01));
      expect((await f.repo.budgetOverview()).spent, closeTo(40 * rate, 0.01));
    });

    test('AED home: ₹500 is kept in INR and counts in AED', () async {
      final f = await open(HomeCurrency.aed);
      await typed(f, 'Example Chai', 500, 'INR');
      final r = (await rows(f)).single;
      expect('${r.currency} ${r.amountMinor}', 'INR 50000');
      final rate = (await book(f)).fxTo('INR', 'AED')!;
      final t = (await f.repo.transactions()).single;
      expect(t.amount, closeTo(500 * rate, 0.01));
      expect(t.foreign?.currency, 'INR');
      expect(t.foreign?.amount, 500);
      expect(t.chargedCurrency, 'INR');
      expect((await f.repo.budgetOverview()).spent, closeTo(500 * rate, 0.01));
    });

    test('no currency is the home one, as before (#580)', () async {
      final f = await open(HomeCurrency.inr);
      await typed(f, 'Example Chai', 500, null);
      expect((await rows(f)).single.currency, 'INR');
      final g = await open(HomeCurrency.aed);
      await typed(g, 'Example Diner', 40, null);
      expect((await rows(g)).single.currency, 'AED');
    });

    test('lower case and spaces are read as the code', () async {
      final f = await open(HomeCurrency.aed);
      await typed(f, 'Example Chai', 500, ' inr ');
      expect((await rows(f)).single.currency, 'INR');
    });
  });

  group('one purchase, one row', () {
    test('AED home: a ₹500 tap, then ₹500 typed, is one payment', () async {
      final f = await open(HomeCurrency.aed);
      await tap(f, {'amount': 'INR 500', 'merchant': 'Example Chai', 'ts': ts});
      expect((await rows(f)).single.currency, 'INR');
      await typed(f, 'Example Chai', 500, 'INR');
      final all = await rows(f);
      expect(all, hasLength(1));
      expect(all.single.sources, contains('manual'));
    });

    test('AED home: ₹500 typed, then the ₹500 tap, is one payment', () async {
      final f = await open(HomeCurrency.aed);
      await typed(f, 'Example Chai', 500, 'INR');
      await tap(f, {'amount': 'INR 500', 'merchant': 'Example Chai', 'ts': ts});
      final all = await rows(f);
      expect(all, hasLength(1), reason: '${all.map((r) => r.sources)}');
      expect(all.single.currency, 'INR');
    });

    test(
      'INR home: an AED 40 tap, then AED 40 typed, is one payment',
      () async {
        final f = await open(HomeCurrency.inr);
        await tap(f, {
          'amount': 'AED 40',
          'merchant': 'Example Diner',
          'ts': ts,
        });
        await typed(f, 'Example Diner', 40, 'AED');
        final all = await rows(f);
        expect(all, hasLength(1));
        expect(all.single.currency, 'AED');
      },
    );

    test('the same number in the other currency stays two', () async {
      final f = await open(HomeCurrency.aed);
      await tap(f, {'amount': 'AED 500', 'merchant': 'Example Chai', 'ts': ts});
      await typed(f, 'Example Chai', 500, 'INR');
      final all = await rows(f);
      expect(all.map((r) => r.currency).toSet(), {'AED', 'INR'});
    });
  });

  group('an AED card', () {
    test('a ₹ payment on it keeps the rupees and the AED estimate', () async {
      final f = await open(HomeCurrency.aed);
      final card = await f.repo.addCard(
        catalogId: 'enbd-darna-visa-signature',
        last4: '1234',
        limit: 20000,
      );
      await typed(f, 'Example Chai', 500, 'INR', accountId: card.id);
      final r = (await rows(f)).single;
      expect(r.accountId, card.id);
      expect('${r.currency} ${r.amountMinor}', 'INR 50000');
      final rate = (await book(f)).fxTo('INR', 'AED')!;
      final t = (await f.repo.transactions()).single;
      // The card engines read AED, marked as an estimate until the bank's
      // own figure (an alert or the statement) arrives.
      expect(t.currency, 'AED');
      expect(t.cardId, card.id);
      expect(t.amount, closeTo(500 * rate, 0.01));
      expect(t.foreign?.approximate, isTrue);
    });
  });

  group('edit', () {
    test('switching the currency keeps the right totals', () async {
      final f = await open(HomeCurrency.inr);
      final t = await typed(f, 'Example Diner', 40, 'AED');
      final rate = (await book(f)).fxTo('AED', 'INR')!;
      expect((await f.repo.budgetOverview()).spent, closeTo(40 * rate, 0.01));
      await f.repo.editTransaction(t.id, amount: 3500, currency: 'INR');
      expect((await rows(f)).single.currency, 'INR');
      expect((await f.repo.budgetOverview()).spent, 3500);
      // The same number, now said to be AED.
      await f.repo.editTransaction(t.id, amount: 3500, currency: 'AED');
      final r = (await rows(f)).single;
      expect('${r.currency} ${r.amountMinor}', 'AED 350000');
      expect((await f.repo.budgetOverview()).spent, closeTo(3500 * rate, 0.01));
    });
  });

  test('the demo ledger keeps what was paid beside its AED figure', () async {
    final repo = MockPulseRepository(latency: Duration.zero);
    final t = await repo.addManualTransaction(
      merchant: 'Example Chai',
      amount: 500,
      category: SpendCategory.dining,
      currency: 'INR',
    );
    final rate = bundledPriceBook().fxTo('INR', 'AED')!;
    expect(t.currency, 'AED');
    expect(t.amount, closeTo(500 * rate, 0.001));
    expect(t.foreign?.currency, 'INR');
    expect(t.foreign?.amount, 500);
    final aed = await repo.addManualTransaction(
      merchant: 'Example Diner',
      amount: 40,
      category: SpendCategory.dining,
      currency: 'AED',
    );
    expect(aed.amount, 40);
    expect(aed.foreign, isNull);
    // An edit in rupees books its AED figure, never the same number in AED.
    await repo.editTransaction(aed.id, amount: 1000, currency: 'INR');
    final edited = (await repo.transactions()).firstWhere(
      (x) => x.id == aed.id,
    );
    expect(edited.currency, 'AED');
    expect(edited.amount, closeTo(1000 * rate, 0.001));
    expect(edited.edited, isTrue);
    // An edit in dirhams is the number itself.
    await repo.editTransaction(aed.id, amount: 45, currency: 'AED');
    expect(
      (await repo.transactions()).firstWhere((x) => x.id == aed.id).amount,
      45,
    );
  });

  group('the words under the amount', () {
    final b = PriceBook([
      PriceQuote(symbol: 'FX_INR_AED', price: 0.044, fetchedAt: DateTime(2026)),
    ]);

    test('nothing to say in the home currency on cash', () {
      expect(
        paidCurrencyLine(amount: 40, currency: 'AED', home: 'AED', book: b),
        isNull,
      );
      expect(
        paidCurrencyLine(amount: null, currency: 'INR', home: 'AED', book: b),
        isNull,
      );
    });

    test('another currency: what it counts as', () {
      expect(
        paidCurrencyLine(amount: 1000, currency: 'INR', home: 'AED', book: b),
        'About AED 44.00 in your totals at today\'s rate.',
      );
    });

    test('an AED card: the charge too', () {
      expect(
        paidCurrencyLine(
          amount: 1000,
          currency: 'INR',
          home: 'INR',
          book: b,
          cardBills: 'AED',
        ),
        'Your card is charged about AED 44.00 until the bank\'s figure '
        'arrives.',
      );
    });

    test('no rate: said plainly, never a guess', () {
      expect(
        paidCurrencyLine(
          amount: 10,
          currency: 'INR',
          home: 'AED',
          book: PriceBook(const []),
        ),
        'No INR rate on this phone yet, so it is listed but not added into '
        'your AED totals.',
      );
      expect(convertPaid(10, 'INR', 'AED', PriceBook(const [])), isNull);
      expect(convertPaid(10, 'AED', 'AED', PriceBook(const [])), 10);
    });

    test('only AED and INR are typed currencies', () {
      expect(isTypedCurrency('aed'), isTrue);
      expect(isTypedCurrency('INR'), isTrue);
      expect(isTypedCurrency('USD'), isFalse);
      expect(isTypedCurrency(null), isFalse);
    });
  });
}
