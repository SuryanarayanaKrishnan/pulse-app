/// When a shop's receipt becomes a payment by itself. Pure Dart.
///
/// A receipt, order, invoice or renewal email from any sender (Anthropic,
/// Salik through DubaiPay, any shop) is first matched to its card charge
/// (see receipt_matcher.dart). When no charge shows up, the payment may
/// still have happened: an online Apple Pay payment fires no Wallet
/// automation, and some cards send no alert. Then:
///
///  * a SURE receipt (the detector read a paid purchase and its total from
///    a named shop) is booked as a payment of its own once it is
///    [receiptBookAfter] old, unless a charge of the same amount sits
///    nearby under another name;
///  * any other receipt with an amount is asked about ("Did you pay
///    this?"), never booked silently;
///  * a receipt with no amount keeps waiting for its charge.
///
/// A card text, tap, bank email or statement line that arrives later for
/// the same payment merges into the booked row ([receiptRowFit]): one
/// payment, never two.
library;

import 'receipt_matcher.dart';
import 'receipt_models.dart';

/// How long a sure receipt waits for its card charge before it is booked by
/// itself. Bank texts, push alerts and Wallet taps land within seconds to a
/// few minutes of the payment, and bank alert emails within about a quarter
/// of an hour; half an hour covers them with room to spare, while a longer
/// wait would only hide a real payment, as mail is read on app open. A
/// charge that comes later still (a throttled bank email, the statement)
/// merges into the booked payment.
const receiptBookAfter = Duration(minutes: 30);

/// A row's `sources` when only a shop's receipt has seen the payment.
const receiptOnlySourcesJson = '["email_receipt"]';

/// The email is a paid purchase, as far as its kind goes.
const _spendKinds = {'receipt', 'order', 'invoice', 'subscription_renewal'};

/// A purchase with a total, worth asking about if not booked: not a refund,
/// a reminder or a mail with no amount.
bool receiptWorthAsking(ParsedReceipt r) =>
    r.stage == ReceiptStage.confirmed &&
    !r.isRefund &&
    (r.totalMinor ?? 0) > 0 &&
    (r.mailKind == null || _spendKinds.contains(r.mailKind));

/// Sure enough to be booked by itself when no card charge fits.
bool receiptBookable(ParsedReceipt r) =>
    r.sure == true &&
    receiptWorthAsking(r) &&
    r.mailKind != null &&
    _spendKinds.contains(r.mailKind);

/// The receipt has waited long enough for its card charge.
bool receiptWaitedEnough(ParsedReceipt r, DateTime now) =>
    !now.isBefore(r.when.add(receiptBookAfter));

/// How far apart two emails about the same payment may arrive. A shop's
/// receipt and its "subscription renewed" note (or the same receipt in two
/// mailboxes) can be a day apart; two ordinary receipts for the same amount
/// minutes apart are a resend.
Duration resendWindow(String? kindA, String? kindB) {
  const slow = {'subscription_renewal', 'invoice'};
  return slow.contains(kindA) || slow.contains(kindB)
      ? const Duration(hours: 36)
      : const Duration(minutes: 10);
}

/// The charges a new receipt may be matched to. A payment booked from
/// another receipt is this one only as a resend (the same total within
/// [resendWindow]); otherwise it is a different purchase at the same shop,
/// so two AED 50 Salik top-ups a day apart stay two payments.
List<Charge> chargesForReceipt(ParsedReceipt r, List<Charge> all) => [
  for (final c in all)
    if (!c.fromReceipt ||
        (r.hasAmount &&
            c.currency.toUpperCase() == r.currency.toUpperCase() &&
            c.amountMinor.abs() == r.totalMinor &&
            c.postedAt.difference(r.when).abs() <=
                resendWindow(r.mailKind, r.mailKind)))
      c,
];

/// Unlinked card charges within [matchWindowDays] whose amount is this
/// receipt's total (see [amountFitsClosely]) under a merchant name the
/// matcher did not recognise. Booking the receipt beside one of them could
/// count one payment twice, so the person is asked instead, with these as
/// the charges to pick from.
List<Charge> lookalikeCharges(ParsedReceipt r, List<Charge> charges) {
  final day = DateTime(r.when.year, r.when.month, r.when.day);
  return [
    for (final c in charges)
      if (c.isDebit &&
          !c.linked &&
          !c.fromReceipt &&
          (r.cardLast4 == null ||
              c.cardLast4 == null ||
              r.cardLast4 == c.cardLast4) &&
          DateTime(
                c.postedAt.year,
                c.postedAt.month,
                c.postedAt.day,
              ).difference(day).inDays.abs() <=
              matchWindowDays &&
          amountFitsClosely(r, c))
        c,
  ];
}

/// Within this, a card charge of exactly the booked amount under a payment
/// gateway's name on the card line (DubaiPay, Stripe, PayPal...) is the
/// booked payment, though it does not name the shop. Under any other
/// unrelated name it may be a second, genuine payment, so the two stay
/// apart and Review asks "Same payment twice?" (see review_inbox.dart).
const exactAmountMergeWindow = Duration(hours: 2);

/// Payment gateways and government payment portals that put their own name
/// on the card line instead of the shop's or the authority's.
final _gatewayLine = RegExp(
  r'\b(dubai ?pay|dpay|digital dubai|smart dubai|mpay|stripe|paypal|paddle|'
  r'checkout ?com|telr|payfort|amazon payment services|paytabs|tap payments|'
  r'network international|network intl|ccavenue|2checkout|fastspring|'
  r'adyen|sumup|razorpay|braintree|chargebee|lemon ?squeezy|gumroad|'
  r'apple com ?bill|google pay(ment)?|tabby|tamara|postpay|cashew)\b',
);

/// The card line names a payment gateway rather than a shop.
bool isGatewayLine(String merchant) => _gatewayLine.hasMatch(
  merchant.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' '),
);

/// How well a card charge that arrived later fits a payment booked from a
/// receipt alone ([merchant], [amountMinor] in [currency] at [at]); null
/// when it cannot be that payment. Same rules as linking a receipt to a
/// charge (amount or FX band, date window, merchant alike, last four
/// digits), plus an exact amount within [exactAmountMergeWindow] when the
/// card line names a payment gateway.
double? receiptRowFit({
  required String merchant,
  required int amountMinor,
  required String currency,
  required DateTime at,
  required Charge charge,
}) {
  if (!charge.isDebit) return null;
  final r = ParsedReceipt(
    messageId: '',
    kind: MerchantKind.other,
    stage: ReceiptStage.confirmed,
    merchantName: merchant,
    when: at.toLocal(),
    totalMinor: amountMinor,
    currency: currency,
    mailKind: 'receipt',
  );
  final c = Charge(
    id: charge.id,
    amountMinor: charge.amountMinor,
    postedAt: charge.postedAt.toLocal(),
    merchant: charge.merchant,
    cardLast4: charge.cardLast4,
    currency: charge.currency,
  );
  final s = scoreCharge(r, c);
  if (s != null && s >= 0.6) return s;
  if (isGatewayLine(charge.merchant) &&
      charge.currency.toUpperCase() == currency.toUpperCase() &&
      charge.amountMinor.abs() == amountMinor &&
      charge.postedAt.difference(at).abs() <= exactAmountMergeWindow) {
    return 0.6;
  }
  return null;
}
