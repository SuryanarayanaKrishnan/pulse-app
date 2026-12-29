import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/engine/activity_kind.dart' show activityNet;
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/core/utils/money.dart';
import 'package:pulse/data/daily_recap.dart';
import 'package:pulse/data/insights.dart' show SafeToSpend;
import 'package:pulse/data/models.dart';
import 'package:pulse/data/recurring_service.dart';
import 'package:pulse/data/widget_snapshot.dart';
import 'package:pulse/features/transactions/payment_amount.dart';
import 'package:pulse/features/transactions/spending_calendar.dart'
    show dailySpend;
import 'package:pulse/features/transactions/tx_impact.dart';

/// #583: the pieces the sweep relies on. Totals read the home figure of each
/// payment, in money in and money out alike; AED home is unchanged.

final _day = DateTime.utc(2026, 12, 9, 8);

Transaction _tx(
  String id,
  double amount, {
  String currency = 'AED',
  String home = 'AED',
  double? homeValue,
  bool income = false,
  ForeignAmount? foreign,
  String merchant = 'Shop',
  DateTime? date,
}) => Transaction(
  id: id,
  merchant: merchant,
  amount: amount,
  category: income ? SpendCategory.salary : SpendCategory.groceries,
  date: date ?? _day,
  source: TxSource.manual,
  cardId: 'c1',
  accountLabel: 'Card',
  isIncome: income,
  currency: currency,
  homeCurrency: home,
  homeValue: homeValue,
  foreign: foreign,
);

void main() {
  final book = bundledPriceBook();
  final rate = book.fxTo('AED', 'INR')!;

  group('HomeMoney.fmtAed', () {
    test('AED home is exactly Money.fmt in AED', () {
      final hm = HomeMoney(HomeCurrency.aed, book);
      for (final v in [0, 12.5, 1240, 14800.75, -3]) {
        expect(hm.fmtAed(v), Money.aed(v));
        expect(hm.fmtAed(v, decimals: false), Money.aed(v, decimals: false));
        expect(hm.fmtAed(v, compact: true), Money.aedCompact(v));
      }
    });

    test('INR home converts at the cached rate', () {
      final hm = HomeMoney(HomeCurrency.inr, book);
      expect(
        hm.fmtAed(100, decimals: false),
        Money.fmt(100 * rate, 'INR', decimals: false),
      );
      expect(hm.fmtAed(100, decimals: false), startsWith('₹'));
    });

    test('no rate: shown as it is, in AED, never mislabelled', () {
      final hm = HomeMoney(HomeCurrency.inr, PriceBook(const []));
      expect(hm.fmtAed(100), 'AED 100.00');
    });
  });

  group('totals read the home figure', () {
    // An AED payment of 100 and an INR payment of ₹1,000 (loaded as AED),
    // with home INR; salary of AED 1,000 as income.
    final aed = _tx('a', 100, home: 'INR', homeValue: 100 * rate);
    final inr = _tx(
      'b',
      1000 / rate,
      home: 'INR',
      homeValue: 1000,
      foreign: const ForeignAmount('INR', 1000, approximate: false),
    );
    final pay = _tx(
      's',
      1000,
      home: 'INR',
      homeValue: 1000 * rate,
      income: true,
    );

    test('activity day net: money in and out both in rupees', () {
      expect(
        activityNet([aed, inr, pay]),
        closeTo(1000 * rate - 100 * rate - 1000, 0.001),
      );
    });

    test('AED home: identical to the old rule (AED rows only)', () {
      final a = _tx('a', 100);
      final usd = _tx('u', 50, currency: 'USD');
      final s = _tx('s', 1000, income: true);
      expect(activityNet([a, usd, s]), 900);
      expect(dailySpend([a, usd]).values.single, 100);
    });

    test('calendar, recurring charges and report rows in rupees', () {
      expect(
        dailySpend([aed, inr]).values.single,
        closeTo(100 * rate + 1000, 0.001),
      );
      final charges = chargesFrom([aed, inr]);
      expect(charges.map((c) => c.amountMinor).toList(), [
        (100 * rate * 100).round(),
        100000,
      ]);
      final rows = spendRowsFrom([aed, inr]);
      expect(rows.map((r) => r.amountMinor).toList(), [
        (100 * rate * 100).round(),
        100000,
      ]);
    });

    test('a payment with no rate is left out of totals', () {
      final orphan = _tx('o', 70, currency: 'USD', home: 'INR');
      expect(activityNet([orphan]), 0);
      expect(dailySpend([orphan]), isEmpty);
      expect(chargesFrom([orphan]), isEmpty);
      expect(spendRowsFrom([orphan]).single.amountMinor, 0);
    });

    test('daily recap says rupees', () {
      final recap = dailyRecap([
        _tx('y', 100, home: 'INR', homeValue: 2353, merchant: 'Talabat'),
      ], today: const CalDate(2026, 12, 10));
      expect(recap.currency, 'INR');
      expect(recap.line, 'Yesterday you spent ₹2,353 at Talabat.');
    });
  });

  group('a payment in its own currency', () {
    test('made in the home currency INR: as made', () {
      final t = _tx(
        'b',
        42.5,
        home: 'INR',
        homeValue: 1000,
        foreign: const ForeignAmount('INR', 1000, approximate: false),
      );
      expect(paymentAmountText(t, sign: true), '-₹1,000.00');
      expect(paymentAmountPlain(t), '₹1,000.00');
    });

    test('AED home: exactly as before, foreign payments at their AED', () {
      final t = _tx(
        'b',
        42.5,
        foreign: const ForeignAmount('INR', 1000, approximate: false),
      );
      expect(paymentAmountText(t, sign: true), Money.aed(-42.5, sign: true));
      final a = _tx('a', 214.5);
      expect(paymentAmountText(a, sign: true), '-AED 214.50');
      expect(paymentAmountPlain(a), Money.aed(214.5));
    });

    test('an AED payment with INR home keeps AED', () {
      final a = _tx('a', 214.5, home: 'INR', homeValue: 214.5 * rate);
      expect(paymentAmountText(a, sign: true), '-AED 214.50');
    });
  });

  group('impact lines and widget text', () {
    test('budget figures in the home currency, others owed in theirs', () {
      final t = _tx('a', 100, home: 'INR', homeValue: 2353);
      const budget = BudgetOverview(
        planned: 10000,
        spent: 4000,
        daysLeft: 20,
        daysInMonth: 31,
        trend: [],
        topMerchants: [],
        byCard: {},
        byAccount: {},
        autoCaptured: 0,
        manual: 0,
        lines: [
          BudgetLine(
            category: SpendCategory.groceries,
            planned: 10000,
            spent: 4000,
          ),
        ],
      );
      final lines = txImpactLines(
        t,
        category: SpendCategory.groceries,
        budget: budget,
        now: _day,
        home: 'INR',
      );
      expect(
        lines.first.text,
        contains(
          'Groceries this month: ₹4,000 of ₹10,000 planned · ₹6,000 '
          'left',
        ),
      );
      final add = addImpactLine(
        amount: 500,
        category: SpendCategory.groceries,
        income: false,
        date: _day,
        budget: budget,
        now: _day,
        home: 'INR',
      );
      expect(add, startsWith('Groceries: ₹5,500 left this month after this'));
    });

    test('a payment with no rate says which totals it stays out of', () {
      final t = _tx('o', 70, currency: 'USD', home: 'INR');
      expect(
        txImpactLines(
          t,
          category: SpendCategory.groceries,
          now: _day,
          home: 'INR',
        ).first.text,
        'In USD, so it is listed but not added into INR totals',
      );
    });

    test('the iOS widget shows today in rupees with INR home', () {
      final s = buildWidgetSnapshot(
        safe: const SafeToSpend(
          available: 30000,
          bills: 0,
          cardDues: 0,
          goals: 0,
          daysLeft: 15,
          today: 2000,
        ),
        cards: const [],
        best: const [],
        now: DateTime(2026, 12, 10, 9),
        currency: 'INR',
      );
      expect(s.amount, '₹2,000');
      final aed = buildWidgetSnapshot(
        safe: const SafeToSpend(
          available: 30000,
          bills: 0,
          cardDues: 0,
          goals: 0,
          daysLeft: 15,
          today: 412,
        ),
        cards: const [],
        best: const [],
        now: DateTime(2026, 12, 10, 9),
      );
      expect(aed.amount, 'AED 412');
    });
  });
}
