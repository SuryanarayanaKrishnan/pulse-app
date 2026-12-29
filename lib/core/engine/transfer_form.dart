/// A transfer or card payment confirmation laid out as a form, one field after
/// another and often with no colons: "Transfer type Local From account
/// ****5678 ... Beneficiary account RAVI KUMAR ****9012 Transfer amount INR
/// 20,000.00 Debit amount AED 842.40 Status Success".
///
/// Sentence rules misread these: the rate and the fee are amounts too, and the
/// only sentences are about the request. The labels say everything, so they
/// are read first (#706).
///
/// Pure Dart, no Flutter and no I/O.
library;

import 'account_digits.dart' show tidyMasks;
import 'alert_fields.dart' show currencyCode;
import 'owner_name.dart';
import 'types.dart';

class TransferForm {
  const TransferForm({
    required this.amountMinor,
    required this.currency,
    required this.fromDigits,
    required this.toDigits,
    required this.toName,
    required this.toCard,
  });

  /// What left the account.
  final int amountMinor;
  final String currency, fromDigits, toDigits;
  final String? toName;

  /// The other end is a credit card: this pays its bill.
  final bool toCard;
}

const _mask = r'[*xX•]{2,}\s?';
final _from = RegExp(
  r'\bfrom(?:\s+(?:account|a/c|acct|acc))?(?:\s+(?:no\.?|number))?\s*:?\s*'
  '$_mask'
  r'\d{0,4}?(?<d>\d{4})(?!\d)',
  caseSensitive: false,
);
final _to = RegExp(
  r'\b(?:to|beneficiary)(?<kind>(?:\s+(?:own|other|another|beneficiary|account|a/c|acct|credit|covered|card))*)(?:\s+(?:no\.?|number|name))?\s*:?\s*'
  r'(?<name>[^*•:|]{0,60}?)\s*\|?\s*'
  '$_mask'
  r'\d{0,4}?(?<d>\d{4})(?!\d)',
  caseSensitive: false,
);
const _ccy =
    r'AED|Dhs?|INR|Rs|USD|EUR|GBP|SAR|QAR|KWD|OMR|BHD|CAD|AUD|SGD|PKR|PHP|EGP|LKR';
final _left = RegExp(
  '\\b(?:amount (?:to be |being )?(?:debited|deducted)|(?:total )?debit(?:ed)? amount|total (?:amount )?(?:debited|deducted))\\s*:?\\s*(?<c>$_ccy)\\.?\\s?(?<n>\\d[\\d,]*(?:\\.\\d{1,2})?)',
  caseSensitive: false,
);
final _amount = RegExp(
  '\\b(?:transfer |payment |transaction )?amount\\s*:?\\s*(?:(?<c>$_ccy)\\.?\\s?)?(?<n>\\d[\\d,]*(?:\\.\\d{1,2})?)(?!\\s?%)',
  caseSensitive: false,
);
final _done = RegExp(
  r'\b(?:was|is|has been|have been) (?:processed |completed |executed |initiated )?success(?:ful(?:ly)?)?\b|\b(?:processed|completed|executed|initiated) successfully\b|\bsuccessfully (?:processed|completed|executed|initiated|sent)\b|\btransfer (?:is|was|has been) completed?\b|\bended with success\b|\bstatus\s*:?\s*(?:success(?:ful)?|completed|processed|executed|initiated)\b',
  caseSensitive: false,
);
final _undone = RegExp(
  r'\b(?:fail(?:ed|ure)|reject(?:ed|ion)|declined|unsuccessful|cancell?ed|could not|unable|not (?:been )?(?:processed|completed|successful)|pending|awaiting|on hold|scheduled|future dated|reversed|returned)\b',
  caseSensitive: false,
);

/// Money that leaves the country: a fee may be added to what was asked for.
bool sendsAbroad(String text) => _abroad.hasMatch(text);
final _abroad = RegExp(
  r'\b(?:international|overseas|swift|telegraphic|remit(?:tance)?|charges (?:&|and) vat|tt outward|(?:send|transfer of) (?:gbp|usd|eur|inr|pkr|php|sar) ?\d)'
  r'|\((?:gbp|usd|eur|inr|pkr|php|lkr|bdt|npr|egp) ?\d',
  caseSensitive: false,
);

final _cardPayment = RegExp(
  r'\bcredit card payment (?:was|is|has been|request)\b',
  caseSensitive: false,
);

/// "Your credit card payment of AED 615.00 to FAB card ending 3349 is
/// successful": told by the bank that paid, which names no account.
final _paidCardSaid = RegExp(
  r'\bcredit card (?:bill )?payment of [A-Z]{3} ?[\d,.]+ (?:to|for|towards) (?:your )?(?:[\w&]+ ){0,4}?card (?:ending |no\.? |number )?(?:with |in )?[xX*•]*(?<d>\d{4})\b[^.]{0,20}?\b(?:is|was|has been) (?:success|processed|completed|initiated)',
  caseSensitive: false,
);
final _namedFrom = RegExp(
  r'\bfrom (?:your )?(?:[a-z]+ ){0,2}?(?:account|a/c|acct)\b',
  caseSensitive: false,
);
final _paidCard = RegExp(
  r'\bcard (?:number|no\.?)\s*:?\s*'
  '$_mask'
  r'\d{0,4}?(?<d>\d{4})(?!\d)',
  caseSensitive: false,
);

/// The card a payment went to, when the message is about paying it and names
/// no paying account: "Your credit card payment has been initiated ... Card
/// number: ****5108". Those digits are never the account the money left.
String? paidCardDigits(String text) {
  final t = tidyMasks(text.replaceAll(RegExp(r'\s+'), ' '));
  final said = _paidCardSaid.firstMatch(t);
  if (said != null && !_from.hasMatch(t) && !_namedFrom.hasMatch(t)) {
    return said.namedGroup('d');
  }
  if (!_cardPayment.hasMatch(t) || _from.hasMatch(t)) return null;
  return _paidCard.firstMatch(t)?.namedGroup('d');
}

/// The bank greets the person by the same full name as the payee: the money
/// went to an account of their own somewhere else, in Pulse or not. One name
/// alone is no proof.
bool sentToOwnName(String text) {
  final to = parseTransferForm(text)?.toName;
  final me = greetedName(text);
  if (to == null || me == null) return false;
  String sorted(String s) =>
      (s.toLowerCase().split(RegExp('[^a-z]+'))
            ..removeWhere((w) => w.length < 2)
            ..sort())
          .join(' ');
  return sorted(to) == sorted(me);
}

/// "Your transfer of AED 500 to RAVI was successful": the same news as a form,
/// said in a sentence.
final _carriedOut = RegExp(
  r'\b(?:[a-z]*transfer|payment|[a-z]*remit(?:tance)?)(?: request| instruction| order)?\b(?:[^.]|\.(?=\d)){0,120}?\b(?:success(?:ful|fully)?|processed|completed|executed|initiated|submitted|on its way)\b',
  caseSensitive: false,
);
final _atShop = RegExp(
  r'\b(?:purchase|spent|pos|merchant|refund(?:ed)?|received|credited)\b',
  caseSensitive: false,
);

final _booked = RegExp(
  r'\b(?:is|was|has been|have been) debited\b|\bdebited (?:from|with|by|for)\b'
  r'|^\s*debit\b(?! card)|\b(?:a )?debit transaction\b|\bdebit alert\b|\bdebit account [xX*]{2,}\d|\b(?:has|just) left your\b|\btransfer out\b',
  caseSensitive: false,
);

/// "Amount: AED 2,800.00 Debited from: XXXX8163 Paid to: LEENA DEMO": laid out
/// field by field, so it is the confirmation, though it says "debited".
final _askedAsForm = RegExp(
  r'^(?=[\s\S]*\bamount(?: (?:debited|remitted|sent))?\s*:\s*[A-Z]{3} ?\d)(?=[\s\S]*\b(?:beneficiary|paid to|payee|recipient)(?: name)?\s*:\s*[A-Za-z])(?=[\s\S]*\b(?:transfer|remittance|payment)\b)',
  caseSensitive: false,
);

/// A bank often tells one transfer twice by the same channel: first what the
/// person asked for, then the account's own debit minutes or hours later.
enum MoveNotice {
  /// "Your transfer request was successful": what was asked for.
  request,

  /// "Your account is debited with": what left.
  alert;

  String get tag => switch (this) {
    request => 'told_request',
    alert => 'told_alert',
  };

  MoveNotice get other => this == request ? alert : request;

  static MoveNotice? of(String text) =>
      parseTransferForm(text) != null ||
          paidCardDigits(text) != null ||
          _askedAsForm.hasMatch(text)
      ? request
      : _booked.hasMatch(text)
      ? alert
      : _carriedOut.hasMatch(text) && !_atShop.hasMatch(text)
      ? request
      : null;
}

/// How long after the request the account's debit may come, and the little it
/// may seem to come before it.
const noticeLag = Duration(hours: 26);
const noticeEarly = Duration(minutes: 15);

/// Whether a debit of [alert] can be the request for [asked] with the bank's
/// fee added. A fee is small, and only money sent abroad carries one.
bool withTransferFee(int asked, int alert, {required bool abroad}) =>
    alert == asked ||
    (abroad && alert > asked && alert - asked <= 5000 + asked * 2 ~/ 100);

/// Null unless the text names both ends by their digits, a labelled amount and
/// a result that is not a failure. [homeCurrency] is used when the form prints
/// a bare figure.
TransferForm? parseTransferForm(String text, {String homeCurrency = 'AED'}) {
  final t = tidyMasks(text.replaceAll(RegExp(r'\s+'), ' '));
  final f = _from.firstMatch(t);
  if (f == null || !_done.hasMatch(t) || _undone.hasMatch(t)) return null;
  final to = _to.allMatches(t, f.end).firstOrNull;
  if (to == null) return null;
  final a = _left.firstMatch(t) ?? _amount.firstMatch(t);
  if (a == null) return null;
  final minor = parseMinorUnits(a.namedGroup('n')!);
  if (minor == null || minor <= 0) return null;
  final c = a.namedGroup('c');
  final name = to.namedGroup('name')!.trim();
  final said = '${to.namedGroup('kind')} $name';
  return TransferForm(
    amountMinor: minor,
    currency: c == null ? homeCurrency : currencyCode(c),
    fromDigits: f.namedGroup('d')!,
    toDigits: to.namedGroup('d')!,
    toName: name.length < 2 || !RegExp('[A-Za-z]{2}').hasMatch(name)
        ? null
        : name,
    toCard:
        RegExp(r'\bcard\b', caseSensitive: false).hasMatch(said) ||
        _cardPayment.hasMatch(t),
  );
}
