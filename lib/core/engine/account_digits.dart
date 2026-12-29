/// Which account a bank message is about, when it names more than one:
/// "sent from XXX4417 to XXXX9045", "Paid from: Account XXX052001 Paid to:
/// Credit Card XXXX3346". The person's own side is the one that matters; the
/// other side is only a clue for pairing (#699, #704).
///
/// Pure Dart, no Flutter and no I/O.
library;

import 'institutions.dart' show institutions;
import 'types.dart';

/// A word for an account and its digits, masked any way a bank does it. The
/// last three or four digits count.
final _account = RegExp(
  r'(?:(?<![A-Za-z])(?<word>a\s?/\s?c|ac|acct?|acc|account|savings|nre|nro|bank|card|personal|current)(?:\b|(?=[xX*]+\d))\.?'
  r'(?:/(?:card|account))?'
  r'(?:\s*(?:no|number|num|debited|credited)\b\.?)?(?:\s*:)?(?:\s*(?:nre|nro|sb|savings|current)\b)*'
  r'(?:\s*(?:is\s+)?(?:ending|ends)(?:\s+(?:with|in))?)?\s*\(?'
  r'|\b(?<bare>to|from|in|into)\s*:?\s+(?=(?:[\dxX]{2,4}-)?\d{0,6}[xX*•]{2}))'
  r'(?:(?:[\dxX*•]{4}[ \-]?)?(?:[xX*•]{4}[ \-]?){2,3}|(?:[xX*•\d]{2,6}-){1,3}[xX*•]{2,}\d*?|\d{0,6}[xXN*•.#]+(?:\d{1,3}[xX*•]+)?[ \-]?\d*?|)'
  // An American Express card prints its last five.
  r'(?:\d(?=\d{4}(?!\d)))?'
  r'(?<d>\d{3,4})(?:(?<=[xX*]{2}\d{3})(?=-\d{1,3}(?![\d\w]))|(?<=[xX*]{2}\d{4})(?=[xX*]{1,3}(?![\w*]))|(?![\dxX*•]|[,.]\d|[/\-]\d))',
  caseSensitive: false,
);

/// The digits of the person's own account in [text]: where money left for a
/// debit, where it landed for a credit. [explicitOnly] asks for a debit that
/// says "from" or "debited" about it, and is null otherwise.
String? ownAccountDigits(
  String text,
  Direction direction, {
  bool explicitOnly = false,
}) {
  final t = text.replaceAll(RegExp(r'\s+'), ' ');
  // A loan account is what an instalment pays, not where it left.
  final accounts = [
    for (final a in _account.allMatches(t))
      if (!RegExp(
        r'\bloan\s+$',
        caseSensitive: false,
      ).hasMatch(t.substring(a.start < 8 ? 0 : a.start - 8, a.start)))
        a,
  ];
  bool after(RegExpMatch a, String words) => RegExp(
    '\\b(?:$words)\\s*:?\\s+(?:your\\s+)?(?:[\\w&]+\\s+){0,3}\$',
    caseSensitive: false,
  ).hasMatch(t.substring(a.start < 40 ? 0 : a.start - 40, a.start));
  bool bare(RegExpMatch a, String w) =>
      a.namedGroup('bare')?.toLowerCase() == w;
  if (direction == Direction.debit) {
    final from = accounts
        .where(
          (a) =>
              bare(a, 'from') ||
              // The nearest of "from" and "to" before it decides.
              (after(a, 'from') && !after(a, 'to')) ||
              (after(a, 'debit(?:ed)?') && !_isCard(a)) ||
              RegExp(r'debited', caseSensitive: false).hasMatch(a[0]!) ||
              // "Your AC No:XXXX3893 is debited with ... for PAYMENT TO FAB
              // CREDIT CARD XX5517".
              (!_isCard(a) && _isDebited.hasMatch(t.substring(a.end))),
        )
        .firstOrNull;
    if (from != null) return _digits(t, from);
    if (explicitOnly) return null;
    return _digits(
      t,
      accounts
              .where((a) => !bare(a, 'to') && !after(a, 'to|beneficiary'))
              .firstOrNull ??
          accounts.firstOrNull,
    );
  }
  // "returned by RAKBANK account 5096. AED 2,300 has been credited back to your
  // CBD account 2741".
  final credited = RegExp(
    r'\bcredited(?: back)? (?:to|in|into)\s*:?\s+(?:your )?(?:(?!by\b|from\b)[A-Za-z&]+ ){0,3}$',
    caseSensitive: false,
  );
  final into = accounts.where((a) {
    final before = t.substring(a.start < 60 ? 0 : a.start - 60, a.start);
    return credited.hasMatch(before) ||
        // "Credited to: XXXX4408": the word is part of the match.
        (a.namedGroup('bare') != null &&
            !bare(a, 'from') &&
            RegExp(
              r'\bcredited(?: back)? $',
              caseSensitive: false,
            ).hasMatch(before));
  });
  if (into.isNotEmpty) return _digits(t, into.first);
  if (explicitOnly) return null;
  return _digits(
    t,
    accounts
            .where(
              (a) =>
                  !bare(a, 'from') &&
                  !after(a, 'from|by|sender|remitter|linked to'),
            )
            .firstOrNull ??
        accounts.firstOrNull,
  );
}

final _isDebited = RegExp(
  r'^\s*(?:is|was|has been)\s+debited\b',
  caseSensitive: false,
);

final _maskedNumber = RegExp(
  r'(?<![\w*•])(?:\d{1,6}|[Xx*•]{4}(?=[ \-]))(?:[ \-]?[\dXx*•]{1,8}){0,4}?[ \-]?[Xx*•]{2,12}[ \-]?(?:[Xx*•]{2,8}[ \-])?(\d{4})(?![\dXx*•])',
);

/// "101-XXX-5520", "4567 12XX XXXX 8093", "0127-XXXX-4408" as "XXXX5520": the
/// digits before the mask are the branch or the card's maker, never the
/// account's own last four.
String tidyMasks(String text) => text.replaceAllMapped(
  _maskedNumber,
  // "5268********9273" already reads right, and its shape says card.
  (m) => m[0]!.contains(RegExp(r'[ \-]')) ? 'XXXX${m[1]}' : m[0]!,
);

final _payee = RegExp(
  r'\bto\s+(?!your\b)[^.;:]{2,70}?\(?(?:[^().;]{0,40}?\b(?:iban|a/c|acct?|account)\b[^().;\d]{0,12}?)(?:ending |no\.? |[xX*•]+)?(\d{4})\)'
  r'|\b(?:to\s+(?!your\b)|beneficiary\s*:\s*)[A-Za-z][A-Za-z .\x27]{2,50}?,\s*[A-Za-z& ]{2,30}?\s?[xX*•]{2,}(\d{4})(?!\d)',
  caseSensitive: false,
);

/// "Beneficiary account XXXX2097", "Beneficiary: A NAME Bank: ICICI Bank Ltd,
/// account ending 3318".
final _payeeField = RegExp(
  r'\bbeneficiary (?:account|a/c|iban)(?: (?:no\.?|number))?\s*:?\s*[A-Z0-9*•]*?(\d{4})(?!\d)'
  r'|\bbeneficiary\s*:[^.;]{2,60}?\bbank\s*:[^:;]{2,50}?\b(?:account|a/c)(?: ending| no\.?)? [xX*•]*(\d{4})(?!\d)',
  caseSensitive: false,
);

/// The digits of the account money was sent to, given in brackets after the
/// payee: "to OMAR HADDAD (IBAN ending 9917)".
String? payeeDigits(String text) {
  final t = text.replaceAll(RegExp(r'\s+'), ' ');
  final m = _payee.firstMatch(t) ?? _payeeField.firstMatch(t);
  return m?.group(1) ?? m?.group(2);
}

/// The digits of [a], or the clearer ones right after it: "A/C 024-XXX631-0
/// ending 6310".
String? _digits(String t, RegExpMatch? a) {
  if (a == null) return null;
  final again = RegExp(
    r'^[\dxX*•\-]*\s*\(?(?:ending(?: with| in)?\s*|[xX*•]{2,})(\d{4})(?!\d)',
    caseSensitive: false,
  ).firstMatch(t.substring(a.end));
  return again?[1] ?? a.namedGroup('d');
}

final _debitCard = RegExp(r'\bdebit card\b', caseSensitive: false);

/// The digits of the account behind a debit card, when the text names both
/// ("Debit Card ending 5178. A/C ending 6092"). Null otherwise.
String? accountBehindDebitCard(String text) {
  if (_creditCard.hasMatch(text)) return null;
  final all = _account.allMatches(text.replaceAll(RegExp(r'\s+'), ' '));
  if (!all.any(_isCard) && !_debitCard.hasMatch(text)) return null;
  for (final a in all) {
    if (a.namedGroup('word') != null && !_isCard(a)) return a.namedGroup('d');
  }
  return null;
}

final _creditCard = RegExp(
  r'\b(?:credit|covered|charge|cr\.?|cc)\s*card\b|\bcard (?:payment|settlement|bill)\b',
  caseSensitive: false,
);

bool _isCard(RegExpMatch a) => a.namedGroup('word')?.toLowerCase() == 'card';

/// "AED 2,000.00 has been transferred from your account ending 5678 to your
/// account ending 9012": one message, both of the person's accounts (#704).
class OwnTransferNotice {
  const OwnTransferNotice({
    required this.amountMinor,
    required this.currency,
    required this.fromDigits,
    required this.toDigits,
    this.arrivedMinor,
    this.arrivedCurrency,
  });
  final int amountMinor;
  final String currency, fromDigits, toDigits;

  /// What reached the other account when it is in another currency.
  final int? arrivedMinor;
  final String? arrivedCurrency;
}

/// "Your transfer between your own accounts was successful. From: XXXX7719
/// (AED) Amount debited: AED 7,350.00 To: XXXX7727 (USD) Amount credited: USD
/// 2,000.00".
final _bothAmounts = RegExp(
  r'\bbetween your (?:own )?accounts\b[\s\S]*?\bfrom(?: account)?\s*:?\s[^:]{0,24}?(?<f>\d{4})(?![\dXx*])[\s\S]{0,40}?\bamount debited\s*:\s*(?<c>[A-Z]{3}) ?(?<a>\d[\d,]*\.\d\d)[\s\S]{0,20}?\bto(?: account)?\s*:?\s[^:]{0,24}?(?<t>\d{4})(?![\dXx*])[\s\S]{0,40}?\bamount credited\s*:\s*(?<c2>[A-Z]{3}) ?(?<a2>\d[\d,]*\.\d\d)',
  caseSensitive: false,
);

/// "AED 2,166.00 out of your current account •• 4590 EUR 500.00 into your euro
/// account •• 4608".
final _exchanged = RegExp(
  r'\b(?<c>[A-Z]{3}) ?(?<a>\d[\d,]*\.\d\d) (?:out of|(?:debited )?from) (?:your |account )[^.:]{0,40}?(?<f>\d{4})(?!\d)[\s\S]{0,20}?\b(?<c2>[A-Z]{3}) ?(?<a2>\d[\d,]*\.\d\d) (?:credited )?(?:in)?to (?:your |account )[^.:]{0,40}?(?<t>\d{4})(?!\d)',
  caseSensitive: false,
);

/// "You converted AED 2,150.00 to EUR 500.00. From your account ending 6673 to
/// your account ending 6681".
final _converted = RegExp(
  r'\byou (?:converted|exchanged) (?<c>[A-Z]{3}) ?(?<a>\d[\d,]*\.\d\d) (?:in)?to (?<c2>[A-Z]{3}) ?(?<a2>\d[\d,]*\.\d\d)[\s\S]{0,10}?\bfrom your [^.:]{0,30}?(?<f>\d{4})(?!\d) to your [^.:]{0,30}?(?<t>\d{4})(?!\d)',
  caseSensitive: false,
);

final _bothOwn = RegExp(
  r'\bfrom\s+(?:your\s+)?(?<f>[^.;]{0,60}?\d{3,4})(?![\dXx*])\s*,?\s*to\s+your\s+(?<t>[^.;]{0,60}?\d{3,4})(?![\dXx*])'
  r'|\bbetween\s+your\s+(?:own\s+)?(?<f2>[^.;]{0,50}?\d{3,4})(?!\d)\s+and\s+(?<t2>[^.;]{0,50}?\d{3,4})(?!\d)',
  caseSensitive: false,
);
final _amount = RegExp(
  r'(?<![A-Za-z])(AED|Dhs?\.?|INR|Rs\.?|₹|USD|EUR|GBP|SAR)\s*(\d[\d,]*(?:\.\d{1,2})?)',
  caseSensitive: false,
);
final _done = RegExp(
  r'\b(?:(?:has been|was|is|have been)\s+(?:successfully\s+)?(?:transferred|completed|processed|credited|successful|done|complete)|moved|transferred|transfer done|transfer receipt|completed|successful(?:ly)?)\b',
  caseSensitive: false,
);
final _notDone = RegExp(
  r'\b(?:will be|scheduled|failed|declined|unsuccessful|not (?:been )?(?:processed|completed|successful)|cancell?ed|rejected|could not|insufficient|returned|credited back|request(?:ed)? to)\b',
  caseSensitive: false,
);

/// Null unless the message is one finished transfer between two accounts of
/// the person's, neither of them a card, with one amount.
OwnTransferNotice? parseOwnTransferNotice(String text) {
  final t = text
      .replaceAll(RegExp(r'\s+'), ' ')
      // "your acc. no. XXX297001": no sentence ends there.
      .replaceAllMapped(
        RegExp(r'\b(acct?|a/c|no)\.(?= )', caseSensitive: false),
        (m) => m[1]!,
      )
      .trim();
  final conv = _converted.firstMatch(t);
  final two = conv ?? _bothAmounts.firstMatch(t) ?? _exchanged.firstMatch(t);
  if (two != null &&
      (conv != null || _done.hasMatch(t)) &&
      !_notDone.hasMatch(t)) {
    return OwnTransferNotice(
      amountMinor: parseMinorUnits(two.namedGroup('a')!)!,
      currency: two.namedGroup('c')!.toUpperCase(),
      fromDigits: two.namedGroup('f')!,
      toDigits: two.namedGroup('t')!,
      arrivedMinor: parseMinorUnits(two.namedGroup('a2')!),
      arrivedCurrency: two.namedGroup('c2')!.toUpperCase(),
    );
  }
  final m = _bothOwn.firstMatch(t);
  if (m == null || !_done.hasMatch(t) || _notDone.hasMatch(t)) return null;
  final f = m.namedGroup('f') ?? m.namedGroup('f2')!;
  final to = m.namedGroup('t') ?? m.namedGroup('t2')!;
  if (RegExp(r'\bcard\b', caseSensitive: false).hasMatch('$f $to')) return null;
  String tail(String s) => RegExp(r'\d{3,4}$').firstMatch(s)![0]!;
  final a = _amount.firstMatch(t);
  if (a == null) return null;
  final minor = parseMinorUnits(a[2]!);
  if (minor == null || minor <= 0) return null;
  // "to your beneficiary RAVI KUMAR account 9012" is not to the person. Only
  // words for an account, a bank or a mask may stand before the digits.
  if (!_onlyAccountWords(f) || !_onlyAccountWords(to)) return null;
  final fd = tail(f), td = tail(to);
  if (fd == td) return null;
  final c = a[1]!.toUpperCase().replaceAll('.', '');
  return OwnTransferNotice(
    amountMinor: minor,
    currency: c.startsWith('DH')
        ? 'AED'
        : (c == 'RS' || c == '₹')
        ? 'INR'
        : c,
    fromDigits: fd,
    toDigits: td,
  );
}

/// The same laid out for a transfer to a named payee: "Debited from your
/// account: XXXX6620 Amount debited: AED 1,500.00 Credited to: NOOR DEMO, HDFC
/// Bank, account XXXX4471 Amount credited: INR 36,435.00". Whether both are the
/// person's is for the caller to settle.
OwnTransferNotice? parseTwoAmountForm(String text) {
  final t = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  final m = RegExp(
    r'\bdebited from\b[^:]{0,20}:\s*[\dXx*•]*?(?<f>\d{4})(?![\dXx*]) amount debited\s*:\s*(?<c>[A-Z]{3}) ?(?<a>\d[\d,]*\.\d\d)[\s\S]{0,20}?\bcredited to\s*:[^:]{0,90}?(?<t>\d{4})(?![\dXx*]) amount credited\s*:\s*(?<c2>[A-Z]{3}) ?(?<a2>\d[\d,]*\.\d\d)',
    caseSensitive: false,
  ).firstMatch(t);
  if (_notDone.hasMatch(t)) return null;
  final sbi = _debitedAndCredited.firstMatch(t);
  if (sbi != null) {
    return OwnTransferNotice(
      amountMinor: parseMinorUnits(sbi.namedGroup('a')!)!,
      currency: 'INR',
      fromDigits: sbi.namedGroup('f')!,
      toDigits: sbi.namedGroup('t')!,
    );
  }
  if (!_done.hasMatch(t)) return null;
  if (m == null) return _labelledEnds(t);
  return OwnTransferNotice(
    amountMinor: parseMinorUnits(m.namedGroup('a')!)!,
    currency: m.namedGroup('c')!.toUpperCase(),
    fromDigits: m.namedGroup('f')!,
    toDigits: m.namedGroup('t')!,
    arrivedMinor: parseMinorUnits(m.namedGroup('a2')!),
    arrivedCurrency: m.namedGroup('c2')!.toUpperCase(),
  );
}

/// "your A/C XXXXX4405 is debited by Rs 60,000.00 on 10/12/26 and A/C
/// XXXXX9718 is credited".
final _debitedAndCredited = RegExp(
  r'\ba/c [xX*]*(?<f>\d{4}) (?:is |has been )?debited (?:by|with|for) (?:Rs\.?|INR) ?(?<a>\d[\d,]*(?:\.\d\d)?)[^.]{0,30}? and a/c [xX*]*(?<t>\d{4}) (?:is |has been )?credited\b',
  caseSensitive: false,
);

/// The same fields in any order and under any bank's labels: "From: ***-***4478
/// Amount debited: AED 6,000.00 To: ..., account ending 0963 Amount credited:
/// INR 145,920.00", "Transaction amount: INR 18,000.00 Debited from: A/c no.
/// XX2874 Credited to: ..., A/c no. XX9920".
OwnTransferNotice? _labelledEnds(String t) {
  final f = _fromField.firstMatch(t), to = _toField.firstMatch(t);
  if (f == null || to == null || f[1] == to[1]) return null;
  if (RegExp(r'\bcard\b', caseSensitive: false).hasMatch('${f[0]} ${to[0]}')) {
    return null;
  }
  ({int minor, String currency})? one(RegExp re) {
    final m = re.firstMatch(t);
    final minor = m == null ? null : parseMinorUnits(m[2]!);
    return minor == null || minor <= 0
        ? null
        : (minor: minor, currency: m![1]!.toUpperCase());
  }

  final left = one(_leftField) ?? one(_movedField);
  final came = one(_cameField);
  if (left == null) return null;
  // A rate with no figure for what arrived: that side is not known.
  if (came == null && _aRate.hasMatch(t)) return null;
  return OwnTransferNotice(
    amountMinor: left.minor,
    currency: left.currency,
    fromDigits: f[1]!,
    toDigits: to[1]!,
    arrivedMinor: came?.minor,
    arrivedCurrency: came?.currency,
  );
}

final _fromField = RegExp(
  r'\b(?:(?:debited )?from(?: account)?|debit(?:ed)? (?:a/c|account))\s*:\s*(?:(?:your |current |savings )?(?:a/c|account|acct)\b\.?(?: ?no\b\.?)?(?: ending)?\s*)?[\dXx*•·\- ]*?(\d{4})(?![\dXx*])',
  caseSensitive: false,
);
final _toField = RegExp(
  r'\b(?:(?:credited )?to(?: account)?|credit(?:ed)? (?:a/c|account))\s*:[^:]{0,90}?(\d{4})(?![\dXx*])',
  caseSensitive: false,
);
final _leftField = RegExp(
  r'\b(?:sent|amount debited|debit(?:ed)? amount)\s*:\s*([A-Z]{3}) ?(\d[\d,]*\.\d\d)',
  caseSensitive: false,
);
final _cameField = RegExp(
  r'\b(?:amount credited|(?:beneficiary|recipient) (?:receives|gets)|receive amount|credit(?:ed)? amount)\s*:\s*([A-Z]{3}) ?(\d[\d,]*\.\d\d)',
  caseSensitive: false,
);
final _movedField = RegExp(
  r'(?<!available )\b(?:(?:transaction|transfer|payment) )?amount\s*:\s*([A-Z]{3}) ?(\d[\d,]*\.\d\d)',
  caseSensitive: false,
);
final _aRate = RegExp(r'\b(?:exchange )?rate\b', caseSensitive: false);

const _accountWords = {
  'own', 'other', 'another', 'second', 'linked', 'new', 'savings', 'saving', //
  'saver', 'current', 'salary', 'nre', 'nro', 'nri', 'account', 'accounts',
  'acct', 'acc', 'ac', 'a', 'c', 'no', 'number', 'ending', 'ends', 'with',
  'in', 'to', 'your', 'the', 'bank', 'sb', 'sa', 'ca', 'joint', 'goal',
  'space', 'pot', 'personal', 'deposit', 'ppf', 'islamic', 'national',
  'first', 'of', 'india', 'plus', 'neo', 'isave', 'aed', 'inr', 'usd', 'iban',
};
bool _onlyAccountWords(String s) {
  final rest = s
      .replaceAll(RegExp(r'[xX*•#]*[xX*•#\d]{2,}|\b[A-Z]{2}\d{2}\S*'), ' ')
      .toLowerCase()
      .split(RegExp(r'[^a-z&]+'))
      .where((w) => w.isNotEmpty && !_accountWords.contains(w))
      .toList();
  return rest.every(_bankWords.contains);
}

/// The words bank names are made of.
final _bankWords = {
  for (final i in institutions.all)
    for (final n in [i.key, i.name, ...i.aliases])
      ...n.toLowerCase().split(RegExp(r'[^a-z&]+')),
  'hdfc', 'icici', 'sbi', 'axis', 'kotak', 'mahindra', 'idfc', 'federal', //
  'indusind', 'pnb', 'punjab', 'baroda', 'canara', 'yes', 'union', 'au',
  'small', 'finance', 'rbl', 'idbi', 'south', 'indian', 'karnataka', 'state',
  'boi', 'bob', 'dbs',
};
