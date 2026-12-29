/// Money moving between the user's own accounts and cards is not spending.
///
/// Paying the Tabby bill from a SIB card, paying a Mashreq card from a Mashreq
/// account, moving cash between two own accounts: each leg is captured as its
/// own SMS or notification, and counting either leg as spend counts the same
/// money twice (the Tabby purchase itself was already captured).
///
/// This module decides, from one captured line and the user's own accounts,
/// whether it looks like such a movement. It never decides alone: callers keep
/// the line out of spend and budgets, then ask the person to confirm.
///
/// Pure Dart, no Flutter and no I/O.
library;

import 'institutions.dart';
import 'owner_name.dart';
import 'split_settle.dart' show extractTransferIds;
import 'transfer_form.dart' show sentToOwnName;
import 'types.dart';
import 'wallet_parser.dart'
    show EMoneyWalletParser, walletMentioned, walletNamed;

/// Tags written on a transaction (the `tags` JSON list).
const ownTransferTag = 'own_transfer';
const cardBillTag = 'card_bill';
const ownAccountTag = 'own_account_transfer';

/// A card bill marked paid by hand and the bank's own text or email for it
/// are one payment when they are the same amount on the same card this close
/// together: banks post a payment a day or more after it was made.
const handPaidWindow = Duration(days: 5);

/// `link:<transactionId>`: the other leg of this movement.
const linkTagPrefix = 'link:';

/// A card bill paid from a bank account and the card's receipt for it are one
/// payment, kept as the card's credit. The bank's debit is folded into it:
/// `merged:<id>` on the line that stays, `merged_into:<id>` on the one folded
/// away (soft-deleted, so a later copy of it still finds the payment), and
/// `from:<accountId>` for the account the money left.
const mergedTagPrefix = 'merged:';
const mergedIntoTagPrefix = 'merged_into:';
const fromAccountTagPrefix = 'from:';

/// `maybe_link:<transactionId>`: likely the other side, waiting for an answer.
/// Nothing else about the line changes until the person gives one (#701).
/// How a payment stood before it was linked (tags, category, counted or not,
/// looked at or not), so taking the link away puts exactly that back.
const wasTagPrefix = 'was:';
const maybeLinkTagPrefix = 'maybe_link:';

/// `not_link:<transactionId>`: the person said these are two payments.
const notLinkTagPrefix = 'not_link:';

/// The person said "that was spending": never taken for a transfer again.
const notTransferTag = 'not_transfer';

/// `move_fee:<minor units>`: what the move cost, in the line's currency.
const moveFeeTagPrefix = 'move_fee:';

/// `pays:<card account id>` on a bank's debit for a card bill when the card
/// itself has shown no receipt: the bill counts it as paid (#703).
const paysCardTagPrefix = 'pays:';

/// `maybe_pays:<card account id>`: a card this payment could have been for.
const maybePaysTagPrefix = 'maybe_pays:';

/// How far apart a card bill payment and the card's receipt for it may land:
/// banks post a payment a few days after it was made.
const cardBillWindow = handPaidWindow;

/// `orig_cat:<categoryId>`: what the line was before it was seen as a movement,
/// so "not a transfer" can put it back. Empty id means it had no category.
const origCategoryTagPrefix = 'orig_cat:';

/// A card paid through a wallet still earns on the paying card (Tabby repaid
/// from a SIB card earns SIB's online rate), so the line stays in that card's
/// cashback cycle even though it is not spending.
const rewardableTag = 'rewardable';

enum OwnTransferKind {
  /// Paying a credit card (or Tabby) bill from another account or card.
  cardBill,

  /// Moving money between two of the user's own accounts.
  ownAccount;

  String get tag => switch (this) {
    cardBill => cardBillTag,
    ownAccount => ownAccountTag,
  };

  /// The category the line is filed under: neither is spend nor income.
  String get categorySlug => switch (this) {
    cardBill => 'cc_payment',
    ownAccount => 'transfer',
  };

  static OwnTransferKind? fromTags(Iterable<String> tags) {
    if (tags.contains(cardBillTag)) return cardBill;
    if (tags.contains(ownAccountTag)) return ownAccount;
    return null;
  }
}

/// What the detector needs to know about one of the user's accounts.
class OwnAccountRef {
  const OwnAccountRef({
    required this.id,
    required this.type,
    this.institution,
    this.name,
    this.last4,
  });
  final String id;

  /// bank | credit_card | wallet | cash
  final String type;
  final String? institution, name, last4;

  bool get isCard => type == 'credit_card';
}

class OwnTransferVerdict {
  const OwnTransferVerdict(this.kind, this.reason, {this.counterpartyId});
  final OwnTransferKind kind;

  /// Short, plain: why it looks like a movement ("Tabby is one of your cards").
  final String reason;

  /// The own account at the other end, when the text or merchant names it.
  final String? counterpartyId;

  @override
  String toString() => 'OwnTransferVerdict($kind, $reason, $counterpartyId)';
}

String _norm(String s) => s
    .toUpperCase()
    .replaceAll(RegExp(r'[^A-Z0-9 ]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

final _transferMarker = RegExp(
  r'\b(?:IPI|AANI|IBAN|FUND|ONLINE|MOBILE|INSTANT|SEND\s+MONEY|TRANSFER(?:RED)?|TRF|XFER)\b',
  caseSensitive: false,
);

final _ownWords = RegExp(
  r'\bOWN\s+(?:ACCT|A/C|AC)\b|\b(?:OWN\s+ACC(?:OUNT)?|MY\s+(?:OWN\s+)?ACC(?:OUNT)?|SELF|BETWEEN\s+(?:MY\s+)?OWN|SAME\s+NAME|OWN\s+NAME)\b',
  caseSensitive: false,
);

/// "Your transfer between own accounts".
bool saysOwnAccounts(String text) => RegExp(
  r'\bbetween (?:your )?own accounts\b|\bbetween your accounts\b|\b(?:from|to) (?:your )?own account\b',
  caseSensitive: false,
).hasMatch(text);

final _billWords = RegExp(
  r'\b(?:CREDIT\s*CARD\s*(?:AUTO\s?-?PAY|DUES|PAYMENT|PMT|BILL|SETTLEMENT|REPAYMENT)|CARD\s*(?:PAYMENT|PMT|BILL|SETTLEMENT|REPAYMENT)|CC\s*(?:PAYMENT|PMT|BILL(?:\s?PAY)?)|UAEFTS\s*[:\-]?\s*(?:[A-Z&]+\s+){0,4}?CREDIT\s+CARD|PAYMENT\s+TO\s+(?:MY\s+)?(?:CREDIT\s+)?CARD|PAY(?:ING)?\s+(?:CREDIT\s+)?CARD\s+BILL|BILL\s+PAYMENT\s+(?:TO\s+)?(?:CREDIT\s+)?CARD'
  // "Payment towards Credit Card", "payment towards ADCB Credit Card XXX4321",
  // "paid to your Mashreq Credit Card", "for ADCB Credit Card XXX4321 payment".
  r'|TOWARDS\s+(?:THE\s+)?(?:PAYMENT|SETTLEMENT)\s+OF\s+(?:YOUR\s+)?(?:[A-Z]+\s+){0,3}?CARD'
  // "deducted from your account XXX456 as payment to your Card",
  // "transferred from your account XXX456 to your credit card".
  r'|(?:DEDUCTED|DEBITED|TRANSFERRED|PAID)\s+FROM\s+YOUR\s+(?:[A-Z]+\s+){0,3}?(?:ACCOUNT|A/C|ACCT)\b[^.]{0,40}?\bTO\s+YOUR\s+(?:[A-Z]+\s+){0,3}?CARD'
  r'|AS\s+(?:A\s+)?PAYMENT\s+(?:TO|FOR|TOWARDS)\s+(?:YOUR\s+)?(?:[A-Z]+\s+){0,3}?CARD'
  // "Payment of AED 3,275.40 towards your Credit Card ending 8832", "for
  // payment of Mashreq Credit Card", "towards BILLPAY AXIS BANK CREDIT CARD".
  // Never "payment of AED 50 to NOON using your credit card".
  r'|PAYMENT\s+OF\s+(?:[A-Z]{2,3}\.?\s?)?[\d,.]+\s+(?:TOWARDS|TO|FOR|INTO)\s+(?:(?!USING|WITH|VIA|FROM|ON\b|BY\b|AT\b|THROUGH)[A-Z&]+\s+){0,4}?(?:CREDIT|COVERED)\s+CARD'
  r'|(?:FOR|TOWARDS)\s+(?:THE\s+)?PAYMENT\s+OF\s+(?:(?!USING|WITH|VIA|FROM|ON\b|BY\b|AT\b)[A-Z&]+\s+){0,4}?(?:CREDIT|COVERED)\s+CARD'
  r'|(?:TOWARDS|FOR)\s+BILL\s?PAY(?:MENT)?\s+(?:[A-Z&]+\s+){0,4}?CREDIT\s+CARD'
  r'|CARD\s+(?:ENDING\s+)?(?:[X*]*\d{3,6})\s+(?:BILL\s*(?:PAID|PAYMENT|PMT)|PAYMENT|CREDITED)|BBPS[\s/\-]+(?:[A-Z&]+\s+){0,3}?(?:CREDIT\s+)?CARD|PAYMENT\s+(?:TOWARDS|FOR)\s+(?:YOUR\s+)?(?:[A-Z]+\s+){0,3}?(?:CREDIT\s+|COVERED\s+)?CARD|PAID\s+(?:TO|TOWARDS)\s+(?:YOUR\s+)?(?:[A-Z]+\s+){0,3}?CREDIT\s+CARD|CREDIT\s+CARD\s+(?:ENDING\s+)?(?:[X*]+\s?)?\d{3,4}\s+(?:PAYMENT|PMT))\b',
  caseSensitive: false,
);

/// "Card payment of AED 23.50 made at COSTA COFFEE": bought with a card.
final _paidAtAShop = RegExp(
  r'\bdebit card payment\b|\bcard payment\b(?:[^.]|\.(?=\d)){0,40}?\bat\s+(?!your\b|the\b|any\b|\d)[A-Z]',
  caseSensitive: false,
);

final _topUpWords = RegExp(
  r'\b(?:TOP\s?-?UP|TOPUP|RELOAD|LOAD(?:ING)?|ADD\s+MONEY|WALLET\s+FUNDING)\b',
  caseSensitive: false,
);

final _toCard = RegExp(
  r'\b(?:to|towards|into)\s+(?:your\s+)?(?:(?!using|with|via|from|at|on|by|through|thru)[A-Za-z&]+\s+){0,4}?(?:credit|cr\.?|covered)\s*card\b'
  // "towards CC 000XXXXXXXXX6610 BILLPAY", "towards SBI Card ending 9384 via
  // BillPay", "Thank you for paying your Emirates NBD Credit Card. Paid from".
  // "to 5213********2571": only a card prints its first six digits.
  r'|\bto\s+\d{4,6}[*xX]{4,}\d{4}\b|\bto\s+(?:cc\.|creditcard|credit\.card|sbicard|cardbill|cardpayment|ccpay|cred\.)[\w.]*@|\bfor\s+sbi\s+card\b'
  r'|\btowards\s+(?:the\s+)?(?:bill|payment|dues?|settlement)\s+(?:of|for|on)\s+your\s+(?:[a-z&]+\s+){0,4}?card\b'
  r'|\btowards\s+the\s+(?:total\s+|minimum\s+)?(?:amount\s+)?(?:due|outstanding)\s+(?:on|of|for)\s+your\s+(?:[a-z&]+\s+){0,4}?card\b'
  r'|\bbil[*/][^.]{0,25}?\bcredit\s?card\b'
  r'|\btowards\s+(?:cc|(?:[a-z]+\s+){0,3}?card)\b(?=.*\bbill\s?pay)|\bpaying\s+your\s+(?:[a-z&]+\s+){0,4}?(?:credit|covered)\s*card\b',
  caseSensitive: false,
);
final _shopping = RegExp(
  r'\b(?:purchase|spent|pos|using your|used (?:at|for)|merchant)\b',
  caseSensitive: false,
);

/// What the bank itself takes: spending, whatever it is charged to.
final _aFee = RegExp(
  r'\b(?:fees?|interest|finance charges?|penalty)\b(?: (?:of|for)\b(?:[^.]|\.(?=\d)){0,40}?)? (?:has been |have been |was |were |is )?(?:charged|levied|applied|billed)\b',
  caseSensitive: false,
);

/// Money the bank says landed on a card, in words other than "payment".
final _landedOnCard = RegExp(
  r'\b(?:received|posted|got)\b(?:[^.]|\.(?=\d)){0,60}?\b(?:for|to|towards|on)\s+(?:your\s+)?(?:[A-Za-z&]+\s+){0,4}?card\b',
  caseSensitive: false,
);

/// A credit on a card account that says it is a payment, not a refund.
final _paymentReceived = RegExp(
  r'\b(?:RECEIPT\s+OF\s+(?:YOUR\s+)?PAYMENT|RECEIPT\s+OF\s+(?:AED|INR|RS\.?|DHS?)\s?[\d,.]+|RECEIVED\s+YOUR\s+PAYMENT|PAYMENT\s+HAS\s+BEEN\s+(?:CREDITED|RECEIVED|POSTED)|PAYMENT\s+(?:OF\s+)?(?:AED|USD|DHS?)?\s?[\d,.]+\s+(?:HAS\s+BEEN\s+|WAS\s+)?(?:RECEIVED|POSTED|CREDITED)|POSTED\s+TO\s+YOUR|PAID\s+TO\s+YOUR|PAYMENT\s+TOWARDS|CARD\s+PAYMENT\s+RECEIVED|PAYMENT\s+RECEIVED|PAYMENT\s*-?\s*THANK\s*YOU|THANK\s+YOU\s+FOR\s+YOUR\s+PAYMENT|AUTOPAY|CARD\s+PAYMENT|SUCCESSFUL\s+PAYMENT|PAYMENT\s+OF)\b',
  caseSensitive: false,
);

/// A payment that says it went to a card: "payment of AED 610 received
/// towards your Credit Card", "your payment for the ADCB card".
final _cardBillReceipt = RegExp(
  r'\bRECEIVED\s+(?:AED|INR|RS\.?|DHS?)\s?[\d,.]+\s+(?:TOWARDS|FOR|TO)\s+YOUR\s+(?:[A-Z]+\s+){0,4}?CARD\b'
  r'|\bPAYMENT\b(?:[^.]|\.(?=\d)){0,60}?\b(?:TOWARDS|FOR|TO|INTO|ON)\s+(?:YOUR\s+|THE\s+)?(?:[A-Z]+\s+){0,3}?(?:CREDIT\s+|COVERED\s+)?CARD\b',
  caseSensitive: false,
);

/// A shop giving money back onto a card: "Refund of AED 120 from NOON",
/// "A credit of AED 1,250 at NOON DUBAI has been posted to your card"
/// (#221). It reads like a payment into the card, but it is a refund.
final _shopCredit = RegExp(
  r'\b(?:REFUND(?:ED)?|REVERS(?:AL|ED)|CREDIT\s+OF\s+(?:AED|USD|DHS?)?\s?[\d,.]+\s+(?:AT|FROM|BY)\s+(?!YOUR\b))',
  caseSensitive: false,
);

/// Does [haystack] (uppercase, normalised) name this institution/card word?
bool _mentions(String haystack, String? needle) {
  if (needle == null) return false;
  final n = _norm(needle);
  if (n.length < 3) return false;
  return RegExp('(?:^| )${RegExp.escape(n)}(?: |\$)').hasMatch(haystack);
}

/// The word(s) a card is known by in a merchant string: its issuer, else the
/// first word of its name ("Tabby", "SIB").
Iterable<String> _cardNames(OwnAccountRef a) sync* {
  final inst = a.institution;
  if (inst != null && inst.trim().isNotEmpty) {
    yield inst;
    final key = institutions.resolveKey(inst);
    if (key != null) yield key;
  }
  final first = (a.name ?? '').trim().split(RegExp(r'\s+')).firstOrNull;
  if (first != null && first.isNotEmpty) yield first;
}

/// Looks at one captured line. Returns null when it looks like ordinary
/// spending or income.
///
/// [text] is the full captured text (or the merchant when that is all there
/// is); [source] is the account the line was captured on.
OwnTransferVerdict? classifyOwnTransfer({
  required String? merchant,
  required String? text,
  required Direction direction,
  required OwnAccountRef source,
  required List<OwnAccountRef> accounts,
  Iterable<String> ownerNames = const [],
}) {
  final others = [
    for (final a in accounts)
      if (a.id != source.id) a,
  ];
  final body = '${merchant ?? ''} ${text ?? ''}'.trim();
  if (body.isEmpty) return null;
  // "A late payment fee of AED 241.50 has been charged to your Credit Card".
  if (direction == Direction.debit && _aFee.hasMatch(body)) return null;
  final up = _norm(body);

  // The other end, when the text names one of the user's own cards by its last
  // four digits or its issuer.
  OwnAccountRef? named;
  final digits = RegExp(r'(?<!\d)(\d{4})(?!\d)')
      .allMatches(body)
      .map((m) => m[1]);
  final last4s = {...digits};
  final ids = extractTransferIds(body);
  if (ids.ibanTail != null) last4s.add(ids.ibanTail);
  for (final a in others) {
    if (a.last4 != null && last4s.contains(a.last4)) {
      named = a;
      break;
    }
  }

  if (direction == Direction.debit) {
    // 0. Out of a bank account and to a credit card, in any words: "paid from
    // ***0658 to Mashreq credit card ***3854", "payment to Cr.Card XXX7048",
    // "taken from your account and applied to your Credit Card".
    if (!source.isCard && _toCard.hasMatch(body) && !_shopping.hasMatch(body)) {
      final card = named != null && named.isCard
          ? named
          : _cardNamed(others, up);
      return OwnTransferVerdict(
        OwnTransferKind.cardBill,
        card == null ? 'A card bill payment' : 'Paying your ${_label(card)}',
        counterpartyId: card?.id,
      );
    }
    // 1. "Credit card payment", "Payment to card XXXX1234", and any debit of
    // an account that names one of the person's credit cards by its digits.
    if ((_billWords.hasMatch(body) &&
            !(named == null && _paidAtAShop.hasMatch(body))) ||
        (!source.isCard &&
            named != null &&
            named.isCard &&
            !_shopping.hasMatch(body) &&
            RegExp(
              '\\bcard\\b[^.]{0,20}?${named.last4}\\b',
              caseSensitive: false,
            ).hasMatch(body))) {
      final card = named != null && named.isCard
          ? named
          : _cardNamed(others, up);
      return OwnTransferVerdict(
        OwnTransferKind.cardBill,
        card == null ? 'A card bill payment' : 'Paying your ${_label(card)}',
        counterpartyId: card?.id,
      );
    }
    // 2. The merchant is one of the user's own cards: paying Tabby. Only the
    // merchant counts: the rest of the text often names the card that PAID
    // ("Apple Pay NOON.COM AED 120 Emirates NBD"), which is a purchase.
    final m = _norm(merchant ?? '');
    // Cash from "ENBD ATM" is not a payment to an ENBD card.
    final card = m.isEmpty || _atATM.hasMatch(body)
        ? null
        : _cardNamed(others, m);
    if (card != null && card.isCard) {
      return OwnTransferVerdict(
        OwnTransferKind.cardBill,
        '${_label(card)} is one of your cards',
        counterpartyId: card.id,
      );
    }
    // 2b. Topping up one of the user's own e-money wallets from a card or
    // account ("E& MONEY TOP UP"): the spending shows when the wallet pays.
    final wallet = m.isEmpty ? null : _walletNamed(others, merchant ?? '');
    if (wallet != null) {
      return OwnTransferVerdict(
        OwnTransferKind.ownAccount,
        'Money added to your ${_label(wallet)}',
        counterpartyId: wallet.id,
      );
    }
    // "CAREEM PAY TOP UP" with no wallet account yet: still money moved into
    // the person's own wallet. Its spending shows when the wallet pays.
    final topUpOf = walletMentioned(merchant ?? '');
    if (topUpOf != null && _topUpWords.hasMatch(merchant ?? '')) {
      return OwnTransferVerdict(
        OwnTransferKind.ownAccount,
        'Money added to your ${topUpOf.name} wallet',
      );
    }
    // 3. A transfer that says it is to the user's own account.
    if (_ownWords.hasMatch(body) &&
        (_transferMarker.hasMatch(body) || !_shopping.hasMatch(body))) {
      return OwnTransferVerdict(
        OwnTransferKind.ownAccount,
        'A transfer between your own accounts',
        counterpartyId: named?.id,
      );
    }
    // 3b. The payee carries the person's own full name.
    if (!source.isCard &&
        !(named?.isCard ?? false) &&
        (sentToOwnName(text ?? '') ||
            ownerNames.any((n) => otherEndIs(text ?? '', n)))) {
      return OwnTransferVerdict(
        OwnTransferKind.ownAccount,
        'Sent to an account in your own name',
        counterpartyId: named?.id,
      );
    }
    // 4. A transfer to an account number that is one of the user's own.
    if (_transferMarker.hasMatch(body) && named != null) {
      return OwnTransferVerdict(
        named.isCard ? OwnTransferKind.cardBill : OwnTransferKind.ownAccount,
        'Goes to your ${_label(named)}',
        counterpartyId: named.id,
      );
    }
    return null;
  }

  // Credits.
  // Money added to a wallet came from the person's own card or account.
  if (source.type == 'wallet' &&
      (merchant ?? '').trim() == EMoneyWalletParser.topUpMerchant) {
    return OwnTransferVerdict(
      OwnTransferKind.ownAccount,
      'Money added to your ${_label(source)}',
      counterpartyId: named?.id,
    );
  }
  // "Card payment received ... your Credit Card" on the "Card not known"
  // placeholder: the text itself says which kind of account took it.
  final unknownCard =
      source.type == 'unconfirmed' &&
      source.name == 'Card not known' &&
      RegExp(r'\bCARD\b', caseSensitive: false).hasMatch(body);
  if ((source.isCard || unknownCard) &&
      (_paymentReceived.hasMatch(body) ||
          (_landedOnCard.hasMatch(body) &&
              !RegExp(
                r'\b(?:cash ?back|reward|interest|waiver|credit of)\b',
                caseSensitive: false,
              ).hasMatch(body))) &&
      !_shopCredit.hasMatch(body)) {
    return OwnTransferVerdict(
      OwnTransferKind.cardBill,
      'A payment into your ${_label(source)}',
    );
  }
  // The bank's receipt for a card bill, posted on the paying account because
  // it names no card digits: "we have received your payment of AED 2,450
  // towards your Emirates Islamic Credit Card". Not income.
  if (!source.isCard &&
      source.type != 'wallet' &&
      _paymentReceived.hasMatch(body) &&
      _cardBillReceipt.hasMatch(body) &&
      !_shopCredit.hasMatch(body)) {
    return const OwnTransferVerdict(
      OwnTransferKind.cardBill,
      'A receipt for your card bill payment',
    );
  }
  // Money that comes from the person's own name. Pay and money back never do.
  if (!source.isCard &&
      source.type != 'wallet' &&
      !_shopCredit.hasMatch(body) &&
      !_payOrProfit.hasMatch(body) &&
      ownerNames.any((n) => otherEndIs(text ?? '', n))) {
    return OwnTransferVerdict(
      OwnTransferKind.ownAccount,
      'Comes from an account in your own name',
      counterpartyId: named != null && !named.isCard ? named.id : null,
    );
  }
  if (!source.isCard &&
      (_transferMarker.hasMatch(body) ||
          RegExp(
            r'\bown a(?:ccount|cct|/c)\b',
            caseSensitive: false,
          ).hasMatch(body))) {
    if (_ownWords.hasMatch(body)) {
      return OwnTransferVerdict(
        OwnTransferKind.ownAccount,
        'A transfer between your own accounts',
        counterpartyId: named?.id,
      );
    }
    if (named != null && !named.isCard) {
      return OwnTransferVerdict(
        OwnTransferKind.ownAccount,
        'Comes from your ${_label(named)}',
        counterpartyId: named.id,
      );
    }
  }
  return null;
}

final _payOrProfit = RegExp(
  r'\b(?:salary|payroll|wps|interest|profit|dividend|cash ?back|cheque(?! deposits?))\b',
  caseSensitive: false,
);

OwnAccountRef? _walletNamed(List<OwnAccountRef> others, String merchant) {
  final w = walletMentioned(merchant);
  if (w == null) return null;
  for (final a in others) {
    if (a.type == 'wallet' && walletNamed(a.institution) == w) return a;
  }
  return null;
}

final _atATM = RegExp(
  r'\bATM\b|\bcash (?:withdrawal|withdrawn)\b',
  caseSensitive: false,
);

/// The one card [up] names. Two that fit are no answer: which one was paid is
/// then settled by the bill or by asking.
OwnAccountRef? _cardNamed(List<OwnAccountRef> others, String up) {
  OwnAccountRef? hit;
  for (final a in others) {
    if (!a.isCard) continue;
    if (!_cardNames(a).any((n) => _mentions(up, n))) continue;
    if (hit != null) return null;
    hit = a;
  }
  return hit;
}

final _cardDigits = RegExp(
  r'\bcard\b[^.\n]{0,24}?(?:[xX*•]{2,}[xX*• ]*|ending (?:with |in )?|no\.? ?)(\d{4})\b',
  caseSensitive: false,
);

/// [text] pays a card by digits none of [accounts] has: someone else's, or
/// one not in Pulse yet. It must not count towards another card's bill.
bool paysUnknownCard(String text, List<OwnAccountRef> accounts) {
  final m = _cardDigits.firstMatch(text);
  return m != null && !accounts.any((a) => a.last4 == m[1]);
}

String _label(OwnAccountRef a) {
  final n = (a.name ?? '').trim();
  final i = (a.institution ?? '').trim();
  final base = n.isNotEmpty ? n : (i.isNotEmpty ? i : 'account');
  return a.last4 == null ? base : '$base ····${a.last4}';
}

/// One side of a possible movement, for pairing.
class TransferLeg {
  const TransferLeg({
    required this.id,
    required this.accountId,
    required this.amountMinor,
    required this.currency,
    required this.direction,
    required this.postedAt,
    this.flagged = false,
    this.linked = false,
    this.accountIsCard = false,
  });
  final String id, accountId, currency;
  final int amountMinor;
  final Direction direction;
  final DateTime postedAt;

  /// Already seen as a movement by the detector.
  final bool flagged;

  /// Already paired with another leg.
  final bool linked;
  final bool accountIsCard;
}

/// How far apart the two legs of one movement may land.
const pairWindow = Duration(days: 2);

/// The other leg of [leg]: opposite direction, another account, same amount
/// and currency, close in time, not yet paired. [candidates] are everything
/// nearby. The nearest in time wins; on a tie the flagged one does.
TransferLeg? findOtherLeg(
  TransferLeg leg,
  Iterable<TransferLeg> candidates, {
  Duration window = pairWindow,
}) {
  TransferLeg? best;
  Duration? bestGap;
  for (final c in candidates) {
    if (c.id == leg.id ||
        c.linked ||
        c.accountId == leg.accountId ||
        c.direction == leg.direction ||
        c.amountMinor != leg.amountMinor ||
        c.currency != leg.currency) {
      continue;
    }
    final gap = c.postedAt.difference(leg.postedAt).abs();
    if (gap > window) continue;
    if (best == null ||
        gap < bestGap! ||
        (gap == bestGap && c.flagged && !best.flagged)) {
      best = c;
      bestGap = gap;
    }
  }
  return best;
}
