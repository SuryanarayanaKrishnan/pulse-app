/// Which payments a card choice means anything for.
///
/// Sending money (abroad, to a person, between your own accounts), taking
/// cash out, paying a card bill, saving and bank fees are not purchases: no
/// card earns on them that Pulse could promise, so it never suggests a card,
/// shows money back or counts missed cashback for one (#734). Every place
/// that ranks, suggests or compares cards asks [isCardPurchase].
///
/// Pure Dart, no Flutter imports.
library;

import 'remittance.dart' show classifyRemittance;
import 'types.dart' show Direction;

/// Category slugs that are not purchases at a till.
const notPurchaseCategories = {
  'salary',
  'income',
  'cc_payment',
  'fees',
  'transfer',
  'savings',
  'family',
};

final _moneyMove = RegExp(
  r'(?<![A-Z0-9])(?:'
  r'ATM|CASH (?:WITHDRAWAL|ADVANCE)|WITHDRAWAL'
  r'|(?:BANK|FUNDS?|IPI|IBAN|WIRE|ONLINE|MOBILE|MONEY|LOCAL|INSTANT|OWN ACCOUNT) (?:TRANSFER|TRF)'
  r'|TRANSFER (?:TO|FROM)|^TRANSFER$|TRF|(?:MONEY|SENT) TO|REMIT(?:TANCE)?|SEND MONEY|MONEY SENT'
  r')(?![A-Z0-9])',
);

/// True when a payment in [category] (a slug) at [merchant] is a purchase, so
/// the card it is paid with can matter. An unknown category with an ordinary
/// name counts as one.
bool isCardPurchase({String? category, String? merchant}) {
  if (notPurchaseCategories.contains(category)) return false;
  final m = (merchant ?? '')
      .toUpperCase()
      .replaceAll(RegExp(r'[^A-Z0-9]+'), ' ')
      .trim();
  if (m.isEmpty) return true;
  if (_moneyMove.hasMatch(m)) return false;
  return classifyRemittance(
        merchant: m,
        text: null,
        direction: Direction.debit,
      ) ==
      null;
}
