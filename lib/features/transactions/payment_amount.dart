/// One payment's amount in its own currency (#583).
///
/// The ledger loads every payment in AED (card engines read it that way),
/// with the original kept beside it. A payment made in the person's home
/// currency is shown as it was made: with home currency INR, a ₹1,000
/// payment reads "₹1,000.00", not its AED figure. Anything else reads as
/// before, so for AED home every payment is unchanged.
library;

import '../../core/utils/money.dart';
import '../../data/models.dart';

/// [tx]'s amount, signed like [Transaction.signed], in the currency it is
/// shown in (see [paymentAmountText]).
(double, String) paymentAmount(Transaction tx) {
  final f = tx.foreign;
  if (f != null && tx.homeCurrency != 'AED' && f.currency == tx.homeCurrency) {
    return (tx.isIncome ? f.amount : -f.amount, f.currency);
  }
  return (tx.signed, tx.currency);
}

/// [tx]'s amount as text: "-AED 214.50", or "-₹1,000.00" for a payment made
/// in the home currency INR. Exactly `Money.aed(tx.signed, sign: sign)` for
/// an AED payment.
String paymentAmountText(Transaction tx, {bool sign = false}) {
  final (v, ccy) = paymentAmount(tx);
  return Money.fmt(v, ccy, sign: sign);
}

/// [tx]'s amount without a sign, like `Money.aed(tx.amount)` for an AED
/// payment (see [paymentAmountText]).
String paymentAmountPlain(Transaction tx) {
  final (v, ccy) = paymentAmount(tx);
  return Money.fmt(v.abs(), ccy);
}
