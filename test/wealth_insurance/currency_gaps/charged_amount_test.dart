import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/utils/money.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/features/transactions/payment_amount.dart';
import 'package:pulse/features/transactions/tx_impact.dart';

/// #635: one payment reads in the currency it was charged in. The ledger
/// loads rows converted to AED (the card engines read them so), with the
/// original kept in `foreign`; these are the accessors every single-payment
/// screen uses. Synthetic figures only.
Transaction _tx({
  double amount = 44,
  String currency = 'AED',
  String home = 'INR',
  double? homeValue,
  ForeignAmount? foreign,
  double othersShare = 0,
  bool income = false,
}) => Transaction(
  id: 't1',
  merchant: 'Example Grocer',
  amount: amount,
  category: SpendCategory.groceries,
  date: DateTime.utc(2026, 12, 9, 8),
  source: TxSource.manual,
  cardId: 'c1',
  accountLabel: 'Card',
  currency: currency,
  homeCurrency: home,
  homeValue: homeValue,
  foreign: foreign,
  othersShare: othersShare,
  isIncome: income,
);

void main() {
  const inr1000 = ForeignAmount('INR', 1000, approximate: true);
  const usd20 = ForeignAmount('USD', 20, approximate: true);

  group('charged', () {
    test('a rupee payment loaded in AED reads back as rupees', () {
      final t = _tx(foreign: inr1000, homeValue: 1000);
      expect(t.chargedCurrency, 'INR');
      expect(t.chargedAmount, 1000);
      expect(t.shownCurrency, 'INR');
      expect(t.shownAmount, 1000);
      expect(t.shownSigned, -1000);
      expect(paymentAmountText(t, sign: true), '-₹1,000.00');
    });

    test('INR home: a dollar payment reads in dollars, not its AED', () {
      final t = _tx(amount: 73.45, foreign: usd20, homeValue: 1669.32);
      expect(paymentAmountText(t, sign: true), '-USD 20.00');
      expect(paymentAmountPlain(t), 'USD 20.00');
    });

    test('INR home: an AED card payment keeps AED', () {
      final t = _tx(amount: 214.5, homeValue: 4875);
      expect(t.shownCurrency, 'AED');
      expect(paymentAmountText(t, sign: true), '-AED 214.50');
    });

    test('AED home: every payment exactly as before (its AED figure)', () {
      for (final f in [null, inr1000, usd20]) {
        final t = _tx(amount: 42.5, home: 'AED', foreign: f);
        expect(t.shownCurrency, 'AED');
        expect(t.shownAmount, 42.5);
        expect(paymentAmountText(t, sign: true), Money.aed(-42.5, sign: true));
      }
    });

    test('a split payment: the others share in the shown currency', () {
      final t = _tx(foreign: inr1000, homeValue: 1000, othersShare: 22);
      expect(t.shownOthersShare, closeTo(500, 1e-9));
      expect(paymentMoney(t, t.shownAmount - t.shownOthersShare), '₹500.00');
      final lines = txImpactLines(
        t,
        category: SpendCategory.groceries,
        budget: null,
        now: DateTime.utc(2026, 12, 10),
        home: 'INR',
      );
      expect(lines.first.text, contains('₹500 is owed back'));
      // AED home reads the AED share as before.
      final a = _tx(amount: 44, home: 'AED', foreign: inr1000, othersShare: 22);
      expect(a.shownOthersShare, 22);
    });
  });

  group('copyWith(clearForeign)', () {
    test('INR home: a new amount typed in rupees stays rupees', () {
      final t = _tx(foreign: inr1000, homeValue: 1000);
      final after = t.copyWith(amount: 1200, clearForeign: true);
      expect(after.currency, 'INR');
      expect(after.foreign, isNull);
      expect(after.amount, 1200);
      expect(after.homeAmount, 1200);
      expect(paymentAmountText(after, sign: true), '-₹1,200.00');
    });

    test('INR home: a split keeps the same part after the move', () {
      final t = _tx(foreign: inr1000, homeValue: 1000, othersShare: 22);
      final after = t.copyWith(amount: 1200, clearForeign: true);
      expect(after.othersShare, closeTo(600, 1e-9));
    });

    test('AED home: AED, as before', () {
      final t = _tx(home: 'AED', foreign: inr1000, othersShare: 10);
      final after = t.copyWith(amount: 50, clearForeign: true);
      expect(after.currency, 'AED');
      expect(after.foreign, isNull);
      expect(after.amount, 50);
      expect(after.othersShare, 10);
      expect(paymentAmountText(after, sign: true), '-AED 50.00');
    });

    test('without clearForeign nothing about the currency moves', () {
      final t = _tx(foreign: inr1000, homeValue: 1000);
      final after = t.copyWith(merchant: 'Renamed');
      expect(after.currency, 'AED');
      expect(after.foreign?.amount, 1000);
      expect(after.homeAmount, 1000);
    });
  });
}
