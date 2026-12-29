/// Two lines, one movement: is this debit on one of the person's accounts and
/// that credit on another the same money (#700, #702)?
///
/// UAE to NRE is AED out and INR in. NRE to a local account is INR out and INR
/// in, often with no "own account" wording on either side. Counting the debit
/// as spending and the credit as income counts the same money twice; pairing
/// two lines that only look alike hides real spending. So there are three
/// answers: [TransferFit.sure] when the messages themselves prove it,
/// [TransferFit.ask] when it is likely, [TransferFit.no] otherwise.
///
/// Pure Dart, no Flutter and no I/O.
library;

import 'indian_banks.dart' show indianBankNamed;
import 'institutions.dart';
import 'remittance.dart' show remitProviders;
import 'types.dart';

enum TransferFit { no, ask, sure }

/// One captured line on one of the person's own accounts.
class MoveLine {
  const MoveLine({
    required this.id,
    required this.accountId,
    required this.direction,
    required this.amountMinor,
    required this.currency,
    required this.at,
    this.text = '',
    this.last4,
    this.isCard = false,
    this.isShop = false,
    this.isPay = false,
    this.isOwnFlagged = false,
    this.dateOnly = false,
    this.bank,
  });
  final String id, accountId, currency;

  /// The bank the account is with, as the person has it in Pulse.
  final String? bank;
  final Direction direction;
  final int amountMinor;
  final DateTime at;

  /// Everything the message or statement line said.
  final String text;

  /// The digits of the account the line is on.
  final String? last4;
  final bool isCard;

  /// Filed under a shop category, or a refund from one.
  final bool isShop;

  /// Salary or other pay.
  final bool isPay;

  /// The line's own words already say it is a move between own accounts.
  final bool isOwnFlagged;

  /// Known only to the day (a statement line).
  final bool dateOnly;
}

/// Units of the credit's currency per unit of the debit's, and whether it is
/// that day's market rate (true) or a built-in stand-in (false).
class MoveRate {
  const MoveRate(this.value, {required this.live});
  final double value;
  final bool live;
}

class TransferMatch {
  const TransferMatch(
    this.fit, {
    this.rank = 0,
    this.reason = '',
    this.feeMinor,
    this.rate,
  });
  static const none = TransferMatch(TransferFit.no);
  final TransferFit fit;

  /// How strong the proof is, to choose between candidates: 3 the messages
  /// share a reference or a stated amount, 2 they name the account, 1 their
  /// words fit.
  final int rank;

  /// Short and plain, for the review card.
  final String reason;

  /// What the move cost, in the debit's currency, when both sides are in it.
  final int? feeMinor;

  /// Received per unit sent, across currencies.
  final double? rate;
}

/// The credit may be stamped a little before the debit's own message.
const _creditEarly = Duration(days: 1);

/// Money abroad can take a few working days.
const crossBorderWindow = Duration(days: 5);

/// Inside one country it is same day or next.
const localWindow = Duration(days: 2);

/// How far the rate a person gets may sit from the market's.
const liveRateTolerance = 0.03;

/// The built-in rate is a stand-in and can be months old.
const staleRateTolerance = 0.08;

final _moveWords = RegExp(
  r'\b(?:transfer(?:red)?|trf|tfr|xfer|remit(?:tance|ted)?|swift|telegraphic|tt|imps|neft|rtgs|upi|ipi|ipp|aani|fts|uaefts|send money|money sent|sent|p2a|outward|inward|fund(?:s)?|beneficiary|standing (?:order|instruction)|own (?:account|a/c))\b',
  caseSensitive: false,
);

final _outAbroad = RegExp(
  r'\b(?:outward|overseas|international|foreign|abroad|cross.?border|remit(?:tance|ted)?|swift|telegraphic|tt|india|inr|directremit|quick ?remit|instant remit)\b',
  caseSensitive: false,
);

final _inAbroad = RegExp(
  r'\b(?:inward|foreign|overseas|remit(?:tance|ted)?|swift|telegraphic|tt|exchange|fx|forex|nre|nri|quick ?remit|vostro|rda|mtss)\b',
  caseSensitive: false,
);

/// The provider a debit names ("AL ANSARI EXCHANGE"): money put into it
/// comes out at the other end.
final _provider = RegExp(
  '\\b(?:${remitProviders.map((p) => p.pattern).join('|')}|WISE)\\b',
  caseSensitive: false,
);

/// [text] names an exchange house or a remittance firm.
bool viaRemittanceFirm(String text) =>
    _provider.hasMatch(text) ||
    RegExp(r'\bexch(?:ange)?\b', caseSensitive: false).hasMatch(text);

/// Never one side of a move, whatever the amounts say.
final _neverOut = RegExp(
  r'\b(?:purchase|spent|pos|point of sale|atm|cash withdrawal|withdrawn at|emi|sip|insurance|premium|loan|rent|school|fees? (?:for|of)|charges?(?: of|:)|subscription|used (?:for|at)|swiped|bill ?pay(?:ment)?|biller|recharge|merchant)\b',
  caseSensitive: false,
);
final _feeAside = RegExp(
  r'\b(?:incl(?:uding|usive of|\.)?|plus|after)\s+(?:our|the|a|an|your|of)?\s*(?:[a-z]+\s+)?(?:fees?|charges?)\s+of\b',
  caseSensitive: false,
);
final _neverIn = RegExp(
  r'\b(?:refund(?:ed)?|revers(?:al|ed)|cash ?back|salary|sal|payroll|wps|interest|int\.? ?(?:pd|paid|cr)|dividend|div|invoice|inv|matur(?:ed|ity)|fd\b[^.]{0,30}\b(?:closure|proceeds)|disburs\w*|redemption|reward|prize|loan disburs\w*|claim|rent|commission|bonus|pension|cash deposit|cheque(?! deposits? in)|chq)\b',
  caseSensitive: false,
);

final _ownWords = RegExp(
  r'\b(?:own\s+(?:a/?c|acc(?:oun)?ts?|bank|fund|transfer)|my\s+(?:own\s+)?(?:a/?c|acc(?:oun)?t|nre|nro|savings)|self(?:\s+transfer)?|between\s+(?:my|your|own)|to\s+self|same\s+name|own\s+name|to\s+your\s+(?:own|other|nre|nro))\b',
  caseSensitive: false,
);

/// Digits that follow a word for an account or a mask, never a year, an
/// amount or a reference.
final _accountDigits = RegExp(
  r'(?:\b(?:a\s?/\s?c|acct?|account|iban|ending|ends|card)\b\.?(?:\s*(?:no|number|with|in)\b\.?)?\s*:?\s*\(?(?:[A-Z]{2}\d{2})?[xX*•#\d]*?|[xX*•#]{1,}\d*?)(\d{4})(?!\d|[,.]\d)',
  caseSensitive: false,
);

/// The last four digits of every account a text names.
Set<String> accountDigitsIn(String text) => {
  for (final m in _accountDigits.allMatches(text)) m.group(1)!,
};

final _refToken = RegExp(
  r'(?<![A-Za-z0-9])[A-Za-z]{0,6}\d[A-Za-z0-9]{6,24}(?![A-Za-z0-9])',
);

/// Bank references in a text: long tokens with mostly digits. Phone numbers,
/// amounts and dates are not references.
Set<String> moveReferences(String text) => {
  for (final m in _refToken.allMatches(text))
    if (_isReference(m[0]!) &&
        !_phoneBefore.hasMatch(
          text.substring(m.start < 40 ? 0 : m.start - 40, m.start),
        )) ...{
      m[0]!.toUpperCase(),
      // "P60418825" at the bank is "60418825" at the firm.
      if (RegExp(
            r'^[A-Z]{1,3}(\d{8,})$',
            caseSensitive: false,
          ).firstMatch(m[0]!)
          case final n?)
        n[1]!,
    },
};

/// "Not you? Call 600540000 or SMS BLOCK to 9000000000".
final _phoneBefore = RegExp(
  r'\b(?:call|dial|contact|phone|tel|ring|sms|whatsapp|helpline|customer care|support)\b[^.;\n]{0,34}$',
  caseSensitive: false,
);

bool _looksLikeDate(String d) {
  bool ok(String day, String month, String year) =>
      int.parse(day) <= 31 && int.parse(month) <= 12 && year.startsWith('20');
  return ok(d.substring(0, 2), d.substring(2, 4), d.substring(4)) ||
      ok(d.substring(6), d.substring(4, 6), d.substring(0, 4));
}

bool _isReference(String s) {
  final digits = s.replaceAll(RegExp(r'\D'), '');
  // "CBDTT8840127": letters in front make seven digits a reference.
  if (digits.length < (RegExp(r'^[A-Za-z]{2,}\d+$').hasMatch(s) ? 7 : 8)) {
    return false;
  }
  if (s == digits) {
    // 8 digits can be a date; +971 and +91 numbers are phones, and so is a
    // ten digit Indian mobile.
    if (digits.length < 9 && _looksLikeDate(digits)) return false;
    if (RegExp(
      r'^(?:600\d{6}|1?80\d{5,9}|1860\d+|971\d{9}|91[6-9]\d{9}|0?5\d{8}|[6-9]\d{9})$',
    ).hasMatch(digits)) {
      return false;
    }
  }
  // A masked or full account number is not a reference: "xxxx1234".
  if (RegExp(r'^[xX]{2,}').hasMatch(s)) return false;
  return true;
}

final _statedAmount = RegExp(
  r'(?<![A-Za-z])(INR|Rs\.?|₹|AED|USD|EUR|GBP|PKR|PHP|SAR)\s*(\d[\d,]*(?:\.\d{1,2})?)'
  r'|(\d[\d,]*(?:\.\d{1,2})?)\s*(INR|AED|USD|EUR|GBP|PKR|PHP|SAR)(?![A-Za-z])',
  caseSensitive: false,
);
final _balanceBefore = RegExp(
  r'\b(?:bal(?:ance)?|limit|avl|avail(?:able)?|fees?|charges?|rate)\b[^\d]{0,18}$',
  caseSensitive: false,
);

/// Amounts in [currency] that [text] states, balances and fees left out.
Set<int> statedAmounts(String text, String currency) => {
  for (final m in _statedAmount.allMatches(text))
    if (_code(m.group(1) ?? m.group(4)!) == currency &&
        !_balanceBefore.hasMatch(
          text.substring(m.start < 28 ? 0 : m.start - 28, m.start),
        ))
      ?parseMinorUnits(m.group(2) ?? m.group(3)!),
};

/// [text] states exactly this amount and names its currency, even with words
/// between them ("INR to be credited: 2,11,957.50"). Round thousands need the
/// currency right beside them.
bool statesAmount(String text, String currency, int minor) {
  if (statedAmounts(text, currency).contains(minor)) return true;
  if (minor % 100000 == 0) return false;
  final names = currency == 'INR'
      ? RegExp(r'\b(?:INR|Rs)\b|₹|\brupees\b', caseSensitive: false)
      : RegExp('\\b$currency\\b', caseSensitive: false);
  if (!names.hasMatch(text)) return false;
  for (final m in RegExp(r'\d[\d,]*(?:\.\d{1,2})').allMatches(text)) {
    if (parseMinorUnits(m[0]!) == minor &&
        !_balanceBefore.hasMatch(
          text.substring(m.start < 28 ? 0 : m.start - 28, m.start),
        )) {
      return true;
    }
  }
  return false;
}

String _code(String s) {
  final u = s.toUpperCase().replaceAll('.', '');
  return u == 'RS' || u == '₹' ? 'INR' : u;
}

const _notNames = {
  'TRANSFER', 'TRANSFERRED', 'TRF', 'IMPS', 'NEFT', 'RTGS', 'UPI', 'IPI', //
  'SELF', 'SENDER', 'LEFT', 'MOVED', 'GETS', 'INVOICE', 'CREDIT', 'DEBIT',
  'AANI', 'BANK', 'ACCOUNT', 'YOUR', 'FROM', 'THE', 'HAS', 'BEEN', 'WITH',
  'DEAR', 'CUSTOMER', 'REF', 'INR', 'AED', 'USD', 'CREDITED', 'DEBITED',
  'NRE', 'NRO', 'SAVINGS', 'CURRENT', 'PAYMENT', 'MONEY', 'SENT', 'FOR',
  'INDIA', 'ENDING', 'NUMBER', 'BALANCE', 'AVAILABLE', 'OWN', 'MR',
  'MRS', 'MS', 'FUND', 'FUNDS', 'INWARD', 'OUTWARD', 'REMITTANCE', 'LTD',
  'EXCHANGE', 'INTERNATIONAL', 'OVERSEAS', 'LLC', 'HDFC', 'ICICI', 'SBI',
  'AXIS', 'KOTAK', 'IBAN', 'CARD', 'CBD', 'DIB', 'ENBD', 'FAB', 'ADCB',
  'ADIB', 'SIB', 'RAK', 'RAKBANK', 'MASHREQ', 'HSBC', 'WIO', 'LIV', 'IDFC',
  'FEDERAL', 'INDUSIND', 'PNB', 'BARODA', 'CANARA', 'EMIRATES', 'NBD',
  'ISLAMIC',
  'DUBAI',
  'UAE',
  'OTHER',
  'WILL',
  'GET',
  'RECEIVE',
  'RECEIVES',
  'PAYER',
  'APP',
  'INTERNET',
  'PERSONAL',
  'FAMILY',
  'MAINTENANCE',
  'PURPOSE',
  'GIFT',
  'RMT',
  'THROUGH',
  'CREDITS',
  'STATE',
  'UNION',
  'REM',
  'AVL',
  'BAL',
  'BRANCH',
  'AMOUNT',
  'FIRST',
  'SOUTH',
  'INDIAN',
  'MOBILE',
  'BANKING',
  'NEO',
  'LIMITED',
  'TRANSACTION',
  'NOT',
  'YOU',
  'BENEFICIARY',
  'A',
  'AC',
  'ON',
  'VIA',
  'BY',
  'TO',
  'AND',
};

final _outName = RegExp(
  r"\b(?:to|in favou?r of|beneficiary(?: name)?:?|payee:?|benef:?|(?:outward|outgoing) (?:funds? )?(?:transfer|remittance)(?: -)?)\s+(?!to\b|your\b|a/?c\b|acc)([A-Za-z][A-Za-z.' ]{2,40})",
  caseSensitive: false,
);
final _inName = RegExp(
  r"\b(?:from|by|sender:?|remitter:?|ordering customer:?|fcy remit|(?:inward|incoming) (?:funds? )?(?:transfer|remittance)(?: -)?)\s+(?!from\b|of\b|your\b|a/?c\b|acc)([A-Za-z][A-Za-z.' ]{2,40})",
  caseSensitive: false,
);

final _sentYou = RegExp(
  r"\b([A-Z][A-Za-z.']+(?: [A-Z][A-Za-z.']+){1,3}) (?:has )?(?:sent|paid) you\b",
);

/// "; VASANTHA SESHADRI credited", "from prakash.shop@ybl".
final _thenName = RegExp(
  r';\s*([A-Za-z][A-Za-z. ]{2,40}?)\s+credited',
  caseSensitive: false,
);
final _vpaName = RegExp(
  r'\b(?:from|to|by)\s+(?:vpa\s+)?([A-Za-z][\w.\-]{2,40})@[a-z]',
  caseSensitive: false,
);
final _slashName = RegExp(
  r"[/\-]\s?([A-Za-z][A-Za-z.' ]{4,40}?)(?=[/\-]|\.?\s*$|\.\s|\s+inv\b|\s+\d)",
  caseSensitive: false,
);

/// "Ref: HARBOUR LANE EVENTS INV 44".
final _refName = RegExp(
  r"\b(?:ref|info|narration|remarks?|details?)\s*:\s*([A-Za-z][A-Za-z&.' ]{4,40})",
  caseSensitive: false,
);

/// The words of the person or firm a line names, or empty.
Set<String> nameWordsIn(String text, Direction direction) => {
  for (final n in _namesIn(text, direction)) ...n,
};

/// Each name on its own, as a set of words.
List<Set<String>> _namesIn(String text, Direction direction) {
  final re = direction == Direction.debit ? _outName : _inName;
  final out = <Set<String>>[];
  final hits = [
    ...re.allMatches(text).map((m) => m[1]!),
    ..._slashName.allMatches(text).map((m) => m[1]!),
    if (direction == Direction.credit)
      ..._sentYou.allMatches(text).map((m) => m[1]!),
    if (direction == Direction.debit)
      ..._thenName.allMatches(text).map((m) => m[1]!),
    ..._refName.allMatches(text).map((m) => m[1]!),
    ..._vpaName.allMatches(text).map((m) => m[1]!),
  ];
  for (final h in hits) {
    // A name ends where the next field starts.
    final cut = h
        .split(
          RegExp(
            r'(?<=[A-Za-z]{3})\.\s|\b(?:on|ref|via|for|has|was|is|a/?c|acc(?:oun)?t|bank|with|using|at|dated?|and|in|of)\b',
            caseSensitive: false,
          ),
        )
        .first;
    out.add({
      for (final w in cut.toUpperCase().split(RegExp(r'[^A-Z]+')))
        if (w.length >= 3 && !_notNames.contains(w)) w,
    });
  }
  return out;
}

/// False when no rate, fee or shared reference could reconcile the two
/// amounts. Asked before any words are read, because that is what most lines
/// of a long history are.
bool amountsCouldFit(
  int debitMinor,
  int creditMinor,
  MoveRate? rate, {
  required bool cross,
}) {
  if (cross) {
    if (rate == null || rate.value <= 0) return true;
    final fair = debitMinor * rate.value;
    return creditMinor >= fair * 0.80 && creditMinor <= fair * 1.20;
  }
  final diff = debitMinor - creditMinor;
  return diff >= 0 && diff <= 15000 && diff <= debitMinor * 0.05;
}

const _ifscPrefix = {
  'hdfc': 'HDFC', 'icici': 'ICIC', 'sbi': 'SBIN', 'axis': 'UTIB', //
  'kotak': 'KKBK', 'idfc': 'IDFB', 'yes': 'YESB', 'federal': 'FDRL',
  'pnb': 'PUNB', 'bob': 'BARB', 'canara': 'CNRB', 'indusind': 'INDB',
  'rbl': 'RATN', 'union': 'UBIN', 'idbi': 'IBKL', 'boi': 'BKID',
};

/// [text] names the bank [name], in full, short, or by its Indian bank code
/// ("NEFT/FDRL/...").
bool namesBank(String text, String? name) {
  if (name == null) return false;
  final uae = institutions.get(institutions.resolveKey(name) ?? '');
  final india = indianBankNamed(name);
  final words = {
    if (uae != null) ...[uae.name, uae.key, ...uae.aliases],
    if (india != null) ...[india.name, india.key, ...india.aliases],
    ?_ifscPrefix[india?.key],
  };
  final code = _ifscPrefix[india?.key];
  if (code != null &&
      RegExp('(?<![A-Z])$code(?:[A-Z0-9]*\\d|(?![A-Z]))').hasMatch(text)) {
    return true;
  }
  return words.any(
    (w) =>
        w.length >= 3 &&
        RegExp(
          '(?<![A-Za-z])${RegExp.escape(w)}(?![A-Za-z])',
          caseSensitive: false,
        ).hasMatch(text),
  );
}

/// Judges one debit and one credit. [rate] is needed across currencies.
/// [knownRoute] is true when the person already confirmed a move between
/// these two accounts.
TransferMatch matchMove(
  MoveLine debit,
  MoveLine credit, {
  MoveRate? rate,
  bool knownRoute = false,
}) {
  if (debit.direction != Direction.debit ||
      credit.direction != Direction.credit ||
      debit.accountId == credit.accountId ||
      debit.amountMinor <= 0 ||
      credit.amountMinor <= 0 ||
      debit.isCard ||
      credit.isCard) {
    return TransferMatch.none;
  }
  final cross = debit.currency != credit.currency;
  final gap = credit.at.difference(debit.at);
  final day = (debit.dateOnly || credit.dateOnly)
      ? const Duration(days: 1)
      : Duration.zero;
  if (gap < -(_creditEarly + day) || gap > crossBorderWindow + day) {
    return TransferMatch.none;
  }

  if (!amountsCouldFit(
    debit.amountMinor,
    credit.amountMinor,
    rate,
    cross: cross,
  )) {
    return TransferMatch.none;
  }

  // "1,508.40 USD left, including our fee of 8.40": the fee is not what the
  // line is for.
  final dt = debit.text.replaceAll(_feeAside, ' '), ct = credit.text;
  // Proof in the messages themselves.
  final sameRef = moveReferences(dt)
      .intersection(moveReferences(ct))
      .isNotEmpty;
  final stated =
      cross &&
      (statesAmount(dt, credit.currency, credit.amountMinor) ||
          statesAmount(ct, debit.currency, debit.amountMinor));
  final named =
      (credit.last4 != null &&
          credit.last4 != debit.last4 &&
          accountDigitsIn(dt).contains(credit.last4)) ||
      (debit.last4 != null &&
          credit.last4 != debit.last4 &&
          accountDigitsIn(ct).contains(debit.last4));
  final own =
      _ownWords.hasMatch(dt) ||
      _ownWords.hasMatch(ct) ||
      debit.isOwnFlagged ||
      credit.isOwnFlagged;

  // What the words rule out. A reference both banks print outranks them.
  // Salary and shops are never one side, whatever both texts share.
  if (credit.isPay ||
      (credit.isShop && !_provider.hasMatch(ct)) ||
      (debit.isShop && !_provider.hasMatch(dt))) {
    return TransferMatch.none;
  }
  if (!sameRef) {
    if (_neverIn.hasMatch(ct) || credit.isPay) return TransferMatch.none;
    if (_neverOut.hasMatch(dt) && !_provider.hasMatch(dt)) {
      return TransferMatch.none;
    }
    if ((debit.isShop && !_provider.hasMatch(dt)) ||
        (credit.isShop && !_provider.hasMatch(ct))) {
      return TransferMatch.none;
    }
  }

  // Do the amounts agree?
  int? fee;
  double? got;
  var amountFits = false, close = false;
  if (cross) {
    got = credit.amountMinor / debit.amountMinor;
    if (rate != null && rate.value > 0) {
      final tol = rate.live ? liveRateTolerance : staleRateTolerance;
      final fair = debit.amountMinor * rate.value;
      // A flat fee weighs more on a small transfer.
      final flat = debit.amountMinor * 0.05 < 8000
          ? debit.amountMinor * 0.05
          : 8000.0;
      final low = (debit.amountMinor - flat) * rate.value * (1 - tol);
      amountFits =
          credit.amountMinor >= low && credit.amountMinor <= fair * (1 + tol);
      close = amountFits;
      if (!amountFits) {
        // Stated amounts and shared references still need a rate that is
        // not absurd: a wrong read must not pair.
        final wide =
            credit.amountMinor >= fair * 0.85 &&
            credit.amountMinor <= fair * 1.15;
        amountFits = wide && (sameRef || stated);
      }
    } else {
      amountFits = sameRef || stated;
    }
  } else {
    final diff = debit.amountMinor - credit.amountMinor;
    if (diff == 0) {
      amountFits = close = true;
    } else if (diff > 0 && diff <= 15000 && diff <= debit.amountMinor * 0.05) {
      fee = diff;
      amountFits = true;
      close = diff <= debit.amountMinor * 0.01;
    }
  }
  if (!amountFits) return TransferMatch.none;

  TransferMatch as(TransferFit f, int rank, String why) =>
      TransferMatch(f, rank: rank, reason: why, feeMinor: fee, rate: got);

  if (sameRef) {
    return as(TransferFit.sure, 3, 'Both banks give the same reference');
  }
  final names = (
    nameWordsIn(dt, Direction.debit),
    nameWordsIn(ct, Direction.credit),
  );
  final sameName = names.$1.intersection(names.$2).isNotEmpty;
  // A firm in the middle ("AL ANSARI EXCHANGE") is named on one side only.
  final viaFirm = _provider.hasMatch(dt) || _provider.hasMatch(ct);
  final differentPeople =
      names.$1.isNotEmpty && names.$2.isNotEmpty && !sameName && !viaFirm;

  // Someone on one side only, and not the person's own firm or name.
  final outOwn = _ownWords.hasMatch(dt) || debit.isOwnFlagged;
  final inOwn = _ownWords.hasMatch(ct) || credit.isOwnFlagged;
  final stranger =
      !sameName &&
      !viaFirm &&
      ((!inOwn && names.$2.isNotEmpty) || (!outOwn && names.$1.isNotEmpty));
  // The money that arrived says it came from someone, and nothing ties that
  // someone to the payment: never certain, whatever else fits.
  final fromSomeone =
      !sameName && !inOwn && names.$2.isNotEmpty && !_provider.hasMatch(ct);
  if (stated) {
    if (differentPeople && !own) return TransferMatch.none;
    // A round sum can be a coincidence; an odd one to the paisa is not.
    final round = credit.amountMinor % 500000 == 0;
    // Whole hundreds from someone named can be their money, not this.
    final plain = credit.amountMinor % 10000 == 0;
    if ((fromSomeone && plain && !named) ||
        (round && !named && !own && !sameName)) {
      return as(TransferFit.ask, 3, 'The amount that arrived was named');
    }
    return as(
      TransferFit.sure,
      3,
      'The amount that arrived is the one the transfer named',
    );
  }

  // The debit names an account, and it is not the one this credit is on.
  if (!viaFirm && debit.last4 != null && credit.last4 != null) {
    final to = accountDigitsIn(dt)..remove(debit.last4);
    if (to.isNotEmpty && !to.contains(credit.last4)) return TransferMatch.none;
  }
  if (named && !differentPeople) {
    return as(
      // The very same amount to the account it names leaves no doubt; one
      // that only fits the rate can be another payment of that day.
      fromSomeone && (cross || fee != null)
          ? TransferFit.ask
          : TransferFit.sure,
      2,
      'The message names your other account',
    );
  }
  // The same full name was paid at one of the person's banks and pays in at
  // another, for the same money. It is the person; and were it a friend who
  // sent it straight back, nothing was spent or earned either.
  final paid = _namesIn(dt, Direction.debit);
  final came = _namesIn(ct, Direction.credit);
  if (close &&
      paid.any(
        (a) =>
            a.length >= 2 &&
            came.any((b) => a.length == b.length && a.containsAll(b)),
      ) &&
      // Not even a stand-in rate is needed to the penny: two banks, one name.
      (cross || fee == null && gap.abs() <= const Duration(hours: 24) + day)) {
    return as(TransferFit.sure, 2, 'The same name at both of your banks');
  }
  // The same person was paid and paid, and each bank names the other one.
  if (close &&
      names.$1.intersection(names.$2).length >= 2 &&
      namesBank(dt, credit.bank) &&
      namesBank(ct, debit.bank)) {
    return as(
      cross && !(rate?.live ?? false) ? TransferFit.ask : TransferFit.sure,
      2,
      'The same name at both of your banks',
    );
  }
  if (differentPeople && !own) return TransferMatch.none;
  if (!cross && gap.abs() > localWindow + day) return TransferMatch.none;

  final moveOut = _moveWords.hasMatch(dt) || _provider.hasMatch(dt) || own;
  final moveIn = _moveWords.hasMatch(ct) || own;
  // Put into an exchange house, and in from there under the person's own name.
  if (cross && close && inOwn && _provider.hasMatch(dt)) {
    return as(TransferFit.sure, 1, 'Sent through an exchange to yourself');
  }
  if (own && close && (!cross || (rate?.live ?? false))) {
    // "Own account" on one side, a person's name on the other: that other
    // line may be someone else's money that happens to match.
    return stranger
        ? as(TransferFit.ask, 1, 'Same amount, but one side names someone')
        : as(TransferFit.sure, 1, 'A transfer between your own accounts');
  }
  if (knownRoute &&
      !stranger &&
      close &&
      moveOut &&
      (!cross || (rate?.live ?? false))) {
    return as(TransferFit.sure, 1, 'You confirmed this route before');
  }
  if (cross) {
    final abroad = _outAbroad.hasMatch(dt) || _provider.hasMatch(dt) || moveOut;
    final arrived = _inAbroad.hasMatch(ct) || moveIn;
    if (close && (abroad || arrived)) {
      // One that says it went abroad comes before a plain local transfer.
      final says = _outAbroad.hasMatch(dt) || _provider.hasMatch(dt);
      return as(
        TransferFit.ask,
        says ? 1 : 0,
        'The amounts fit that day’s rate',
      );
    }
    return TransferMatch.none;
  }
  // "A/C XX7719 is credited by INR 64,000" says nothing of where it came
  // from: worth a question only for the very same amount within the day.
  final plainIn =
      fee == null &&
      gap.abs() <= const Duration(hours: 12) + day &&
      RegExp(
        r'\b(?:credited|received|deposited|added)\b',
        caseSensitive: false,
      ).hasMatch(ct);
  if (close && moveOut && (moveIn || plainIn)) {
    return as(
      TransferFit.ask,
      sameName ? 1 : 0,
      fee == null
          ? 'Same amount, close together'
          : 'Almost the same amount, close together',
    );
  }
  return TransferMatch.none;
}

/// The best other side of [line] among [candidates], or null. When two
/// candidates fit equally well and are not interchangeable (another account
/// or another amount), a sure match becomes a question.
({MoveLine line, TransferMatch match})? pickOtherSide(
  MoveLine line,
  Iterable<MoveLine> candidates, {
  MoveRate? Function(String from, String to)? rateFor,
  bool Function(String fromAccount, String toAccount)? knownRoute,
}) {
  final fits = <({MoveLine line, TransferMatch match, Duration gap})>[];
  for (final c in candidates) {
    if (c.id == line.id || c.direction == line.direction) continue;
    final d = line.direction == Direction.debit ? line : c;
    final k = line.direction == Direction.debit ? c : line;
    final m = matchMove(
      d,
      k,
      rate: d.currency == k.currency
          ? null
          : rateFor?.call(d.currency, k.currency),
      knownRoute: knownRoute?.call(d.accountId, k.accountId) ?? false,
    );
    if (m.fit == TransferFit.no) continue;
    fits.add((line: c, match: m, gap: k.at.difference(d.at).abs()));
  }
  if (fits.isEmpty) return null;
  int order(
    ({MoveLine line, TransferMatch match, Duration gap}) a,
    ({MoveLine line, TransferMatch match, Duration gap}) b,
  ) {
    var c = b.match.fit.index.compareTo(a.match.fit.index);
    if (c != 0) return c;
    c = b.match.rank.compareTo(a.match.rank);
    if (c != 0) return c;
    c = (a.match.feeMinor ?? 0).compareTo(b.match.feeMinor ?? 0);
    if (c != 0) return c;
    return a.gap.compareTo(b.gap);
  }

  final sorted = stableSorted(fits, order);
  final best = sorted.first;
  if (best.match.fit == TransferFit.sure && best.match.rank < 3) {
    final rivals = sorted
        .skip(1)
        .where(
          (f) =>
              f.match.fit == TransferFit.sure &&
              f.match.rank == best.match.rank &&
              (f.line.accountId != best.line.accountId ||
                  f.line.amountMinor != best.line.amountMinor),
        );
    if (rivals.isNotEmpty) {
      return (
        line: best.line,
        match: TransferMatch(
          TransferFit.ask,
          rank: best.match.rank,
          reason: 'More than one payment fits',
          feeMinor: best.match.feeMinor,
          rate: best.match.rate,
        ),
      );
    }
  }
  return (line: best.line, match: best.match);
}
