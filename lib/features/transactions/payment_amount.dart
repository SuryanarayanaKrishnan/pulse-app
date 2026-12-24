/// One payment's amount in its own currency (#583, #635).
///
/// The ledger loads every payment in AED (card engines read it that way),
/// with the original kept beside it. With a home currency other than AED a
/// payment is shown as it was charged ([Transaction.shownCurrency]): with
/// home currency INR, a ₹1,000 payment reads "₹1,000.00", not its AED
/// figure, and a USD 20 one reads "USD 20.00". With AED home every payment
/// reads exactly as before.
library;

import '../../core/utils/money.dart';
import '../../data/models.dart';

/// [tx]'s amount, signed like [Transaction.signed], in the currency it is
/// shown in (see [paymentAmountText]).
(double, String) paymentAmount(Transaction tx) =>
    (tx.shownSigned, tx.shownCurrency);

/// [tx]'s amount as text: "-AED 214.50", or "-₹1,000.00" for a payment made
/// in rupees with home currency INR. Exactly `Money.aed(tx.signed, sign:
/// sign)` for an AED payment.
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

/// [v] (unsigned) in [tx]'s shown currency: "AED 12.50", "₹300.00".
String paymentMoney(Transaction tx, double v) => Money.fmt(v, tx.shownCurrency);

/// What was paid, when the payment is shown in another currency than it was
/// paid in (#633): with home currency AED, a payment typed as ₹500 shows its
/// AED figure and reads "Paid ₹500.00" beside it. Null when the shown amount
/// is already what was paid.
///
/// Only for a payment typed or said in AED or INR, where the person picked
/// the currency: a bank alert's foreign payment reads at its AED figure, as
/// before (#583, #635).
String? paidAsText(Transaction tx) {
  if (tx.chargedCurrency == tx.shownCurrency) return null;
  if (tx.source != TxSource.manual) return null;
  if (!const {'AED', 'INR'}.contains(tx.chargedCurrency)) return null;
  final money = Money.fmt(tx.chargedAmount, tx.chargedCurrency);
  return tx.isIncome ? 'Received $money' : 'Paid $money';
}
