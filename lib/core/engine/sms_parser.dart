/// Template-driven SMS parser used by the per-bank definitions, a generic
/// regex fallback and the registry that picks between them.
///
/// Port of `app/services/parsers/*` (pulse-api). A template is a regex written
/// with placeholders:
///
///   {AMT}  currency + amount          -> groups cur, amt
///   {L4}   masked card/account number -> group  last4
///   {M}    merchant / counterparty    -> group  merchant
///   {DATE} optional date in the text  -> group  date
library;

import 'account_digits.dart';
import 'alert_fields.dart';
import 'boilerplate.dart';
import 'dates.dart';
import 'indian_banks.dart';
import 'institutions.dart';
import 'tabby_parser.dart';
import 'transfer_form.dart';
import 'types.dart';
import 'wallet_parser.dart';

class ParsedTransaction {
  const ParsedTransaction({
    required this.amountMinor,
    required this.currency,
    required this.direction,
    this.merchantRaw,
    this.last4,
    this.postedAt,
    this.institution,
    this.confidence = 0.5,
    this.dateOnly = false,
    this.billedAedMinor,
  });

  final int amountMinor;
  final String currency;
  final Direction direction;
  final String? merchantRaw;
  final String? last4;
  final DateTime? postedAt;
  final String? institution;
  final double confidence;

  /// The source gave its own date but no time of day, so [postedAt] is only
  /// right to the day (a screenshot or receipt of an earlier order).
  final bool dateOnly;

  /// What the bank billed in dirhams for a card payment in another currency,
  /// when the alert says so. [amountMinor] stays the amount at the shop.
  final int? billedAedMinor;

  ParsedTransaction copyWith({
    String? institution,
    bool clearInstitution = false,
    bool clearMerchant = false,
    bool clearLast4 = false,
    double? confidence,
    String? last4,
    int? amountMinor,
    String? currency,
    Direction? direction,
    DateTime? postedAt,
    bool? dateOnly,
    String? merchantRaw,
    int? billedAedMinor,
  }) => ParsedTransaction(
    amountMinor: amountMinor ?? this.amountMinor,
    currency: currency ?? this.currency,
    direction: direction ?? this.direction,
    merchantRaw: clearMerchant ? null : (merchantRaw ?? this.merchantRaw),
    last4: clearLast4 ? null : (last4 ?? this.last4),
    postedAt: postedAt ?? this.postedAt,
    institution: clearInstitution ? null : (institution ?? this.institution),
    confidence: confidence ?? this.confidence,
    dateOnly: dateOnly ?? this.dateOnly,
    billedAedMinor: billedAedMinor ?? this.billedAedMinor,
  );
}

/// One implementation per institution (and one generic fallback).
abstract class MessageParser {
  String get institution;

  /// Cheap check: does this look like it came from this institution?
  bool matches(String? sender, String text);

  /// A transaction, or null when the message is not one (OTP, promo...).
  ParsedTransaction? parse(String text, {DateTime? receivedAt});
}

const _currencies =
    'AED|USD|EUR|GBP|SAR|INR|PKR|QAR|KWD|BHD|OMR|EGP|CHF|JPY|CAD|AUD|SGD|CNY|THB|TRY|LKR|PHP';

final _placeholders = <String, String>{
  '{AMT}':
      '(?<cur>$_currencies|Dhs?\\.?)\\s?(?<amt>\\d[\\d,]*(?:\\.\\d{1,3})?|\\.\\d{1,3})',
  '{L4}': r'(?:(?:x|X|\*|•){1,}\s?)?(?<![\d#])(?<!\d{1,2}[/\-.](?:\d{1,2}|[A-Za-z]{3})[/\-.])(?<last4>\d{4})\b',
  '{M}':
      r"(?<merchant>[A-Za-z0-9&'.\-*/+@ ]{2,60}?)"
      r'(?=\s*(?:\.(?:\s|$)|[,;]|\s(?:on|using|via|with|ref|avl|avail|available|bal|balance|total|date|at|from|'
      r'for|is|was|has|call|if)\b|\s\d{1,2}[/\-]|$))',
  '{DATE}': '(?<date>$dateRe)',
};

final _otp = RegExp(
  r'\b(enter \d{4,8} (?:to|and)|this code|otp|one[- ]?time (?:password|pin|code)|verification code|do not share|never share|cvv)\b',
  caseSensitive: false,
);
final _otpLoose = RegExp(
  r'\b(otp|one[- ]time|verification code)\b',
  caseSensitive: false,
);
final _ws = RegExp(r'\s+');

/// "45.00 AED" -> "AED 45.00", so one set of wordings reads both orders.
final _amountFirst = RegExp(
  '(?<!(?:$_currencies)\\s?)(?<![\\d.,xX*•])(\\d[\\d,]*(?:\\.\\d{1,3})?)\\s?($_currencies)\\b(?!\\s?\\d|\\s(?:amount|equivalent)\\b)',
  caseSensitive: false,
);
final _arDigits = RegExp('[\u0660-\u0669\u06F0-\u06F9]');
final _arDirham = RegExp('درهم(?: إماراتي)?|د\\.\\s?إ\\.?');

/// Arabic-Indic digits to ASCII, "درهم" and "د.إ" to AED, the Arabic comma to
/// a comma: an Arabic alert then reads with the same amount rules.
String normaliseArabicAlert(String t) {
  if (!t.contains(RegExp('[\u0600-\u06FF]'))) return t;
  return t
      .replaceAllMapped(_arDigits, (m) {
        final c = m[0]!.codeUnitAt(0);
        return String.fromCharCode(
          0x30 + (c >= 0x06F0 ? c - 0x06F0 : c - 0x0660),
        );
      })
      .replaceAll('٫', '.')
      .replaceAll('٬', ',')
      .replaceAll(_arDirham, 'AED');
}

String normaliseAmountOrder(String t) => t
    // "€1,000.00".
    .replaceAllMapped(
      RegExp(r'([€£])\s?(?=\d)'),
      (m) => m[1] == '€' ? 'EUR ' : 'GBP ',
    )
    .replaceAllMapped(_amountFirst, (m) => '${m[2]} ${m[1]}');

final _dueReminder = RegExp(
  r'\b(to avoid (?:a |any )?(?:late )?(?:payment )?(?:fees?|charges|interest|penalty)|pay (?:your |the )?(?:[^.]|\.(?=\d)){0,50}?\bby (?:\d|today|tomorrow|the)|minimum (?:payment|amount|due)|(?:total )?amount due|payment (?:of [^.]{0,40})?(?:is )?due|due (?:on|by|date)|is due|overdue|past due|will be (?:charged|debited|deducted|processed|collected)|auto-?pay)\b',
  caseSensitive: false,
);
final _spentWords = RegExp(
  r'\b(purchase|purchased|spent|debited|withdrawn|withdrawal|used for|charged|transaction of|paid to|payment received|(?:(?:has|have) been|was|were|is|are|amount) credited|\bcredited (?:(?:to|in|into|with) (?:your|ur)|for|by|on)\b(?!.{0,8}\b(?:new|all|every))|(?:a/?c|acct?|account|card)\b.{0,24}? credited|(?<!be )(?<!get )debited|payment\b(?:[^.]|\.(?=\d)){0,40}?\breceived|(?:refund|reversal)\b(?:[^.]|\.(?=[\dA-Za-z])){0,120}?\b(?:has been|was|is) credited|received a payment|thank you for (?:the|your) payment|received your payment|having (?:debited|credited)|amount sent|you sent|(?:has been|have been|was|were) transferred|(?:has been|was) (?:successfully )?(?:recovered|collected)|has been paid|we moved|moved from|left your account|(?:incoming|own account) transfer|transfer (?:is|was|has been) (?:complete|completed|successful|successfully|processed|executed))\b',
  caseSensitive: false,
);

/// A card bill reminder ("minimum payment of AED 150 is due on 12 Dec"): it
/// names an amount but nothing was spent, so it is not a transaction. The
/// iPhone Message automation fires on every text containing AED, so these
/// reach the parser far more often than before.
bool isPaymentReminder(String text) =>
    _dueReminder.hasMatch(text) &&
    !_spentWords.hasMatch(text) &&
    !_bookedForm.hasMatch(text);

/// "Debit AED 1,077.15 / Account XXXX2563 / Available Balance AED 8,206.00":
/// a form with what is left afterwards is a movement, whatever it is for.
final _bookedForm = RegExp(
  r'\b(?:debit|credit)(?: amount)?\s*:?\s*(?:AED|INR|Rs\.?|₹|Dhs?\.?)\s?\d[\s\S]{0,160}?\b(?:available|avl\.?|avail\.?|current|new) bal(?:ance)?\b',
  caseSensitive: false,
);

final _noticeWords = RegExp(
  r'\bbeneficiar(?:y|ies)\b[^.]{0,60}?\b(?:added|registered|activated|approved|deleted|removed|modified|updated|is now active)\b|\b(?:added|registered) (?:a |as a |as )?(?:new )?beneficiary\b|\b(?:you can|you may|able to|allowed to)(?: now)? (?:transfer|send|spend|withdraw|pay)\b[^.]{0,30}?\bup ?to\b|(?<!\b(?:available|avail\.?|avl\.?) )\b(?:daily|monthly|transaction|transfer|spending|cash|atm|withdrawal|card|credit|payment|payments) limit\b[^.]{0,90}?\b(?:is|of|set|changed|updated|increased|decreased|reduced|reached|exceeded)\b|'
  r'\b(your (?:e-?)?statement|statement (?:for|is) (?:ready|available|generated)|e-?statement|offer|offers|discount|cashback up to|win\b|apply now|limited time|promo|promotion|congratulations|click (?:here|the link)|t&cs? apply|terms and conditions apply|unsubscribe|(?:exchange|fx) rates?(?!\s*(?::|@|=|of|was|applied|\d))|send money home)\b|\b(?:own|between your|internal) (?:account )?transfer\b|\boverdrawn\b|\blimit (?:has been |was )?(?:increased|decreased|reduced|changed)\b|\b(?:has been|is) blocked\b|\bunbilled\b|\btransfer(?:red)? (?:between|to) your (?:own )?(?:account|card)\b',
  caseSensitive: false,
);

/// Offers that quote a real-looking purchase or credit and still move no
/// money (Muse #268, #270). These are rejected even when they say
/// "purchase", because the purchase they name was already logged (an EMI
/// conversion) or never happened (a prize draw, a conditional cashback, a
/// loan on approval).
final _offerOnly = RegExp(
  // Turn a purchase into instalments: "Convert your AED 2,000 purchase to
  // 0% EMI", "into 12 instalments", "Reply EMI to convert".
  r'\bconvert(?:ed)?\b(?:[^.]|\.(?=\d)){0,110}?\b(?:(?:easy ?)?e\.?m\.?is?|easy (?:monthly )?(?:payment|instal?l?ments?)|instal?l?ments?|monthly (?:plan|payments?|parts))\b'
  // "Split your AED 1,200 purchase into 12 instalments", "Pay your purchase
  // in easy instalments".
  r'|\b(?:split|pay|break)\b(?:[^.]|\.(?=\d)){0,80}?\b(?:in|into) (?:\d+ |easy |equal |monthly |interest-free |0% )*(?:instal?l?ments?|e\.?m\.?is?)\b'
  r'|\b(?:turn|repay|repaid)\b(?:[^.]|\.(?=\d)){0,110}?\b(?:into|in) (?:\d+ |easy |equal |monthly )*(?:instal?l?ments?|e\.?m\.?is?|parts|payments)\b'
  r'|\bpay (?:it|this|them) (?:back|off) in\b|\bsplit your\b[^.]{0,40}? purchase\b|\byou recently (?:spent|purchased|bought|paid)\b'
  r'|\b(?:membership|annual) fee\b(?:[^.!?]|\.(?=\d)){0,60}? will (?:appear|apply|be)\b'
  r'|\b(?:reply|sms|send|text)\s+(?:emi|yes|y)\b'
  r'|\bcan be (?:split|converted|paid) (?:in|into|to)\b'
  // A product on offer: a deposit rate, a plan a purchase qualifies for.
  r'|\b(?:qualif(?:y|ies)|eligible) for\b|\bearn an? (?:expected )?(?:profit|interest)\b|\bopen an? [\w\- ]{0,20}(?:deposit|account)\b'
  // A loan on offer.
  r'|\bpre-?(?:approved|qualified)\b'
  r'|\b(?:invite|refer) (?:a |your )?friends?\b|\byou both get\b|\bsplit any\b|\bspread (?:the|your|it)\b|\bpay (?:only )?0 ?%|\bmove your (?:card )?balances?\b|\bbuy now,? pay\b'
  // Prize draws and raffles.
  r'|\bwin (?:aed|usd|up to|a |an |\d)|\b(?:lucky|grand|monthly|weekly|mega) draw\b|\braffle\b|\bentr(?:y|ies) (?:into|in|to) (?:the |a |our )?draw\b'
  // Money that only arrives if something else happens first.
  // A reward on a condition, said as a request: "Spend AED 500 ... and get
  // AED 50 cashback", "Shop for AED 10,000 ... and AED 1,000 will be
  // credited", "Use your card for AED 750 and receive AED 75". The first
  // amount is the condition, never a spend or a credit (#270 reopened).
  r'|(?:^|[.!:;]\s*|\b(?:and|then)\s+)(?:spend|shop(?: for)?|use your|pay with|transact|make (?:transactions|purchases|payments|a purchase)|buy|purchase)\b(?:[^.]|\.(?=[\dA-Za-z])){0,120}?\b(?:get|earn|receive|enjoy|win|(?:will|would) be (?:credited|added|given|refunded))\b'
  r'|\bget (?:aed|dhs?) ?[\d,.]+ (?:transferred|credited|paid|in(?:to)?)\b|\brepay (?:aed|dhs?|it|over|in)\b|\byou can (?:have|get|receive) (?:up to )?(?:aed|dhs?)\b|\b(?:loan|cash) offer\b|\bcan be (?:credited|transferred|paid) (?:to|into) your\b'
  r'|\boffer (?:is )?valid\b|\bearn (?:up to )?(?:aed|usd|dhs?|\d)'
  // What #297 does not cover (Muse #309 rebase, re-measured 1/36 on main):
  // a greeting before the condition ("Dear customer, spend AED 2,000 ...
  // and AED 500 cashback will be credited") slips past the sentence-start
  // anchor above, and "credited to" then reads as money back. A future
  // credit has not moved money; the statement adds it when it lands. As a
  // footer sentence next to a real alert it is stripped, so the alert
  // still books.
  r'|\bwill be (?:credited|paid|added|refunded|deposited)\b'
  r'|\b(?:get|receive)\b(?:[^.]|\.(?=\d)){0,60}?\bcashback\b'
  r'|\b(?:if|when|once) you (?:spend|use|pay|shop|transact|make|complete|order|top ?up)\b'
  // A wallet welcome credit that only lands after a first action, said in
  // the present tense: "AED 10 credited to your botim wallet on your first
  // transfer", "AED 50 credited ... upon completing your first top-up"
  // (#314 wallet surface). Past-tense credits with no condition still book.
  r'|\b(?:credited|added|loaded|deposited)\b(?:[^.]|\.(?=\d)){0,80}?\b(?:on|for) your first\b'
  r'|\bupon (?:completing|making|your first)\b|\b(?:on|upon|subject to) (?:approval|eligibility)\b|\bpre-?approved\b|\byou are eligible\b'
  r'|\beligible for\b(?:[^.]|\.(?=\d)){0,40}?\b(?:loan|finance|financing|limit|credit|card|offer|cashback)\b',
  caseSensitive: false,
);

/// Not the dot of "Rs. 3,560" or "No. 12".
final _sentenceEnd = RegExp(
  r'(?<=[.!?])(?<!\b(?:Rs|Dhs|No|Mr|Ms|Mrs|Dr|Ref|Acct?)\.)\s+|\s*\n+\s*',
  caseSensitive: false,
);

/// Money that already moved: a spend, or a credit in the past tense
/// ("has been credited"), never "will be credited".
final _completedAlert = RegExp(
  r'\b(?:purchase of|refund of|thank you for using|purchased|spent|debited|withdrawn|withdrawal|used for|charged|transaction of|paid to|left your (?:account|a/c)|payment received|received a payment|(?:has been|was|is) (?:credited|refunded|reversed)|credited (?:to|with))\b',
  caseSensitive: false,
);

/// The text without its footer sentences, or null when nothing but offers
/// is left. A footer sentence is an offer ([_offerOnly]) or an advert or
/// notice line that moves no money. A real alert can carry one ("Purchase of
/// AED 450.00 ... at SHARAF DG. Convert this purchase to 0% EMI: reply
/// EMI."): the alert still books, read without the footer, and the offer
/// never does (Muse on #274 and #286).
/// A plan to pay in parts ("0% Easy Payment Plan", "instalments", "EMI").
final _planWords = RegExp(
  r'\b(?:instal?l?ments?|e\.?m\.?is?|e\.?p\.?p|(?:easy |flexi(?:ble)? |smart |monthly |instalment |installment )?payment plans?|monthly plans?|pay later|buy now,? pay later|flexi ?pay|smart ?pay)\b',
  caseSensitive: false,
);

/// What an advert for such a plan says: no interest, or a step to take.
final _planCue = RegExp(
  r'(?:\b0 ?%|\bzero[- ](?:interest|%|cost|fees?)|\binterest[- ]free|\bno (?:interest|cost|extra|processing|fees?)|\blow(?:est)? (?:interest|rates?)|\b(?:enjoy|avail|convert|split|apply|opt|call|reply|sms|click|tap|visit|log ?in|eligible|offer|now|today|available)\b)',
  caseSensitive: false,
);

/// A plan's own payment that already went out ("Your EMI of AED 200 has
/// been debited"): money moved, so it is not an advert.
final _planPaid = RegExp(
  r'\b(?:has been|was|is) (?:successfully )?(?:debited|deducted|charged|collected|recovered|paid|received)\b',
  caseSensitive: false,
);

/// An offer in any wording: the fixed phrases, or a plan to pay in parts
/// with an advert's words and no money moved.
bool _isOffer(String s) =>
    _offerOnly.hasMatch(s) ||
    (_planWords.hasMatch(s) && _planCue.hasMatch(s) && !_planPaid.hasMatch(s));

/// A line banks put under a real alert: a warning, a tip, an invitation.
final _footerLine = RegExp(
  r'^\s*(?:(?:never|please never|please do not|pls do not|do not|don.?t|kindly do not) (?:ever )?(?:share|disclose|reveal)|[a-z ]{2,24} will never|protect your|stay (?:safe|alert)|be alert|beware|we(?:[\x27’]ll| will)? never|please (?:keep|call|contact|report)|[a-z]{2,10} offers |transfer your|did you know|tip\s*:|you (?:can|could|may) (?:also )?(?:set up|now|view|track|manage|earn|convert|get|pay)|(?:win|enjoy|earn|convert|invite|refer|download|set up|shop|spend|use|get|save|try|explore|discover|upgrade) )',
  caseSensitive: false,
);

final _anyDate = RegExp(
  '\\b$dateRe|\\b(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]* \\d{1,2}\\b',
  caseSensitive: false,
);
final _undoes = RegExp(
  r'\b(?:declined|failed|unsuccessful|revers\w+|refund\w*|rejected|cancell?ed|hold|review|insufficient|not (?:been )?(?:completed|processed|approved|debited|charged)|pending|confirm|approve|authori[sz]e|reply|will be \w+|on that date)\b',
  caseSensitive: false,
);

/// [text] without its last lines when they are only a footer and what is
/// left still says, by itself, that money moved. Anything that could be
/// handing out a code keeps every word.
String withoutFooter(String text) {
  final parts = text
      .replaceAllMapped(_offerStart, (m) => '${m[1]}. ')
      .replaceAllMapped(_warningStart, (m) => '${m[1]}. ')
      .split(_sentenceEnd)
      .where((s) => s.trim().isNotEmpty)
      .toList();
  var end = parts.length;
  // A tip can run on for a sentence or two after it opens.
  for (var i = parts.length - 1; i > 0 && i >= parts.length - 3; i--) {
    if (_footerLine.hasMatch(parts[i])) end = i;
  }
  // Advice of any other kind, once what stands before it is a whole alert:
  // an amount, an account and a movement. A line that undoes the movement
  // is never advice.
  if (end == parts.length) {
    for (var i = parts.length - 1; i > 0 && i >= parts.length - 2; i--) {
      final s = parts[i];
      if (!_notYet.hasMatch(s) && !_otpLoose.hasMatch(s)) break;
      if (_undoes.hasMatch(s) ||
          _alertField.hasMatch(s) ||
          _anyDate.hasMatch(s)) {
        break;
      }
      if (_genLast4.hasMatch(parts.take(i).join(' '))) end = i;
    }
  }
  if (end == parts.length) return text;
  final kept = parts.take(end).join(' ').trim();
  if (!_genAmount.hasMatch(normaliseAmountOrder(kept)) ||
      _handsCode.hasMatch(kept) ||
      _loneNumber.hasMatch(kept) ||
      _isOffer(kept) ||
      (!_moved.hasMatch(kept) && _alertField.allMatches(kept).length < 3) ||
      !saysMoneyMoved(kept)) {
    return text;
  }
  return kept;
}

final _warningStart = RegExp(
  r'([\w)])\s+(?=(?:(?:[A-Z][A-Za-z]* ){1,3}will never|If (?:this wasn|you did|this was not)|Please (?:do not|never|keep|call|contact|report)|Beware of|Beware|We never|We.ll never|Never|Do not|Did you know)\b)',
);

/// A verb of a movement, not only a word about one.
final _moved = RegExp(
  r'\b(?:debited|credited|deducted|withdrawn|withdrawal|spent|purchase|charged|refund(?:ed)?|revers(?:ed|al)|received|deposit(?:ed)?|was used|been used|you used|used for|used at|sent|paid|transferred|remitted|landed|arrived|collected|cleared|executed|(?:transfer|payment|remittance)(?: request)?(?: is| was| has been)? (?:completed?|successful|done|confirmed))\b',
  caseSensitive: false,
);

/// A movement said whole: who did what, in the past.
final _cameToYou = RegExp(
  r'\b(?:has been|have been|was|were) (?:successfully )?(?:paid|recovered|collected|sent|transferred|settled|posted|received|cleared|executed|debited|credited|charged|deducted|withdrawn)\b'
  r'|\b(?:we|you)(?:[\x27’]ve| have)? (?:successfully )?(?:received|recharged|sent|paid|spent|withdrew|withdrawn|credited|debited|collected|charged|refunded|deducted)\b'
  r'|\b(?:has |just )+(?:landed|arrived|came in)\b',
  caseSensitive: false,
);

/// An offer that follows the alert's last field with no full stop between.
final _offerStart = RegExp(
  r'([\w)])\s+(?=(?:With [A-Z]\w+,? you can |(?:Convert|Enjoy|Win|Earn|Split|Turn|Get|Redeem|Refer|Transfer your|Upgrade)\s(?:[a-z]|\d+ ?[%x]|AED)|(?:Shop|Pay|Spend|Save) (?:your|any|\d)|[A-Z]{2,10} offers |You (?:can|could|may) (?:earn|convert|get|also|now|view|pay)))',
);

String? withoutOfferSentences(String text) {
  final parts = text
      .replaceAllMapped(_offerStart, (m) => '${m[1]}. ')
      .split(_sentenceEnd)
      .where((s) => s.trim().isNotEmpty);
  bool footer(String s) =>
      _isOffer(s) || (_noticeWords.hasMatch(s) && !_completedAlert.hasMatch(s));
  // What opens with an offer is one, whatever purchase it then quotes ("Pay in
  // easy EMIs. You spent INR 1,560.00 at ...").
  if (parts.isNotEmpty && _isOffer(parts.first)) return null;
  if (!parts.any(footer)) return text;
  final kept = parts.where((s) => !footer(s)).join(' ').trim();
  if (kept.isNotEmpty &&
      (_completedAlert.hasMatch(kept) ||
          (_genAmount.hasMatch(kept) &&
              (_cameToYou.hasMatch(kept) || _moved.hasMatch(kept)) &&
              saysMoneyMoved(kept)))) {
    return kept;
  }
  return _isOffer(text) ? null : text;
}

/// Adverts, statement notices and transfers between the person's own
/// accounts name an amount but are not spending, so they are never logged.
/// Anything that also says money was spent still goes through. An offer
/// that only quotes a purchase or a future credit ([_offerOnly]) never does;
/// offer sentences next to a real alert are left out first.
bool isNonTransactionNotice(String text) {
  final t = withoutOfferSentences(text);
  return t == null ||
      (_noticeWords.hasMatch(t) && !_spentWords.hasMatch(t)) ||
      _ownTransfer.hasMatch(t) ||
      _toOwnPot.hasMatch(t) ||
      (_aDispute.hasMatch(t) && !_cameBack.hasMatch(t));
}

/// A case the person opened about an old payment.
final _aDispute = RegExp(
  r'\b(?:your|the) (?:dispute|complaint|claim)\b(?:[^.]|\.(?=\d)){0,80}?\b(?:registered|received|about|for|under)\b|\b(?:received|reviewing|registered) (?:your|the|a) (?:dispute|complaint|claim)\b|\bdispute (?:registered|received|raised)\b',
  caseSensitive: false,
);

/// "You moved AED 2,000.00 from your Wio Personal account to your Saving
/// Space": a pot inside the same account, with no other account to pair with.
final _toOwnPot = RegExp(
  r'\bmoved\b[^!?]{0,120}?\b(?:to|into) your (?:[a-z]+ )?(?:saving(?:s)? )?(?:space|pot|goal|vault)\b',
  caseSensitive: false,
);

/// Alerts about money that never moved: a declined or failed payment, a
/// transfer or standing order set up for later, a cancelled request, a
/// bounced cheque. Each names an amount, none is a transaction. A failed
/// payment whose money came back ("Your unsuccessful transaction of AED 210
/// has been credited") is a credit and still books.
final _noMoneyMoved = RegExp(
  r'\b(?:request submitted|(?:in|under) process\b|(?:was|were) never (?:debited|charged)|declined|refused|not approved|could not be approved|(?:was|were|been|we) blocked|(?:is|are) (?:set|due to go out|planned) (?:for|on)|(?:instruction|payment|transfer)(?:[^.]|\.(?=\d)){0,140}? has been (?:saved|set up)|(?:pending|awaiting)(?: your)? (?:approval|authori[sz]ation|confirmation)|no funds (?:will|have) moved?|(?:is|are) being (?:reviewed|verified|checked)|under review|once it has been completed|collect request|until you approve|failed|unsuccessful|(?:unable to|couldn.?t|could not) (?:make|process|complete|send)|payment (?:request|link)\b(?:[^.]|\.(?=\d)){0,60}? (?:was|has been|is) (?:opened|viewed|sent|created|shared|ready)|when they pay|(?:increase|raise|reduce|change|set)\b[^.]{0,40}?\blimit\b|will (?:charge|debit|renew|bill)\b|renew(?:s|ing) soon|(?:you have|you(?:\x27|’)ve) (?:scheduled|set up)|to be made on|(?:instruction|order|mandate)\b[^.]{0,60}? (?:has been|was|is) (?:created|registered|amended|activated)|first payment\s*:|future (?:payment|transfer)|no money has left|not enough money|rejected|no (?:amount|charge|money)(?: has been| was| is)? (?:debited|charged|deducted|taken|made)|(?:was|has been|have been|is|were) not (?:debited|charged|deducted|processed|completed)|not (?:been )?(?:debited|charged|deducted)|could not be (?:processed|completed)|not (?:been )?(?:processed|completed)|insufficient (?:funds|balance)|(?:has been |is |was |been )?scheduled (?:for|on)|will cost|will be (?:executed|debited|deducted|processed|transferred|credited|charged|paid|sent)|(?:has been |was )?cancell?ed|(?:cheque|check)s?\b(?:[^.]|\.(?=\s?\d)){0,110}?(?:has been |was |been )?(?:returned|bounced|dishono?u?red|unpaid)|returned unpaid|(?:have|has) not (?:yet )?(?:been )?received|needs? (?:both|all) signator(?:y|ies))\b',
  caseSensitive: false,
);
final _cameBack = RegExp(
  r'\b(?:has been|was|is|been) (?:credited|refunded|reversed)\b|\bcredited (?:to|back|in)\b|\bwe(?: have|[\x27’]ve) (?:credited|refunded)\b|\b(?:was|has been) returned to your (?:account|a/c)\b|\breversal amount\b|\bre-?credited to your\b',
  caseSensitive: false,
);

/// True when the alert names an amount but no money moved.
/// Read sentence by sentence: a real alert with a line about later
/// ("Cashback will be credited next month") still books.
final _futureReflect = RegExp(
  r'\b(?:funds|amount|money|it) will (?:reflect|be reflected|appear|be credited)\b|\bwill reflect in\b',
  caseSensitive: false,
);

final _stillOpen = RegExp(
  r'\bstatus\s*[:\-]\s*(?:in process|under process|processing|pending|submitted|initiated|awaiting)\b',
  caseSensitive: false,
);

bool isNoMoneyMoved(String text) {
  // A reversal whose funds "will reflect in 3-5 days" has not landed yet:
  // booking the credit now invents money if the purchase never booked.
  // The statement adds it when it lands (thread C held-out).
  if (_futureReflect.hasMatch(text) &&
      RegExp(r'\brevers(?:ed|al)\b', caseSensitive: false).hasMatch(text)) {
    return true;
  }
  // "Status: In process", whatever the rest says will happen then.
  if (_stillOpen.hasMatch(text)) return true;
  if (!_noMoneyMoved.hasMatch(text) || _cameBack.hasMatch(text)) return false;
  final parts = text.split(_sentenceEnd);
  return !parts.any(
    (p) => !_noMoneyMoved.hasMatch(p) && _completedAlert.hasMatch(p),
  );
}

/// Money coming back or coming in, whatever template read the message: a
/// refund, a reversal, a card bill payment that the card received, salary,
/// an inward transfer. Turns a template's debit into a credit.
final _creditOverride = RegExp(
  // A payment that a card received: "payment of AED 750 to your card",
  // "posted to your card". Never when it says it came out of an account.
  r'^(?!.*\b(?:from (?:your )?(?:[\w ]{0,20}?)(?:a/c|acc(?:ount)?|acct)\b|debited|deducted|fees?|charged|charges|interest))(?=.*?\bpayment\b(?:[^.]|\.(?=\d)){0,60}?\b(?:to|towards|posted to|applied to|for|on) your\b[^.]{0,30}?\bcard\b|.*?\b(?:card )?payment received\b)'
  r'|\brefund(?:ed)?\b(?![^.]{0,30}\bpolicy\b)|\breversal\b|\breversed\b|\bsalary\b(?![^.]{0,20}\b(?:transfer(?:red)? to|paid to|sent)\b)|\binward\b(?!\s+(?:clearing|cheque|chq))|\b(?:we have |we )?received your payment\b|\b(?:confirm|acknowledge)\w* (?:with thanks )?(?:the )?receipt of (?:your )?payment\b|\bpayment\b(?:[^.]|\.(?=\d)){0,60}?\b(?:has been|was|is) (?:received|credited)\b|\b(?:transfer|remittance) received\b|\bcr\.? transaction\b|\bincoming transfer\b|\bpaid into\b|\bhas sent you\b|\bsent you\b|\b(?:returned|refunded) by\b|\bcredited back\b|\btransfer returned\b|\b(?:we(?:\x27ve|’ve| have)?|has been|have been) (?:got|received|posted)\b(?:[^.]|\.(?=\d)){0,60}?\b(?:to|for|towards|on) your\b(?:[^.]|\.(?=\d)){0,40}?\bcard\b|\bwe(?:\x27ve|’ve| have)? (?:got|received) your [a-z ]{0,20}payment\b|\bconfirm receipt of\b|\bcard\b(?:[^.]|\.(?=\d)){0,30}?\bpayment\b(?:[^.]|\.(?=\d)){0,30}?\breceived\b|\bwe received\b(?:[^.]|\.(?=\d)){0,40}?\bcard\b|\bhas been paid to your [a-z ]{0,20}card\b(?![^.]*\bfrom\b)|\bcredit card payment\b(?![\s\S]*\b(?:from|debited|deducted)\b)[\s\S]{0,90}?\breceived\b|\bunsuccessful transaction\b(?:[^.]|\.(?=\d)){0,60}\bcredited\b',
  caseSensitive: false,
);

/// "AED 2,000 has been transferred from your account ending 5678 to your
/// account ending 9012": money moved between the person's own accounts.
final _ownTransfer = RegExp(
  r'\btransferred from your [^.]{0,40}?\bto your (?:own |other |another )?(?:account|card)\b',
  caseSensitive: false,
);

/// Without the bank's standing lines, unless what is left could be handing out
/// a code: then every word counts.
String _plain(String text) {
  final t = withoutBoilerplate(text);
  if (identical(t, text) ||
      _handsCode.hasMatch(t) ||
      _loneNumber.hasMatch(t) ||
      !_genAmount.hasMatch(normaliseAmountOrder(t))) {
    return text;
  }
  return t;
}

/// True for one-time-password style messages. These are never parsed, stored
/// or queued anywhere.
bool isOtpMessage(String text) {
  // OTP Bank is a bank in Hungary.
  text = _plain(text).replaceAll(_otpTheBank, 'the bank');
  bool otp(String t) => _otp.hasMatch(t) || _otpLoose.hasMatch(t);
  if (!otp(text)) return false;
  // "A/c credited for Rs 27,500. Never share OTP/PIN/CVV": a warning under a
  // real alert, with no code in it. Anything that hands out or asks for a
  // code stays a code.
  final rest = text.replaceAll(_shareWarning, ' ');
  final whole =
      _moved.hasMatch(rest) &&
      _genAmount.hasMatch(rest) &&
      _genLast4.hasMatch(rest);
  if (!whole && !_accountMoved.hasMatch(text) || _handsCode.hasMatch(rest)) {
    return true;
  }
  // Any short number standing alone could be the code itself.
  if (_loneNumber.hasMatch(text)) return true;
  return rest == text || otp(rest);
}

final _otpTheBank = RegExp(
  r'\bOTP BANK(?= (?:NYRT|PLC|RT)\b|,)',
  caseSensitive: false,
);

final _shareWarning = RegExp(
  r'\b(?:never|do not|don.?t|pls do not|please do not)\s+(?:ever\s+)?(?:share|disclose|reveal)\b[^.\n]{0,80}'
  r'|\b(?:we|our staff|[a-z]{2,10} bank|the bank)(?: will)? never ask\b[^.\n]{0,80}',
  caseSensitive: false,
);

/// Four to eight digits that are no amount, date, account, year or bank
/// reference: nothing here says what they are.
final _loneNumber = RegExp(
  r'(?:^|(?<!\b(?:no|ref))[.!?]\s+|\n\s*)\d{4,8}\b(?![,.]\d)|(?<![\w*•#:.,/\-])(?<!\b(?:ending|ending with|ending in|no|no\.|number|account|a/c|card) )\d{4,8} (?:to|is|for|as)\b',
  caseSensitive: false,
);
final _accountMoved = RegExp(
  r'\b(?:a\s?/\s?c|acct?|account|card)\b[^\n]{0,40}?\b(?:credited|debited|charged)\b|\b(?:credited|debited|withdrawal|withdrawn|deposited|spent|charged|purchase of)\b[^\n]{0,60}?\b(?:a\s?/\s?c|acct?|account|card|atm)\b|\btransfer\b[^.\n]{0,40}?\b(?:is|was|has been) (?:successful|completed?|processed)\b|\b(?:transaction|purchase|payment) amount\b[^\n]{0,40}?\bcard\b[^\n]{0,30}?\d{4}\b',
  caseSensitive: false,
);
final _handsCode = RegExp(
  r'\b(?:use|enter|code|password|approve|(?<!\bwe )confirm|verify|verification|valid (?:for|till|until)|authori[sz]e|expires?)\b|\b(?:otp|pin) (?:is|for|to)\b|\bis (?:your|the) (?:otp|pin)\b',
  caseSensitive: false,
);

class Template {
  const Template(this.pattern, this.direction);
  final RegExp pattern;

  /// Null means infer from keywords in the match.
  final Direction? direction;
}

/// Builds a [Template] from placeholder syntax.
Template tpl(String template, [Direction? direction = Direction.debit]) {
  var expanded = template;
  _placeholders.forEach((k, v) => expanded = expanded.replaceAll(k, v));
  return Template(RegExp(expanded, caseSensitive: false), direction);
}

const _cr = Direction.credit;

/// The value of a "Merchant:" or "At:" label, up to the next label.
const _labelMerchant =
    r"(?<merchant>[^:]{2,60}?)(?=\s+(?:amount|date|time|card(?: ending| no\.?| number)?|avail(?:able)?(?: bal(?:ance)?| limit| credit limit)?|bal(?:ance)?|limit|ref(?:erence)?(?: no\.?| number)?|location|merchant|at|atm|txn|transaction(?: type| id)?|type|status)\b\.?:|\s*$)";

/// Merchant name in an Arabic alert: Arabic or Latin letters, up to "في"
/// (on), "بتاريخ" (dated), a full stop, a comma or a date.
const _arMerchant =
    r"(?<merchant>[\u0600-\u06FFA-Za-z0-9&'.\- ]{2,60}?)"
    r'(?=\s*(?:في\s|بتاريخ|\.(?:\s|$)|[,،;]|\s\d|$))';

/// Wordings shared by most UAE banks; bank templates come first.
final List<Template> commonTemplates = [
  // Refunds name the shop: "Refund of AED 120.00 from AMAZON has been
  // credited", "AED 82.00 refunded to your card ending 0309 by Noon",
  // "Refund from CAREEM of AED 75.00". The card, when named, may come
  // anywhere after.
  tpl(
    r'refund(?:ed)? (?:of |for )?{AMT} (?:from|by) {M}(?=(?:(?:[^.]|\.(?=\d)){0,80}?(?:card|a/c|acct|account)[^.]{0,20}?{L4})?)',
    _cr,
  ),
  tpl(
    r'{AMT} (?:has been |was |is )?refund(?:ed)?(?: to (?:your )?(?:[^.]{0,30}?(?:card|a/c|acct|account)[^.]{0,20}?{L4}|[^.]{0,40}?))? (?:from|by) {M}',
    _cr,
  ),
  tpl(
    r'refund (?:from|by) {M} (?:of|for) {AMT}(?=(?:(?:[^.]|\.(?=\d)){0,80}?(?:card|a/c|acct|account)[^.]{0,20}?{L4})?)',
    _cr,
  ),
  tpl(r'refund:? {AMT} (?:from|by) {M}(?= credited| has| was| to)', _cr),
  // Labelled blocks, one field a line ("Card Ending: 1234 / At: NOON.COM /
  // Amount: AED 210.00"; Emirates Islamic, FAB). Lines arrive joined.
  tpl(
    r'(?:purchase|transaction|payment)\b.{0,30}?card(?: ending| no\.?| number)?: ?{L4} (?:at|merchant|location): ?{M}(?:[,;][^:]{0,30}?)? amount: ?{AMT}',
  ),
  tpl(
    r'(?:purchase|transaction|payment)\b.{0,30}?card(?: ending| no\.?| number)?: ?{L4} amount: ?{AMT} (?:at|merchant|location): ?{M}',
  ),
  // Comma-separated block ("Debit Card Purchase / Debit, Account XXXX5678,
  // Card XXXX1234, AED 99.99, AMAZON AE DUBAI AE, 12/03/26 11:20"; FAB).
  tpl(
    r'(?:debit |credit )?card purchase\b[^:]{0,60}?\bcard {L4}, ?{AMT}, ?{M}',
  ),
  // One field a line with no labels ("Credit Card Purchase / Card No
  // XXXX1234 / AED 942.15 / SPINNEYS JUMEIRAH AE / 02/11/26 15:36"; FAB),
  // with or without an account line before the card, and with or without
  // commas. The card's digits are the ones after "Card", never the
  // account's.
  tpl(
    r'(?:debit |credit )?card purchase\b,?(?: (?:debit|credit),?)?'
    r'(?: (?:a/?c|acc(?:oun)?t)\.?(?: no\.?| number)?:? ?[x*•]*\d{3,4},?)?'
    r' card(?: no\.?| number| ending)?:? ?{L4},? {AMT},? {M}',
  ),
  // An account and its card, then amount and shop ("Debit / Account
  // XXXX7701 / Card XXXX0925 / AED 132.00 / ADNOC / 06/10/26"; FAB).
  tpl(
    r'^debit,? (?:a/?c|acc(?:oun)?t)\.?(?: no\.?)?:? ?{L4},? card(?: no\.?)?:? ?[x*•]*\d{4},? {AMT},? {M}',
  ),
  // Labelled lines in any order ("ATM Cash Withdrawal / Card: XXXX7179 /
  // Location: ENBD ATM / Amount: AED 500.00"; Emirates Islamic and others).
  // Needs an amount label, a card label and a spending word, and no refund
  // or credit wording.
  Template(
    RegExp(
      r'^(?=.*?\b(?:purchase|transaction|payment|withdrawal|withdrawn|debit(?:ed)?|spent)\b)'
      r'(?!.*?\b(?:refund(?:ed)?|reversal|reversed|credited|received|cashback)\b)'
      '(?=.*?\\bamount:? ?${_placeholders['{AMT}']})'
      '(?=.*?\\bcard(?: ending(?: with| in)?| no\\.?| number| last 4(?: digits)?)?: ?${_placeholders['{L4}']})'
      '(?=(?:.*?\\b(?:at|merchant|location|atm|terminal|where|description): ?$_labelMerchant)?)',
      caseSensitive: false,
    ),
    Direction.debit,
  ),
  // Arabic purchase alerts ("تمت عملية شراء بمبلغ AED 45.00 باستخدام البطاقة
  // المنتهية بـ 1234 لدى كارفور"). Arabic digits and درهم are turned into
  // ASCII and AED first (normaliseArabicAlert).
  tpl(
    '(?:عملية )?شراء[^\\d]{0,40}?{AMT}[^\\d]{0,60}?(?:المنتهية|المنتهي|رقم)[^\\d]{0,12}{L4}\\s*(?:لدى|عند|في|من)\\s+$_arMerchant',
  ),
  // "تم خصم مبلغ AED 250.00 من بطاقتك المنتهية بـ 1234 لدى لولو" (a debit
  // said as a deduction, no "purchase" word; thread C held-out).
  tpl(
    '(?:تم )?خصم (?:مبلغ )?{AMT}[^\\d]{0,60}?(?:المنتهية|المنتهي|رقم)[^\\d]{0,12}{L4}\\s*(?:لدى|عند|في|من)\\s+$_arMerchant',
  ),
  // "تم إيداع مبلغ AED 5,000.00 في حسابك المنتهي بـ 5678" (a deposit).
  tpl(
    '(?:تم )?(?:إيداع|ايداع|إضافة|اضافة) (?:مبلغ )?{AMT}[^\\d]{0,60}?(?:المنتهية|المنتهي|رقم)[^\\d]{0,12}{L4}',
    _cr,
  ),
  // A fee names its own amount first and the VAT slice second ("Late
  // payment fee of AED 230.00 plus VAT AED 11.50 charged to card ending
  // 1234"): read the fee, never the VAT part (thread C held-out).
  tpl(
    r'(?<!\bplus (?:a|an|the|our) (?:[a-z]+ )?)(?<!\bplus )(?:late payment |annual |monthly |card |service |processing |foreign transaction )?fee of {AMT}(?:[^.]{0,60}?(?:card|account|a/c)[^.]{0,20}?{L4})?',
  ),
  // "Your debit card XXX1234 linked to acc. XXX5678 was used for AED25.00 on
  // Mar 12 2026 09:30 at SPINNEYS,AE" (ADCB).
  tpl(
    r'(?:credit |debit )?card {L4} linked to (?:acc|a/c|account)\.? ?[x*]*\d{4} was used for {AMT}[^.]{0,40}? at {M}',
  ),
  tpl(
    r'purchase of {AMT} (?:with|on|using) (?:your )?(?:[\w ]{0,25}?)(?:credit |debit |cr\. ?|dr\. ?)?card[^.]{0,12}?{L4}[, ]+at {M}',
  ),
  tpl(
    r'(?:credit |debit |cr\. ?|dr\. ?)?card[^.]{0,20}?{L4} (?:was|has been) (?:used|charged|debited)(?: for| with)? {AMT}(?: at {M})?',
  ),
  tpl(
    r'{AMT} (?:has been |was )?(?:spent|charged|debited|used)(?: on| using| with| from)? (?:your )?[\w ]{0,25}?card[^.]{0,12}?{L4}(?:[, ]+at {M})?',
  ),
  tpl(
    r'(?:spent|purchase of|paid|payment of) {AMT} at {M}(?: on| using| with)?(?: your)? [\w ]{0,20}?card[^.]{0,12}?{L4}',
  ),
  // "Thank you for using your ADCB Debit Card ending with 1234 for AED 25.00
  // at SPINNEYS on ..." (ADCB, Mashreq, RAKBANK, CBD house style).
  tpl(
    r'(?:thank you for )?using (?:your )?[\w ]{0,30}?card[^.]{0,20}?{L4},? (?:has been used )?for {AMT}(?: at {M})?',
  ),
  tpl(
    r'your [\w ]{0,30}?card[^.]{0,20}?{L4} (?:has been|was) used for {AMT}(?: at {M})?',
  ),
  tpl(
    r'{AMT} (?:has been )?(?:deducted|withdrawn) from your account as (?:pos|atm) transaction',
  ),
  tpl(
    r'{AMT} (?:has been )?debited from your (?:credit|charge)[/ \w]{0,12}card for (?:cash advance|[\w ]{0,20}?) ?(?:at {M})?',
  ),
  tpl(
    r'{AMT} (?:has been |was )?(?:transferred|sent) from your (?:a/c|acct|account)[^.]{0,12}?{L4}(?: to {M})?',
  ),
  tpl(
    r'refund of {AMT} to (?:your )?(?:credit |debit )?card[^.]{0,12}?{L4}(?: from {M})?',
    _cr,
  ),
  tpl(r'{AMT} spent at {M} with (?:your )?[\w ]{0,20}?card[^.]{0,6}?{L4}'),
  tpl(r'you paid {AMT} to {M} with (?:your )?[\w ]{0,20}?card[^.]{0,12}?{L4}'),
  // "Cash withdrawal of AED 500 at ENBD ATM using your Wio Personal card
  // ending with 0309." The ATM is where the cash came from.
  tpl(
    r'(?:atm )?cash withdrawal of {AMT} at {M} using (?:your )?[\w ]{0,30}?card[^.]{0,20}?{L4}',
  ),
  tpl(
    r'(?:atm )?(?:cash )?withdrawal of {AMT}[^.]{0,70}?{L4}(?:[^.]{0,20}? at {M})?',
  ),
  tpl(
    r'(?:a/c|acct|account)[^.]{0,12}?{L4} (?:has been |was )?debited (?:with|by|for)? ?{AMT}(?: (?:for|to|at) {M})?',
  ),
  tpl(
    r'{AMT} (?:has been |was )?credited to (?:your )?(?:a/c|acct|account|card)[^.]{0,12}?{L4}(?:[^.]{0,20}? (?:from|by) {M})?',
    _cr,
  ),
  tpl(
    r'(?:a/c|acct|account)[^.]{0,12}?{L4} (?:has been |was )?credited (?:with|by)? ?{AMT}(?: (?:from|by) {M})?',
    _cr,
  ),
  // "Amount of AED 33.75 from NOON has been credited to your card ending
  // 6614" (an Emirates NBD refund email).
  tpl(
    r'amount of {AMT} from {M} has been credited to your (?:credit |debit )?card[^.]{0,12}?{L4}',
    _cr,
  ),
  // "A credit of AED 1,250.00 at NOON DUBAI has been posted to your Emirates
  // NBD noon Credit Card ending 1234": a shop giving money back (#221).
  tpl(
    r'(?:a )?credit of {AMT} (?:at|from|by) {M} (?:has been |was |is )?(?:posted|credited|applied|added) to your [\w ]{0,30}?card[^.]{0,12}?{L4}',
    _cr,
  ),
  // "A cashback amount of 4.89 AED was credited to your credit card ending
  // with 3390" (Al Hilal): a reward, money in.
  tpl(
    r'cashback (?:amount )?of {AMT} (?:was |has been )?credited to your [\w ]{0,20}?card[^.]{0,20}?{L4}',
    _cr,
  ),
  tpl(r'(?:salary|refund) (?:of )?{AMT}[^.]{0,40}?{L4}', _cr),
  tpl(
    r'payment of {AMT} (?:has been )?(?:received|credited)[^.]{0,40}?{L4}',
    _cr,
  ),
];

final _creditWords = RegExp(
  r'credit|refund|deposit|salary|received',
  caseSensitive: false,
);

String? _group(RegExpMatch m, String name) =>
    m.groupNames.contains(name) ? m.namedGroup(name) : null;

/// Concrete parser for one institution, driven by templates.
class SmsParser implements MessageParser {
  SmsParser(
    this.institution,
    List<Template> templates, {
    List<String> nameHints = const [],
  }) : _own = templates,
       _senders = {
         for (final s in institutions.get(institution)?.smsSenders ?? const [])
           normName(s),
       },
       _hints = [
         for (final h in nameHints)
           RegExp(
             '(?<![A-Za-z0-9])${RegExp.escape(h)}(?![A-Za-z0-9])',
             caseSensitive: false,
           ),
       ];

  @override
  final String institution;
  final List<Template> _own;

  /// Wording delivered by the backend (`parser_rules` pack). Tried first.
  List<Template> _remote = const [];

  /// Replaces the downloaded wordings (empty clears them).
  void setRemoteTemplates(List<Template> t) => _remote = List.unmodifiable(t);

  List<Template> get _templates => [..._remote, ..._own, ...commonTemplates];
  final Set<String> _senders;
  final List<RegExp> _hints;

  @override
  bool matches(String? sender, String text) {
    if (sender != null && _senders.contains(normName(sender))) return true;
    return _hints.any((h) => h.hasMatch(text));
  }

  @override
  ParsedTransaction? parse(String text, {DateTime? receivedAt}) {
    final t = text.replaceAll(_ws, ' ').trim();
    if (t.isEmpty || _otp.hasMatch(t)) return null;
    for (final template in _templates) {
      final m = template.pattern.firstMatch(t);
      if (m == null) continue;
      final direction = _creditOverride.hasMatch(t)
          ? Direction.credit
          : template.direction ??
                (_creditWords.hasMatch(m[0]!)
                    ? Direction.credit
                    : Direction.debit);
      final cur = _group(m, 'cur')!.toUpperCase();
      final currency = cur.startsWith('DH') ? 'AED' : cur;
      final amountMinor = parseMinorUnits(_group(m, 'amt')!);
      if (amountMinor == null || amountMinor <= 0) continue;
      var postedAt = receivedAt;
      var dateOnly = false;
      final dateS = _group(m, 'date') ?? _findDate(t);
      if (dateS != null) {
        final d = parseDate(dateS);
        if (d != null) {
          postedAt = atDate(d, receivedAt);
          dateOnly = true;
        }
      }
      final merchant = (_group(m, 'merchant') ?? '').trim();
      final cleaned = _stripChars(merchant, ' .-,');
      return ParsedTransaction(
        amountMinor: amountMinor,
        currency: currency,
        direction: direction,
        merchantRaw: cleaned.isEmpty ? null : cleaned,
        last4: _group(m, 'last4'),
        postedAt: postedAt,
        institution: institution,
        confidence: 0.85,
        dateOnly: dateOnly,
      );
    }
    return null;
  }

  static final _onDate = RegExp('\\bon\\s+($dateRe)', caseSensitive: false);
  static String? _findDate(String text) {
    final all = _onDate.allMatches(text).toList();
    if (all.length > 1) {
      // "the fee charged on 05/12 was reversed on 11/12": the day of what
      // happened, not of what it was about.
      final done = _undoing.firstMatch(text);
      final after = done == null
          ? null
          : all.where((m) => m.start > done.end).firstOrNull;
      if (after != null) return after.group(1);
    }
    return all.firstOrNull?.group(1);
  }

  static final _undoing = RegExp(
    r'\b(?:was|has been|have been|is) (?:credited(?: back)?|reversed|refunded|returned)\b',
    caseSensitive: false,
  );
}

String _stripChars(String s, String chars) {
  var a = 0, b = s.length;
  while (a < b && chars.contains(s[a])) {
    a++;
  }
  while (b > a && chars.contains(s[b - 1])) {
    b--;
  }
  return s.substring(a, b);
}

// ---------------------------------------------------------------------------
// Fallback: bank-agnostic templates, then loose keyword heuristics.
// ---------------------------------------------------------------------------

final _genAmount = RegExp(
  '(?<cur>$_currencies|Dhs?\\.?)\\s?(?<amt>\\d[\\d,]*(?:\\.\\d{1,2})?)',
  caseSensitive: false,
);

/// What an amount is when it is not the transaction: a balance, a limit,
/// a due figure, a condition ("on spends above AED 100").
final _notTheAmount = RegExp(
  r'(?:\b(?:bal(?:ance)?|limit|available|avail|avl|outstanding|due|minimum|min\.?|charges?|fees?|total due|above|more than|greater than|over|exceeding|up to|upto)\b[^\d]{0,20})$',
  caseSensitive: false,
);
final _amountLabel = RegExp(
  r'\b(?:total debited|debited|amount|amt|txn amount|transaction amount|value)\b\s*:?\s*$',
  caseSensitive: false,
);

/// The amount of the transaction among those in the text: the labelled one,
/// else the first that is not a balance, limit or due figure, else the
/// first.
RegExpMatch? _pickAmount(String text) {
  final all = _genAmount.allMatches(text).toList();
  if (all.isEmpty) return null;
  String before(RegExpMatch m) =>
      text.substring(m.start < 30 ? 0 : m.start - 30, m.start);
  // The whole amount that left, when the fee is counted in.
  final whole = RegExp(
    r'\b(?:total (?:amount )?(?:debited|deducted)|amount debited)\b\s*:?\s*$',
    caseSensitive: false,
  );
  return all.where((m) => whole.hasMatch(before(m))).firstOrNull ??
      all.where((m) => _amountLabel.hasMatch(before(m))).firstOrNull ??
      all.where((m) => !_notTheAmount.hasMatch(before(m))).firstOrNull ??
      all.first;
}

/// Words that say a card or account was used, without saying which way the
/// money went: read as a spend when nothing says it came in.
final _genWeakDebit = RegExp(
  r'\b(?:transaction|txn|trxn?|made|done|pos|atm|used|swiped|tapped|authori[sz]ed|approved)\b',
  caseSensitive: false,
);
final _genLast4 = RegExp(
  r'(?:card|a/c|acct|acc\.?|account|ending(?: with| in)?)[^\d]{0,20}(?:x+|\*+|•+)?(?<![\d])(\d{4})\b(?! ?[xX*•]{4})',
  caseSensitive: false,
);
const _genMerchantBody =
    r"(?!(?:your|you|the|a|an|my|our|card|account|a/c|acc|iban|settle|pay|make|be|spend|aed|usd|eur|gbp|inr|sar|qar|kwd|omr|bhd|dhs?|dirhams?)\b|\d)(?<m>[A-Za-z0-9&'.\-*/ ]{2,40}?)"
    r'(?=\s+(?:on|using|via|with|ref|reference|avl|avail|available|bal|balance|by|for|from|to|at|is|was|has|have|dated|date|value|txn|thru|through|in|card|account|a/c|and|successfully|completed)\b|\s\d{1,2}[/\-.]\d|\.(?:\s|$)|[,;:(]|\s-\s|$)';
final _genMerchant = RegExp(
  '\\b(?:at|to|from|by|merchant:?|beneficiary:?)\\s+$_genMerchantBody',
  caseSensitive: false,
);

/// Where a spend went ("at X", "to X") or where money came from ("from X",
/// "by X"), by direction.
final _genMerchantDebit = RegExp(
  '\\b(?:at|to|towards|merchant:?|beneficiary:?)\\s+$_genMerchantBody',
  caseSensitive: false,
);

/// "settled 1,250.75 QAR with BLUE FALCON CAFE": the last place to look.
final _genMerchantWith = RegExp(
  '\\bwith\\s+$_genMerchantBody',
  caseSensitive: false,
);
final _genMerchantCredit = RegExp(
  '\\b(?:from|by|sender:?|remitter:?)\\s+$_genMerchantBody',
  caseSensitive: false,
);

/// "Beneficiary: RAVI KUMAR", "Biller: DEWA", "Merchant: NOON.COM".
final _genLabelMerchant = RegExp(
  r'\b(?:beneficiary|beneficiary name|biller|payee|merchant|to|at|paid to|description):\s*'
  r"(?<m>[A-Za-z0-9&'.\-* ]{2,40}?)(?=\s+[A-Za-z][A-Za-z .]{0,25}:|[,;\n]|\s*$)",
  caseSensitive: false,
);

/// The same, up to a label banks really print, so a name of several words
/// stays whole ("Paid to: Al Waha Maintenance Paid from: ...").
final _genLabelThenLabel = RegExp(
  r'\b(?:beneficiary|beneficiary name|biller|payee|merchant|paid to|description):\s*'
  r"(?<m>[A-Za-z0-9&'.\-* ]{2,40}?)(?=\s+(?:paid|from|amount|date|value|transaction|execution|reference|ref|account|debit|card|status|purpose|exchange|fee|charges|total|bank|iban|time|available|balance)\b[a-z .]{0,16}:)",
  caseSensitive: false,
);
final _genDebit = RegExp(
  r'\b(purchase|purchased|spent|out of your|direct debit|debited|deducted|withdrawn|withdrawal|paid|payments?|charged|charges?|fees?|transferred|[a-z]*transfers?|sent|moved|left your|went out|gone to|card usage|gone to|card usage|collected|recharged|recovered|topped up|standing order|taken|applied|remittance|outward|standing (?:order|instruction)|executed|cleared)\b',
  caseSensitive: false,
);
final _genCredit = RegExp(
  r'\b(credit (?:has been )?posted|just came in|just got(?= [a-z]{3} ?\d)|is (?:now )?in your|earned(?= [a-z]{3} ?[\d,.]+ in (?:interest|profit))|credited|received|deposit(?:ed)?|refund(?:ed)?|salary|reversal|reversed|inward|incoming|returned|landed in|arrived in)\b',
  caseSensitive: false,
);

final _merchantReceipt = RegExp(
  r'\b(receipt|your (?:order|trip|ride|booking)|order (?:no|number|#))\b',
  caseSensitive: false,
);

/// Who was at the other end, by the generic wordings. Null when unnamed.
String? otherPartyIn(String text, Direction direction) =>
    (_genLabelThenLabel.firstMatch(text) ??
            _genLabelMerchant.firstMatch(text) ??
            (direction == Direction.credit
                    ? _genMerchantCredit
                    : _genMerchantDebit)
                .firstMatch(text))
        ?.namedGroup('m')
        ?.trim();

class GenericParser implements MessageParser {
  GenericParser();
  static final _common = SmsParser('generic', const []);

  @override
  String get institution => 'generic';

  @override
  bool matches(String? sender, String text) => true;

  @override
  ParsedTransaction? parse(String text, {DateTime? receivedAt}) =>
      parseWith(text, receivedAt: receivedAt, trustedSender: false);

  /// [trustedSender]: the message came from a known bank sender ID (or the
  /// caller named the bank). Only then may keyword heuristics read a message
  /// no template recognises; from anyone else a card or account number must
  /// be named, so a telco, delivery or chat message that merely says "paid"
  /// or "charged" next to an amount is never logged.
  ParsedTransaction? parseWith(
    String text, {
    DateTime? receivedAt,
    required bool trustedSender,
  }) {
    if (_otpLoose.hasMatch(text)) return null;
    final common = _common.parse(text, receivedAt: receivedAt);
    if (common != null) {
      return common.copyWith(clearInstitution: true, confidence: 0.6);
    }
    final amountM = _pickAmount(text);
    if (amountM == null) return null;
    final credit = _genCredit.firstMatch(text);
    final debit = _genDebit.firstMatch(text);
    // "transaction", "used", "approved" say a card was used, not which way:
    // a spend only when nothing says money came in.
    if (credit == null &&
        debit == null &&
        !_genWeakDebit.hasMatch(text) &&
        !_cardThenShop.hasMatch(text)) {
      return null;
    }
    final direction =
        _creditOverride.hasMatch(text) ||
            (credit != null && (debit == null || credit.start < debit.start))
        ? Direction.credit
        : Direction.debit;
    final cur = amountM.namedGroup('cur')!.toUpperCase();
    final currency = cur.startsWith('DH') ? 'AED' : cur;
    var amtS = amountM.namedGroup('amt')!;
    while (amtS.endsWith('.')) {
      amtS = amtS.substring(0, amtS.length - 1);
    }
    final amountMinor = parseMinorUnits(amtS);
    if (amountMinor == null || amountMinor <= 0) return null;
    final merchantM =
        _genLabelThenLabel.firstMatch(text) ??
        _genLabelMerchant.firstMatch(text) ??
        (direction == Direction.credit ? _genMerchantCredit : _genMerchantDebit)
            .firstMatch(text) ??
        _genMerchant.firstMatch(text) ??
        (direction == Direction.debit
            ? _genMerchantWith.firstMatch(text)
            : null);
    final last4M = _genLast4.firstMatch(text);
    if (!trustedSender && last4M == null) return null;
    // A shop or ride receipt names the card too ("Your Uber trip receipt:
    // AED 45 charged to card ending 1234"). Without a bank sender, never log
    // it: the bank's own alert for the same spend arrives separately.
    if (!trustedSender && _merchantReceipt.hasMatch(text)) return null;
    return ParsedTransaction(
      amountMinor: amountMinor,
      currency: currency,
      direction: direction,
      merchantRaw: merchantM?.namedGroup('m')?.trim(),
      last4: last4M?.group(1),
      postedAt: receivedAt,
      confidence: 0.4,
    );
  }
}

// ---------------------------------------------------------------------------
// Registry
// ---------------------------------------------------------------------------

/// The bank an email sender belongs to, from its domain (`alerts@mashreq.com`
/// -> mashreq). Null for anything that is not an address at a known bank.
String? bankFromEmailSender(String? sender) {
  if (sender == null) return null;
  final known = institutions.fromEmailAddress(sender);
  if (known != null) return known;
  final at = sender.lastIndexOf('@');
  if (at < 0 || at == sender.length - 1) return null;
  final host = sender.substring(at + 1).toLowerCase().split('>').first.trim();
  final labels = host.split('.');
  if (labels.length < 2) return null;
  return institutions.resolveKey(
    labels[labels.length - 2 < 0 ? 0 : labels.length - 2],
  );
}

class ParserRegistry {
  ParserRegistry({this.fallback});

  final Map<String, MessageParser> _parsers = {};
  final MessageParser? fallback;

  /// "Never log" patterns delivered with the signed `parser_rules` pack
  /// (a new promo or telco wording); a match drops the message before any
  /// bank wording is tried. Each is (sender filter or null, text pattern).
  List<(RegExp?, RegExp)> _remoteIgnores = const [];

  /// Sender IDs the person added themselves ("Add a bank").
  Set<String> _userSenders = const {};
  void setUserSenders(Iterable<String> senders) =>
      _userSenders = {for (final s in senders) normName(s)}..remove('');

  /// A named sender (letters, not a phone number) that is no known bank, no
  /// bank's email domain and not added by the person. Its messages are
  /// never logged: a shop, telco or delivery receipt is not a bank alert,
  /// and the bank's own text for the same spend will arrive separately.
  /// Banks abroad a person can hold an account with.
  static final _abroad = RegExp(
    r'@(?:[\w\-]+\.)*(?:revolut|monzo|starlingbank|barclays|n26)\.|^(?:revolut|monzo|starling|barclays|n26)$',
    caseSensitive: false,
  );

  static const _noSender = {'unknown', 'null', 'none', 'n/a', 'undefined'};

  bool isStrangerSender(String? sender) {
    final s = sender?.trim() ?? '';
    if (s.isEmpty || _noSender.contains(s.toLowerCase())) return false;
    if (_parsers.containsKey(normName(s)) ||
        institutions.fromSender(s) != null ||
        institutions.resolveKey(s) != null ||
        bankFromEmailSender(s) != null ||
        indianBankFromSender(s) != null ||
        walletFromSender(s) != null ||
        walletFromEmail(s) != null ||
        _abroad.hasMatch(s) ||
        _userSenders.contains(normName(s))) {
      return false;
    }
    // Carrier-prefixed ids ("AD-ENBD", "VM-ADCB"): any part may be the bank.
    for (final part in s.split(RegExp(r'[^A-Za-z0-9]+'))) {
      if (part.length >= 3 &&
          (institutions.fromSender(part) != null ||
              _userSenders.contains(normName(part)))) {
        return false;
      }
    }
    return true;
  }

  void setRemoteIgnores(List<(RegExp?, RegExp)> rules) =>
      _remoteIgnores = List.unmodifiable(rules);

  bool _ignoredByRule(String? sender, String text) {
    for (final (senderRe, textRe) in _remoteIgnores) {
      if (senderRe != null && !senderRe.hasMatch(sender ?? '')) continue;
      if (textRe.hasMatch(text)) return true;
    }
    return false;
  }

  void register(MessageParser parser) =>
      _parsers[parser.institution.toLowerCase()] = parser;

  MessageParser? get(String? institution) {
    if (institution == null || institution.isEmpty) return null;
    final direct = _parsers[institution.toLowerCase()];
    if (direct != null) return direct;
    final key =
        institutions.resolveKey(institution) ??
        indianBankNamed(institution)?.key;
    return key == null ? null : _parsers[key];
  }

  /// The UAE banks and wallets. Indian banks take no downloaded wordings.
  List<String> get institutionKeys => [
    for (final e in _parsers.entries)
      if (e.value is! IndianBankParser) e.key,
  ]..sort();

  /// Explicit institution, then sender id, then text sniffing, then fallback.
  MessageParser? resolve(String? institution, String? sender, String text) {
    final byName = get(institution);
    if (byName != null) return byName;
    if (sender != null && sender.isNotEmpty) {
      final key =
          institutions.fromSender(sender) ??
          bankFromEmailSender(sender) ??
          indianBankFromSender(sender)?.key ??
          indianBankFromHeader(sender, text)?.key;
      if (key != null && _parsers.containsKey(key)) return _parsers[key];
    }
    for (final candidate in _parsers.values) {
      if (candidate.matches(sender, text)) return candidate;
    }
    return fallback;
  }

  ParsedTransaction? parse(
    String text, {
    String? institution,
    String? sender,
    DateTime? receivedAt,
  }) {
    final sent = text;
    // A table pasted as text, and masked numbers with their first digits.
    text = tidyMasks(_fieldsBare(text).replaceAll(_tableLines, ' '))
        .replaceFirstMapped(
          _tableOfOne,
          (m) =>
              'Card: ${m[1]} Amount: ${m[2]} Merchant: ${m[3]} Date: ${m[4]}. ',
        )
        .replaceAllMapped(
          _bracketedCurrency,
          (m) => 'Amount: ${m[1]!.toUpperCase()} ',
        );
    text = _fieldsNamed(withoutFooter(_plain(text)));
    if (isOtpMessage(text)) return null;
    text = text.replaceAll(_otpTheBank, 'the bank');
    if (_otp.hasMatch(text) || _otpLoose.hasMatch(text)) {
      text = text.replaceAll(_shareWarning, ' ').trim();
    }
    // A confirmation laid out as a form says all of it in its labels.
    final form = parseTransferForm(text);
    if (form == null &&
        (_subjectSaysNo(text) ||
            isPaymentReminder(text) ||
            isNonTransactionNotice(text) ||
            isNoMoneyMoved(text) ||
            _amountLeftOut.hasMatch(text))) {
      return null;
    }
    text = withoutOfferSentences(text) ?? text;
    if (institution == null &&
        isStrangerSender(sender) &&
        indianBankFromHeader(sender, text) == null) {
      return null;
    }
    if (_ignoredByRule(sender, sent)) return null;
    final noSender =
        institution == null && (sender == null || sender.trim().isEmpty);
    // A shop or ride receipt forwarded with no sender (iPhone) is not a bank
    // alert; the bank's own text for the same spend arrives separately.
    if (noSender && _merchantReceipt.hasMatch(text)) return null;
    final asSent = text;
    // "5243 XXXX XXXX 4473": the last four are the card's, not the first.
    text = text.replaceAllMapped(_longMask, (m) => 'XXXX${m[1]}');
    // "is debited with AED -250.00".
    text = text.replaceAllMapped(_signedDebit, (m) => '${m[1]} ');
    text = normaliseAmountOrder(
      normaliseArabicAlert(text).replaceAllMapped(
        _amountInLabel,
        (m) => 'Amount: ${(m[1] ?? m[2] ?? m[3])!.toUpperCase()} ',
      ),
    );
    final parser = resolve(institution, sender, text);
    if (parser == null) return null;
    final trusted =
        get(institution) != null ||
        (sender != null &&
            (institutions.fromSender(sender) != null ||
                bankFromEmailSender(sender) != null));
    // An Indian bank's reader knows its own fields; when it is not sure, the
    // UAE wordings must not guess at them (#699).
    if (parser is IndianBankParser) {
      final p = parser.parse(asSent, receivedAt: receivedAt);
      return p != null &&
              p.direction == Direction.debit &&
              p.last4 != null &&
              payeeDigits(asSent) == p.last4
          ? p.copyWith(clearLast4: true)
          : p;
    }
    if (form != null && trusted) {
      return _dated(
        ParsedTransaction(
          amountMinor: form.amountMinor,
          currency: form.currency,
          direction: Direction.debit,
          merchantRaw: form.toCard ? 'Card payment' : form.toName,
          last4: form.fromDigits,
          postedAt: receivedAt,
          institution: parser.institution == 'generic'
              ? null
              : parser.institution,
          confidence: 0.85,
        ),
        text,
        receivedAt,
      );
    }
    final fb = fallback;
    var parsed = identical(parser, fb) && fb is GenericParser
        ? fb.parseWith(text, receivedAt: receivedAt, trustedSender: trusted)
        : parser is EMoneyWalletParser
        // The wallet's sender names it when the text does not.
        ? parser.parseFrom(text, sender: sender, receivedAt: receivedAt)
        : parser.parse(text, receivedAt: receivedAt);
    if (parsed == null && fb != null && !identical(parser, fb)) {
      // A bank parser that does not recognise the wording must not hide a
      // transaction the generic heuristics can still read.
      parsed = fb is GenericParser
          ? fb.parseWith(text, receivedAt: receivedAt, trustedSender: trusted)
          : fb.parse(text, receivedAt: receivedAt);
      if (parsed != null && parser is EMoneyWalletParser) {
        parsed = parsed.copyWith(
          institution: walletFromSender(sender)?.name ?? 'Wallet',
        );
      } else if (parsed != null && parser.institution.isNotEmpty) {
        parsed = parsed.copyWith(institution: parser.institution);
      }
    }
    if (parsed == null && noSender) {
      // No sender at all: the iPhone "Record Bank SMS" Shortcut passes only
      // the text, and a bank's wording may not name the bank ("Transaction of
      // AED 45.00 done on your Credit Card ending 1234"). Every bank's own
      // templates are specific, so try them all before giving up.
      for (final p in _parsers.values) {
        if (identical(p, parser) || p is IndianBankParser) continue;
        final r = p.parse(text, receivedAt: receivedAt);
        if (r != null) {
          parsed = r.institution == null && p.institution.isNotEmpty
              ? r.copyWith(institution: p.institution)
              : r;
          break;
        }
      }
    }
    // Whatever wording matched, a sentence has to say that money moved.
    if (parsed != null && !saysMoneyMoved(text)) {
      return null;
    }
    // A keyword guess that names no card or account needs a sentence with the
    // amount in it that says the movement is over. An advert has prices and
    // the words of a payment, never that.
    if (parsed != null &&
        parsed.confidence <= 0.4 &&
        parsed.last4 == null &&
        ownAccountDigits(text, parsed.direction) == null &&
        !_saysItWhole(text)) {
      return null;
    }
    if (parsed != null && _noName.hasMatch(parsed.merchantRaw ?? '')) {
      parsed = parsed.copyWith(clearMerchant: true);
    }
    // A card bill paid from an account is a debit on the account, not on the
    // card the text also names ("Payment towards Credit Card / Card: XXXX4521
    // / From Account: 0712XXXXX345"). The card's side arrives as its own
    // receipt and the two are paired as one payment between own accounts.
    if (parsed != null && parsed.direction == Direction.debit) {
      final from = payingAccountDigits(text);
      if (from != null && from != parsed.last4) {
        parsed = parsed.copyWith(last4: from);
      }
      // "Payment towards Credit Card" is a card bill, not a shop called
      // "Credit": a name made only of card words says nothing.
      final m = parsed.merchantRaw?.trim() ?? '';
      if (_cardBillWording.hasMatch(text) &&
          (m.isEmpty || _onlyCardWords.hasMatch(m))) {
        parsed = parsed.copyWith(merchantRaw: 'Card payment');
      }
    }
    // What the message states outright settles a guess: which way, how much
    // in all, when.
    if (parsed != null) {
      final way =
          statedDirection(text) ??
          (_landed.hasMatch(text) ? Direction.credit : null) ??
          (_paidOutOf.hasMatch(text) ? Direction.debit : null);
      if (way != null && way != parsed.direction) {
        parsed = parsed.copyWith(direction: way);
      }
      final shopCurrency = parsed.currency;
      final shopMinor = parsed.amountMinor;
      final whole = labelledAmount(text, parsed.direction);
      if (whole != null &&
          (whole.minor != parsed.amountMinor ||
              whole.currency != parsed.currency)) {
        parsed = parsed.copyWith(
          amountMinor: whole.minor,
          currency: whole.currency,
        );
      }
      // A purchase abroad: what the bank billed in dirhams is what left. A
      // card payment keeps the shop's own amount beside it.
      if (parsed.currency != 'AED' &&
          !(parsed.direction == Direction.credit &&
              _fromMyDirhams.hasMatch(text))) {
        final home = homeAmount(text) ?? billedAmount(sent);
        if (home != null) {
          parsed = parsed.copyWith(amountMinor: home, currency: 'AED');
        }
      }
      if (parsed.currency == 'AED' &&
          shopCurrency != 'AED' &&
          _cardWord.hasMatch(text) &&
          !_byTransfer.hasMatch(text)) {
        parsed = parsed.copyWith(
          billedAedMinor: parsed.amountMinor,
          amountMinor: shopMinor,
          currency: shopCurrency,
        );
      }
    }
    // "USD 1,200.00 has been debited from your USD account": that account is
    // kept in dollars, whatever it came to in dirhams.
    final kept = _keptIn.firstMatch(text);
    if (parsed != null && kept != null) {
      final minor = parseMinorUnits(kept[2]!);
      if (minor != null && minor > 0) {
        parsed = parsed.copyWith(
          amountMinor: minor,
          currency: kept[1]!.toUpperCase(),
        );
      }
    }
    if (parsed != null) parsed = _dated(parsed, text, receivedAt);
    // "on 16/12/2026 23:58", sent a few minutes later on the next day.
    if (parsed != null && !parsed.dateOnly && parsed.postedAt == receivedAt) {
      final d = parseDate(SmsParser._findDate(text) ?? '');
      if (d != null && receivedAt != null) {
        final days = toDubaiDate(receivedAt).daysSince(d);
        if (days > 0 && days <= 5) {
          parsed = parsed.copyWith(
            postedAt: atDate(d, receivedAt),
            dateOnly: true,
          );
        }
      }
    }
    // "Executed today, 01/12/2026. The next execution is on 01/01/2027": a
    // payment is never later than its own message.
    if (parsed?.postedAt != null && receivedAt != null) {
      final sentOn = toDubaiDate(receivedAt);
      if (toDubaiDate(parsed!.postedAt!) > sentOn.addDays(1)) {
        CalDate? past;
        for (final m in _aDate.allMatches(text)) {
          final d = parseDate(m[0]!);
          if (d == null || d > sentOn || sentOn.daysSince(d) > 5) continue;
          past ??= d;
        }
        parsed = parsed.copyWith(
          postedAt: past == null ? receivedAt : atDate(past, receivedAt),
          dateOnly: true,
        );
      }
    }
    // The person's own account, when no wording caught it ("XXX052001",
    // "XXX618") or the text names both ends of a transfer and the reader took
    // the other one (#699).
    if (parsed != null) {
      if (parsed.last4 == null) {
        final own = ownAccountDigits(text, parsed.direction);
        if (own != null) parsed = parsed.copyWith(last4: own);
      } else if (parsed.direction == Direction.credit) {
        final own = ownAccountDigits(
          text,
          Direction.credit,
          explicitOnly: true,
        );
        if (own != null) parsed = parsed.copyWith(last4: own);
      } else if (parsed.direction == Direction.debit &&
          accountBehindDebitCard(text) == null) {
        final own = ownAccountDigits(text, Direction.debit, explicitOnly: true);
        if (own != null) parsed = parsed.copyWith(last4: own);
      }
    }
    if (parsed != null &&
        parsed.direction == Direction.debit &&
        parsed.last4 != null &&
        paidCardDigits(text) == parsed.last4) {
      parsed = parsed.copyWith(
        clearLast4: true,
        merchantRaw: parsed.merchantRaw ?? 'Card payment',
      );
    }
    // "to OMAR HADDAD (IBAN ending 9917)": the payee's digits.
    if (parsed != null &&
        parsed.direction == Direction.debit &&
        parsed.last4 != null &&
        payeeDigits(text) == parsed.last4) {
      parsed = parsed.copyWith(clearLast4: true);
    }
    // A landed bank cashback credit with no shop named is still named, like
    // wallet cashback (#365): Activity should not show a blank merchant.
    if (parsed != null &&
        parsed.direction == Direction.credit &&
        (parsed.merchantRaw?.trim() ?? '').isEmpty &&
        _cashbackCreditWording.hasMatch(text)) {
      parsed = parsed.copyWith(merchantRaw: 'Cashback');
    }
    return parsed;
  }
}

/// "Value Date 30/11/2026", "Date: 31/10/2026" on a mail sent a day later.
ParsedTransaction _dated(ParsedTransaction p, String text, DateTime? at) {
  if (p.dateOnly || at == null) return p;
  final d = parseDate(_dateField.firstMatch(text)?.group(1) ?? '');
  if (d == null) return p;
  final days = toDubaiDate(at).daysSince(d);
  return days > 0 && days <= 5
      ? p.copyWith(postedAt: atDate(d, at), dateOnly: true)
      : p;
}

/// "EUR 500.00 arrived in your account. Exchanged from AED 2,175.00 in your AED
/// account": the dirhams are the other account's.
final _fromMyDirhams = RegExp(
  r'\b(?:own|your) AED account\b|\bexchanged from AED\b',
  caseSensitive: false,
);

final _keptIn = RegExp(
  r'\b(USD|EUR|GBP) ?(\d[\d,]*(?:\.\d{1,2})?) (?:has been |was |is )?(?:debited|credited|transferred|withdrawn) (?:from|to) your \1 account\b',
  caseSensitive: false,
);

/// "Amount: USD At: NOON": the bank left the figure out, and the only number
/// in the message is the balance.
final _amountLeftOut = RegExp(
  '\\bamount\\s*:\\s*(?:$_currencies)\\s+(?:at|merchant|date|card|location|time)\\b',
  caseSensitive: false,
);
final _signedDebit = RegExp(
  '(\\bdebited (?:with|by|for) (?:$_currencies|Dhs?\\.?)) ?-(?=\\d)',
  caseSensitive: false,
);

final _titled = RegExp(
  '\\b(?:transfer|payment) (?:sent|received)\\s*[\\-–:]\\s*(?:$_currencies) ?\\d',
  caseSensitive: false,
);

bool _saysItWhole(String text) =>
    _cardThenShop.hasMatch(text) ||
    _titled.hasMatch(text) ||
    normaliseAmountOrder(text)
        .split(_sentenceEnd)
        .any(
          (s) =>
              _genAmount.hasMatch(s) &&
              (_cameToYou.hasMatch(s) ||
                  _finished.hasMatch(s) ||
                  _yoursMoved.hasMatch(s)),
        );

/// "You transferred AED 250", "AED 3,000 received in your account".
final _yoursMoved = RegExp(
  r'\bthank you for (?:your|the) payment of\b|\byou (?:transferred|moved|deposited|topped up|refunded)\b|\b(?:received|credited|debited|deposited|deducted|withdrawn|paid|landed|arrived) (?:in|into|to|from|on|at) (?:your|a/c|account|card)\b',
  caseSensitive: false,
);

/// What a "log in to" footer or a label leaves where a payee should be.
final _noName = RegExp(
  r'^(?:view (?:details|more)|(?:[a-z]+ )?(?:mobile|online|internet)(?: or online)?(?: mobile)? (?:banking|app)|has been (?:initiated|processed)|ref\.?(?:no)?|inform you\b.*)$',
  caseSensitive: false,
);

final _arabic = RegExp('[\u0600-\u06FF]');
final _cardWord = RegExp(r'\bcard\b', caseSensitive: false);
final _byTransfer = RegExp(
  r'\b(?:transfer|remittance|remit|beneficiary)\b',
  caseSensitive: false,
);
final _aDate = RegExp('(?<![\\d])$dateRe(?!\\d)', caseSensitive: false);
final _longMask = RegExp(r'\b\d{4}[ \-](?:[xX*•]{4}[ \-]){2}(\d{4})\b');

/// Words of a movement that took place, as a bank says it.
final _happened = RegExp(
  r'\b(?:debited|credited|deducted|withdrawn|withdrew|withdrawal|spent|purchased?|is accepted|accepted on|charged|refund(?:ed)?|revers(?:ed|al)|received|deposited|collected|settled|posted|added|loaded|topped up|recharged|returned|landed|arrived|recovered|taken|cleared|executed|completed?|is done|reached|has left|paid out|went through|deposit of|(?:cash|cheque) deposit|(?:incoming|inward|neft|rtgs|imps) (?:transfer )?of|transfer(?: (?:to|from)|(?= [a-z]{3} ?\d))|receipt of|payment of|transfer of(?= [a-z]{3} ?[\d,.]+\d was made)|(?:payment|transfer) (?:has been|was) made|made the payment|successful(?:ly)?|processed|confirmed|approved|authori[sz]ed|used|swiped|tapped|sent|paid|moved|exchanged|converted|submitted(?=\W[\s\S]*\bdebit(?:ed)? account\b)|is (?:now )?in your|transferred|remitted|left your|went out|gone to|card usage|card purchase|came in|billed|telegraphic|thank you for using|transaction|txn|trxn?|pos|atm|direct debit|salary|cashback|remittance|debit|credit)\b',
  caseSensitive: false,
);

/// What a bank says about money that stays where it is: a plan, a question,
/// a price, a setting, a document. The sentence that says it is no movement,
/// whatever verb it borrows.
final _notYet = RegExp(
  // Later, or only if something else happens.
  r'\b(?:will|would|could|should|may|might|if|unless|until|before|please|make sure|tomorrow|upcoming|scheduled|goes out|to be|due|matures?|maturing|renews?|renewal|expires?|effective|avoid|keep|applies|fell|average balance|beyond|update (?:it|your|them))\b'
  // Not done, or held.
  r'|\b(?:unable|not|no funds|on hold|held|stopped|stop payment|pending|awaiting|unsuccessful|failed|declined|rejected|dispute[ds]?|complaint|case number|looking into|must|kindly|for (?:clearing|collection)|waived?|if you apply|upgrade to|miles|pre-?authori[sz]ation|top category|month in review|now gets you|rates change|to pay on your|temporary hold|not a charge|a month on|request to pay|approve in|or more|get a loan|set to go|coming up|investigat(?:e|ing)|telling us|attempt|locked|new payee|max(?:imum)?|fraud(?:sters?)?|scams?|fake|beware|phishing|points|voucher|up to (?:aed|usd|dhs?)|no (?:payment|money|amount)|paused|by courier|nothing|asked us|stopped|over \d+ months|returned (?:by the paying|unpaid)|payable|applications?|once|under clearing|invite|refer|any purchase|no interest|partner stores|balance transfer|outstanding balances?|new beneficiar(?:y|ies)|capped|(?:received|have) your request|request for)\b|n[\x27’]t\b'
  // A setting, an authority, a document, a price list.
  r'|\b(?:limit (?:on|for|of|is|has)|limit\b[^.]{0,60}? is now|mandate|authority|standing (?:order|instruction)|set up|registered|schedule of (?:charges|fees)|on record|kyc|emirates id|membership)\b'
  // Someone is asking, or something is for sale.
  r'|\b(?:requested|requests|requesting|(?:money|split|payment|transfer|collect) request|wants?|asks?|(?<!\byou )asked|split (?:your|the|it|this|request)|borrow|loan of|per annum|apply|0%|on its way|has been approved)\b',
  caseSensitive: false,
);

final _finished = RegExp(
  r'\b(?:has been|have been|was|were|is) (?:successfully )?(?:debited|credited|charged|deducted|withdrawn|refunded|deposited)\b',
  caseSensitive: false,
);

/// A field of an alert laid out as a list ("Amount: AED 50 Merchant: X").
final _alertField = RegExp(
  r'\b(?:amount|merchant|beneficiary|biller|payee|description|reference|ref(?: no)?|transaction (?:type|date|amount)|debit account|(?:from |to )?account|to|from|value date|date|time|card(?: number| no)?)\s*:',
  caseSensitive: false,
);

/// A standing order that ran, a request that was carried out: done, though
/// the same words also name a plan.
final _orderDone = RegExp(
  r'\bstanding (?:order|instruction)s?\b(?=[\s\S]{0,140}?\b(?:executed|debited|paid|processed)\b)|(?<=\b(?:debited|executed|processed|paid)\b[^!?]{0,140})\bstanding (?:order|instruction)s?\b|^\s*standing order(?= executed)|\brequest(?= (?:for (?:a|the|your) (?:[a-z]+ ){0,2}(?:transfer|payment|remittance)[^.!?]{0,40}? has been (?:completed|processed|executed)|as follows|has been (?:completed|processed|executed)|of [A-Z]{3} ?[\d,.]+[^.!?]{0,80}? (?:processed|completed)))',
  caseSensitive: false,
);

/// A mail's subject says what the mail is: "Standing Order Created", "Card
/// limit updated". Money that came back moved, whatever failed first.
bool _subjectSaysNo(String text) {
  final parts = text.split(_sentenceEnd).where((s) => s.trim().isNotEmpty);
  return parts.length > 1 &&
      _aboutNoMove.hasMatch(
        parts.first
            .replaceAll(_orderDone, 'debited')
            .replaceAll(_asPriced, ' ')
            .replaceAll(_politely, ' '),
      ) &&
      !_genAmount.hasMatch(parts.first) &&
      (!_landedBack.hasMatch(text) || _cameBackNot.hasMatch(text));
}

/// Whether anything in the message says that money moved. A reader's keyword
/// guess needs it: "transfers above AED 5,000 per day" has the words of a
/// payment and none happened.
bool saysMoneyMoved(String text) {
  // An English alert with the same in Arabic under it is judged on the
  // English; one that is only Arabic has its own wordings.
  if (_arabic.hasMatch(text)) {
    final latin = text.replaceAll(_arabicRun, ' ');
    if (!_genAmount.hasMatch(normaliseAmountOrder(latin)) ||
        RegExp('[A-Za-z]{3,}').allMatches(latin).length < 6) {
      return true;
    }
    text = latin;
  }
  final about = text.split(_sentenceEnd).first;
  if (about.length < text.length &&
      _aboutOther.hasMatch(about) &&
      !_genAmount.hasMatch(about)) {
    return false;
  }
  if (_monthInAll.hasMatch(text)) return false;
  // Money that came back did move, whatever failed first.
  if (_landedBack.hasMatch(text) && !_cameBackNot.hasMatch(text)) return true;
  text = text
      .replaceAll(_orderDone, 'debited')
      .replaceAll(_asPriced, ' ')
      .replaceAll(_politely, ' ');
  final parts = text.split(_sentenceEnd).where((s) => s.trim().isNotEmpty);
  if (_subjectSaysNo(text)) return false;
  if (_alertField.allMatches(text).length >= 3 && !_notYet.hasMatch(text)) {
    return true;
  }
  // "Credit Card ending 3712: AED 88.00 at SHELL CAFE on 13/12/2026".
  if (_cardThenShop.hasMatch(text) && !_notYet.hasMatch(text)) return true;
  // An amount that is no limit, balance or condition.
  final flat = normaliseAmountOrder(text).replaceAll(_ws, ' ');
  final figures = _genAmount.allMatches(flat);
  // "EUR .93" is an amount too, though no figure opens it.
  if (figures.isNotEmpty &&
      !RegExp(r'\b[A-Z]{3} ?\.\d\d\b').hasMatch(flat) &&
      !figures.any(
        (m) => !_onlyALimit.hasMatch(
          flat.substring(m.start < 30 ? 0 : m.start - 30, m.start),
        ),
      )) {
    return false;
  }
  return parts.any((s) {
    if (!_happened.hasMatch(s)) return false;
    if (!_notYet.hasMatch(s)) return true;
    // "has been charged to your card, as the minimum was not received": what
    // follows a finished movement explains it, unless it is a condition.
    final done = _finished.firstMatch(s);
    return done != null &&
        !_notYet.hasMatch(s.substring(0, done.end)) &&
        !_condition.hasMatch(s.substring(done.end));
  });
}

/// "Outward Transfer Debit Account XXXX4001XXXX AED 1,750.00 To ...": a bank
/// that prints its fields with no words between them.
String _fieldsBare(String text) => text.replaceAllMapped(
  _debitAccount,
  (m) =>
      '. ${m[3]} has been ${m[1]!.toLowerCase()}ed '
      '${m[1]!.toLowerCase() == 'debit' ? 'from' : 'to'} your account '
      'XXXX${m[2]}. ',
);
final _debitAccount = RegExp(
  '\\b(debit|credit)\\s+account\\s+[xX*]{2,}(\\d{4})[xX*]*\\s+((?:$_currencies)\\s?[\\d,]+(?:\\.\\d{1,2})?)(?=\\s)',
  caseSensitive: false,
);

/// Fields with no colon after their names, "Amount AED 164.00 Merchant ROOKERY
/// COFFEE Date 25 DEC 26", and a row under its headings, "Account Amount
/// Remitter Value date XXXX4006 AED 1,800.00 ...".
String _fieldsNamed(String text) {
  text = text.replaceFirstMapped(_headings, (m) {
    final h = m[0]!.toLowerCase();
    if (RegExp(r'remitter|sender|from').hasMatch(h)) {
      return 'Received in account: ';
    }
    if (RegExp(r'merchant|shop').hasMatch(h)) return 'Card used for: ';
    if (h.contains('beneficiary')) return 'Transfer sent from: ';
    return m[0]!;
  });
  if (_bareField.allMatches(text).length < 2) return text;
  return text
      .replaceAllMapped(_bareField, (m) => '${m[1]}: ')
      // "Card: Visa Signature **** 8830".
      .replaceAllMapped(
        RegExp(r'\bCard: (?:[A-Z]\w+ ){1,3}[xX*•]{2,} ?(\d{4})\b'),
        (m) => 'Card: XXXX${m[1]}',
      );
}

final _headings = RegExp(
  r'(?<=^|[.!\s])(?:(?:Card|Account|Merchant|Shop|Amount|Remitter|Sender|Beneficiary|Description|Reference|(?:Value |Posting |Transaction )?[Dd]ate)(?: number| no\.?| name)?\s+){3,}(?=\S)',
);
final _bareField = RegExp(
  '\\b(Amount(?: (?:credited|debited|paid))?|(?:Posting |Value |Transaction |Payment )?[Dd]ate|Merchant|Remitter|Biller|Payee|Card)[\\s|]+(?=(?:$_currencies) ?\\d|\\d{1,2}[ /\\-](?:\\d{1,2}|[A-Za-z]{3})[a-z]*[ /\\-]\\d{2}|(?<=(?:Merchant|Remitter|Biller|Payee)\\s)[A-Z]|(?<=Card\\s)(?:[A-Z]\\w+ ){0,3}[xX*•]{2,} ?\\d{4})',
);

/// A table of one payment, its headings first: "Card Amount Merchant Date
/// XXXX7730 AED 1,085.40 EMIRATES.COM 19/12/2026".
final _tableOfOne = RegExp(
  '\\bcard(?: (?:no\\.?|number))?\\s+amount\\s+merchant\\s+date\\s+(XXXX\\d{4})\\s+((?:$_currencies) ?[\\d,.]+)\\s+(.{2,40}?)\\s+($dateRe)',
  caseSensitive: false,
);

/// "Amount (AED) 683.27".
final _bracketedCurrency = RegExp(
  '\\bamount \\(($_currencies)\\)\\s*:?\\s*(?=\\d)',
  caseSensitive: false,
);
final _tableLines = RegExp(r'\|(?:[\s:|\-]*\|)?|-{4,}');
final _arabicRun = RegExp('[\u0600-\u06FF][\u0600-\u06FF\\s،؛؟.]*');

/// Subjects of mails that only talk about money: a scam explained, points, a
/// fee let off, a cheque that came back or waits.
final _aboutOther = RegExp(
  r'\b(?:scams?|fraud(?:sters?)?|phishing|miles|points|waived|in numbers|insights?|cheque returns?(?:ed)?|returned cheque|for clearing|refused|no minimum balance|blocked on your|amount blocked)\b',
  caseSensitive: false,
);

/// "You spent AED 612.45 last week": a sum of payments already booked.
final _monthInAll = RegExp(
  r'\bin 20\d\d,? you(?:[\x27’]ve| have)? spent\b|\b(?:last|this) (?:week|month|year),? you(?:[\x27’]ve| have)? spent\b|\bspent\b[^.!?]{0,12}?(?:[A-Z]{3} ?[\d,.]*\d )(?:in (?:january|february|march|april|may|june|july|august|september|october|november|december)\b|(?:last|this) (?:week|month|year)\b|so far\b)',
  caseSensitive: false,
);

final _onlyALimit = RegExp(
  r'\b(?:limit|above|more than|over|below|under|up to|minimum|(?<!goods )worth)\b[^\d.]{0,20}$',
  caseSensitive: false,
);
final _asPriced = RegExp(
  r'\bas per (?:the|our) schedule of (?:charges|fees|tariffs)\b|\bannual membership(?= fee)',
  caseSensitive: false,
);
final _politely = RegExp(
  r'\b(?:beneficiary|recipient|they)(?:.ll| will) (?:receive|get)\b|\bplease (?:note|be (?:advised|informed)|find)\b|\bdue on [\w/\-.]+(?= (?:has been|was)\b)|\bas the minimum payment was not received[^,]{0,30},',
  caseSensitive: false,
);
final _landedBack = RegExp(
  r'\b(?:has been|was|is|been) (?:credited|refunded|reversed)\b|\bcredited back\b|\b(?:was|has been) returned to your (?:account|a/c)\b',
  caseSensitive: false,
);
final _cardThenShop = RegExp(
  // "AED 48.00 Card payment 24 Dec 2026, 13:20".
  r'\b[A-Z]{3} ?[\d,]+\.\d\d (?:card payment|purchase|transfer) \d{1,2} [a-z]{3} \d{4},? \d\d:\d\d|\bcard\b.{1,12}\bamount\b.{1,12}\bmerchant\b.{1,12}\bdate\b.{1,6}XXXX\d{4}\b|\bcard (?:ending )?(?:with |in )?[xX*]*\d{4}\s*:\s*[A-Z]{3} ?[\d,.]+ at \S',
  caseSensitive: false,
);
final _cameBackNot = RegExp(r'\bnot been credited\b', caseSensitive: false);
final _condition = RegExp(r'\b(?:if|unless|when)\b', caseSensitive: false);

/// A subject line of a mail in which nothing moved.
final _aboutNoMove = RegExp(
  r'\b(?:created|set ?up|registered|amended|future|scheduled|upcoming|reminder|unpaid|bounced|stop(?:ped)?|low balance|minimum balance|delivered|cheque ?book|code|otp|did you|was this you|needs? your approval|e-?statement|in review|money story|^you have [\d,]+ (?:[a-z]+ ){0,2}rewards|approval (?:needed|required)|(?:transfer|payment|transaction)(?: request)? (?:was |has been |is )?cancell?ed|year in|round-?up|holds? (?:has been |was )?released|is this you|instead|cheque returned|returned cheque|for collection|for clearing|pre-?authori[sz]ation|month in review|summary|survey|feedback|maintenance(?! (?:fee|charge))|points|miles|rate alert|upgrade|invitation|certificate|welcome|card (?:is )?(?:out for delivery|on its way|dispatched)|replacement card|card bill(?=\W*$)|card balance|balance transfer|authori[sz]ation hold|coming up|locked|blocked|your query|your enquiry|attempt|action (?:needed|required)|security advice|spread the cost|instal?l?ments? plan|split|offer|limit|beneficiary added|new beneficiary|dispute(?! (?:closed|resolved|settled))|maturing|maturity|statement|kyc|update your|declined|failed|unsuccessful|on hold|paused|request received|link request|money request|payment request)\b',
  caseSensitive: false,
);

/// "Paid from: Current Account ending 2436", whatever came before it.
final _paidOutOf = RegExp(
  r'\bpaid from\s*:|\bdebit(?:ed)? (?:from )?account\s*:|\b(?:was|has been) collected (?:on \S+ )?from your\b|\bcard\b[^.]{0,30}? was charged\b',
  caseSensitive: false,
);
final _landed = RegExp(
  // "Your Mashreq Credit Card ending 6488 has been credited with a payment".
  r'\bcard\b[^.]{0,40}?\bhas been credited\b'
  r'|\bpayment (?:has been|was) (?:posted|credited|applied) to your\b[^.]{0,40}?\b(?:card|mastercard|visa)\b'
  // A cheque paid in that has now cleared.
  r'|\bcheque\b[^!?]{0,120}?\bdeposited\b[^!?]{0,80}?\bcredited\b'
  // "Your payment of AED 2,100.00 for card 5XXX9051 has been processed".
  // "Your payment instructions of AED 1,140.00 to 5268********9273": the card
  // named is the one paid, and no account is.
  r'|\bpayment instructions? of\b(?![\s\S]*\bfrom\b)(?:[^.]|\.(?=\d)){0,30}? to \d{4,6}[*xX]{4,}\d{4}[^.]{0,20}?\bprocessed\b'
  r'|\bpayment of\b(?![\s\S]*\b(?:from|using|at)\b)(?:[^.]|\.(?=\d)){0,30}?\b(?:for|to|towards) (?:your )?(?:[a-z]+ ){0,3}?card\b[^.]{0,30}?\b(?:has been|was) (?:processed|received|posted)\b'
  // FAB: "Online Banking Transfer / To Account: ... / Available Balance: ...".
  r'|^(?![\s\S]*\b(?:from|debit(?:ed)?|beneficiary|sent)\b)[\s\S]*\btransfer\b[\s\S]*\bto account\s*:[\s\S]*\bavailable balance\b',
  caseSensitive: false,
);
final _dateField = RegExp(
  '\\b(?:value date|date)\\s*:?\\s*($dateRe)',
  caseSensitive: false,
);

/// "Amount in AED: 9,000.00" reads as "Amount: AED 9,000.00".
final _amountInLabel = RegExp(
  '\\b(?:amount in ($_currencies)\\s*:|($_currencies) amount\\s*:?|amount \\(($_currencies)\\)\\s*:?)\\s*(?=\\d)',
  caseSensitive: false,
);

final _cashbackCreditWording = RegExp(
  r'\bcashback\b(?:[^.]|\.(?=\d)){0,60}?\b(?:credited|credit|received|posted|added)\b'
  r'|\b(?:credited|received)\b(?:[^.]|\.(?=\d)){0,40}?\bcashback\b',
  caseSensitive: false,
);

// A dot inside an amount ("AED 2,000.00") is not the end of a sentence.
final _cardBillWording = RegExp(
  r'\b(?:payment|paid)\b(?:[^.]|\.(?=\d)){0,40}?\b(?:to|towards|for)\b(?:[^.]|\.(?=\d)){0,40}?\bcard\b'
  r'|\btowards (?:the )?(?:payment|settlement) of (?:your )?(?:[a-z]+ ){0,3}?card\b'
  r'|\bcard\b(?:[^.]|\.(?=\d)){0,30}?\b(?:payment|pmt|bill)\b',
  caseSensitive: false,
);
final _onlyCardWords = RegExp(
  r'^(?:(?:your|the|my|credit|debit|covered|card|cards|visa|mastercard|'
  r'master card|amex|bill|payment|pmt)\s*)+$',
  caseSensitive: false,
);
final _fromAccountDigits = RegExp(
  r'\bfrom (?:your )?(?:[a-z]+ ){0,2}?(?:account|a/c|acct|acc)\.?(?: no\.?| number)?[:\s]*'
  r'(?:[\dXx*•]*[Xx*•])?\d*?(\d{3,4})\b',
  caseSensitive: false,
);

/// The last digits of the account a card bill was paid from, when the text
/// says it is a card payment and names that account: three or four digits,
/// as the bank masked it. Null otherwise.
String? payingAccountDigits(String text) {
  if (!_cardBillWording.hasMatch(text)) return null;
  return _fromAccountDigits.firstMatch(text)?.group(1);
}

// ---------------------------------------------------------------------------
// The twelve banks. Order matters for text sniffing: specific brands first
// (Emirates Islamic / Liv before Emirates NBD).
// ---------------------------------------------------------------------------

final SmsParser eibParser = SmsParser(
  'eib',
  [
    tpl(
      r'a purchase of {AMT} was made on your emirates islamic (?:credit|debit) card ending {L4} at {M}',
    ),
    tpl(r'{AMT} has been credited to your account ending {L4}', _cr),
  ],
  nameHints: const ['Emirates Islamic'],
);

final SmsParser livParser = SmsParser(
  'liv',
  [
    tpl(r'you spent {AMT} at {M} with (?:your )?(?:\w+ )?card ending {L4}'),
    tpl(r'you received {AMT} from {M}', _cr),
  ],
  nameHints: const ['Liv.'],
);

final SmsParser enbdParser = SmsParser(
  'enbd',
  [
    tpl(
      r'amount of {AMT} from {M} has been credited to your (?:credit |debit )?card ending {L4}',
      _cr,
    ),
    tpl(r'purchase of {AMT} with (?:credit|debit) card ending {L4} at {M}'),
    tpl(r'(?:credit|debit) card ending {L4} was used for {AMT} at {M}'),
    tpl(r'{AMT} has been credited to your account ending {L4}', _cr),
  ],
  nameHints: const ['Emirates NBD', 'ENBD'],
);

final SmsParser adcbParser = SmsParser(
  'adcb',
  [
    tpl(r'card {L4} was used for {AMT} at {M}'),
    tpl(r'purchase {AMT} at {M} using card {L4}'),
    tpl(r'{AMT} credited to your account {L4}', _cr),
  ],
  nameHints: const ['ADCB'],
);

final SmsParser adibParser = SmsParser(
  'adib',
  [
    tpl(r'cr\. card {L4} was used for {AMT} at {M}'),
    tpl(
      r'purchase transaction of {AMT} on card ending {L4} at {M} was successful',
    ),
    tpl(r'{AMT} deposited (?:in|into) your account {L4}', _cr),
  ],
  nameHints: const ['ADIB', 'Abu Dhabi Islamic Bank'],
);

final SmsParser fabParser = SmsParser(
  'fab',
  [
    tpl(r'card ending {L4} was used for a purchase of {AMT} at {M}'),
    tpl(r'card ending {L4}: {AMT} spent at {M}'),
    tpl(r'account ending {L4} has been credited with {AMT}', _cr),
  ],
  nameHints: const ['FAB', 'First Abu Dhabi Bank'],
);

final SmsParser mashreqParser = SmsParser(
  'mashreq',
  [
    tpl(
      r'{AMT} has been spent on your mashreq (?:credit|debit) card ending {L4} at {M}',
    ),
    tpl(r'{AMT} spent using mashreq (?:credit|debit) card {L4} at {M}'),
    tpl(r'{AMT} is credited to your account {L4}', _cr),
    // Card alerts by email: "Your Mashreq Cashback Card ending with 9333 was used for a purchase of
    // EUR .93 at ORACLE IRELAND 3531 IE on 25-NOV-2026". Foreign amounts stay in their currency.
    tpl(r'card ending (?:with )?{L4} was used for a purchase of {AMT} at {M}'),
    // Mashreq NEO account emails ("Transaction notification on your Mashreq NEO Account").
    tpl(
      r"(?:ac no|a/c no|account number|account no)[:.]? ?{L4} is debited with {AMT} (?:for|as) (?<merchant>[A-Za-z0-9&' \-]+?)(?= \(|\.|\s+login|\s+to view|$)",
    ),
    tpl(
      r"(?:ac no|a/c no|account number|account no)[:.]? ?{L4} is credited with {AMT} (?:for|as)(?: a)? (?<merchant>[A-Za-z0-9&' \-]+?)(?= \(|\.|\s+login|\s+to view|$)",
      _cr,
    ),
    tpl(
      r"(?:an )?amount of {AMT} has been credited to your mashreq (?:a/c|account)(?: no)?[:.]? ?{L4} (?:for|as) (?<merchant>[A-Za-z0-9&' \-]+?)(?= \(|\.|\s+login|\s+to view|$)",
      _cr,
    ),
    tpl(
      r"(?:an )?amount of {AMT} has been debited from your mashreq (?:a/c|account)(?: no)?[:.]? ?{L4} (?:for|as) (?<merchant>[A-Za-z0-9&' \-]+?)(?= \(|\.|\s+login|\s+to view|$)",
    ),
    // Paying another bank's card from Mashreq ("Your credit card payment has
    // been initiated ... Amount : AED 2,500 ... Card number : ****5108 Bank
    // name : SHARJAH ISLAMIC BANK"). The card number is the card being paid,
    // not the paying account, so it is not read as last4: the other bank's
    // card gets its own credit, and the two pair as one card bill.
    tpl(
      r"credit card payment has been initiated.{0,240}?amount ?: ?{AMT}.{0,160}?card number ?: ?[x*•]+\d{4}.{0,60}?bank name ?: ?(?<merchant>[A-Za-z&' ]{3,40}?)(?=\s*$|\s*[.,;]|\s+(?:date|status|thank|dear|transaction|reference|you|if|this|please|to)\b)",
    ),
  ],
  nameHints: const ['Mashreq'],
);

final SmsParser rakbankParser = SmsParser(
  'rakbank',
  [
    tpl(r'rakbank (?:credit|debit) card {L4} has been charged {AMT} at {M}'),
    tpl(r'{AMT} has been credited in your (?:a/c|account) {L4}', _cr),
  ],
  nameHints: const ['RAKBANK', 'RAK Bank'],
);

final SmsParser dibParser = SmsParser(
  'dib',
  [
    tpl(r'card no\.? {L4} was used for {AMT} at {M}'),
    tpl(r'account {L4} has been credited with {AMT}', _cr),
  ],
  nameHints: const ['Dubai Islamic Bank', 'DIB'],
);

final SmsParser hsbcParser = SmsParser(
  'hsbc',
  [
    tpl(r'card ending {L4} was used for {AMT} at {M}'),
    tpl(r'{AMT} was spent on your card ending {L4} at {M}'),
    tpl(r'account ending {L4} was credited with {AMT}', _cr),
  ],
  nameHints: const ['HSBC'],
);

final SmsParser citiParser = SmsParser(
  'citi',
  [
    tpl(r'citi (?:credit |debit )?card ending {L4} was charged {AMT} at {M}'),
    tpl(r'payment of {AMT} was credited to your card ending {L4}', _cr),
  ],
  nameHints: const ['Citibank', 'Citi Alert'],
);

final SmsParser cbdParser = SmsParser(
  'cbd',
  [
    tpl(
      r'transaction of {AMT} done on your (?:credit|debit) card ending {L4} at {M}',
    ),
    tpl(r'{AMT} credited to your account ending {L4}', _cr),
  ],
  nameHints: const ['CBD', 'Commercial Bank of Dubai'],
);

final SmsParser alhilalParser = SmsParser(
  'alhilal',
  [
    // "Purchase of 129.00 AED at CARREFOUR MOE Dubai AE on 05-12-2026,
    // 18:22:09, card 3390. Limit: 6,410.25 AED." (amount first is turned
    // round before templates run).
    tpl(
      r'purchase of {AMT} at {M} on [\d\-/]{8,10},? (?:[\d:]{5,8},? )?card (?:ending (?:with )?)?{L4}',
    ),
  ],
  nameHints: const ['Al Hilal'],
);

/// Sharjah Islamic Bank and Standard Chartered: no house wording confirmed
/// yet (no public sample), so the shared wordings and the generic reader
/// apply, then on-device AI.
final SmsParser sibParser = SmsParser(
  'sib',
  const [],
  nameHints: const ['Sharjah Islamic Bank'],
);

/// Dubai First (FAB's card brand): shared wordings until a house wording is
/// confirmed.
final SmsParser dubaiFirstParser = SmsParser(
  'dubaifirst',
  const [],
  nameHints: const ['Dubai First'],
);

final SmsParser scbParser = SmsParser(
  'scb',
  const [],
  nameHints: const ['Standard Chartered'],
);

final SmsParser wioParser = SmsParser(
  'wio',
  [
    tpl(r'you paid {AMT} to {M} with (?:your )?wio card[^.]{0,12}?{L4}'),
    tpl(r'{AMT} spent at {M} with (?:your )?wio card[^.]{0,6}?{L4}'),
  ],
  nameHints: const ['Wio Bank'],
);

/// Smaller UAE banks, read by the shared wordings (#699).
final List<SmsParser> smallerBankParsers = [
  SmsParser('ajman', const [], nameHints: const ['Ajman Bank']),
  SmsParser('nbf', const [], nameHints: const ['National Bank of Fujairah']),
  SmsParser('uab', const [], nameHints: const ['United Arab Bank']),
  SmsParser(
    'cbi',
    const [],
    nameHints: const ['Commercial Bank International'],
  ),
];

/// All bank parsers in sniffing order.
final List<SmsParser> allBankParsers = [
  eibParser,
  livParser,
  enbdParser,
  adcbParser,
  adibParser,
  fabParser,
  mashreqParser,
  rakbankParser,
  dibParser,
  hsbcParser,
  citiParser,
  cbdParser,
  alhilalParser,
  sibParser,
  dubaiFirstParser,
  scbParser,
  wioParser,
  ...smallerBankParsers,
];

/// The default registry: twelve banks plus the generic fallback.
ParserRegistry buildDefaultRegistry() {
  final r = ParserRegistry(fallback: GenericParser());
  allBankParsers.forEach(r.register);
  r.register(TabbyParser());
  r.register(EMoneyWalletParser());
  // After every UAE bank: a UAE text that names an Indian bank is not one's.
  indianBankParsers.forEach(r.register);
  return r;
}

final ParserRegistry defaultParserRegistry = buildDefaultRegistry();
