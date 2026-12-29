/// What the fields and the plain statements of a bank alert say, whatever the
/// bank's template is (#699): "Total Debit Amount: AED 10,026.25", "Debit
/// account: ...", "has just arrived in your account". A template or a keyword
/// guess is corrected by these, never the other way round.
///
/// Pure Dart, no Flutter and no I/O.
library;

import 'types.dart';

const _ccy =
    r'AED|Dhs?|INR|Rs|₹|USD|EUR|GBP|SAR|QAR|KWD|OMR|BHD|SGD|CAD|AUD|CHF|JPY';
final _figure = RegExp(
  '(?<![A-Za-z])(?<c>$_ccy)\\.?\\s?(?<n>\\d[\\d,]*(?:\\.\\d{1,2})?)',
  caseSensitive: false,
);

/// The whole of what left, fee and all.
final _total = RegExp(
  r'\btotal (?:cost|amount(?! due| payable| outstanding)|(?:amount )?(?:debit(?:ed)?|deducted|charged|paid)(?: from (?:your )?(?:account|a/c|card)[^:.]{0,20})?)(?: amount)?(?: \([^)]{0,20}\))?\s*:?\s*$',
  caseSensitive: false,
);

/// The figure the account itself moved by, beside one in another currency.
final _bookedOut = RegExp(
  r'\b(?:amount (?:debited|deducted)|(?:debit|debited|settlement|billed|billing) amount|equivalent (?:debited|deducted)|amount billed(?: including [a-z ]{0,40})?)(?: \([^)]{0,20}\))?\s*:?\s*$',
  caseSensitive: false,
);
final _bookedIn = RegExp(
  r'\b(?:amount credited|(?:credit|credited) amount)(?: \([^)]{0,20}\))?\s*:?\s*$',
  caseSensitive: false,
);

final _homeBeside = RegExp(
  r'\b(?:USD|EUR|GBP|SAR|QAR|KWD|OMR|BHD|SGD|CAD|AUD|CHF|JPY)\s?[\d,]+(?:\.\d{1,2})?\s?\((?:equivalent to |approx\.? |= ?)?(?<c>AED|INR|Rs)\.?\s?(?<n>\d[\d,]*(?:\.\d{1,2})?)(?: [a-z. ]{0,30})?\)',
  caseSensitive: false,
);

final _dirhams = RegExp(
  r'\b(?:AED|Dhs?)\s?[.:]?\s?(?:equivalent\s*:?\s?(?:of )?)?(?<n>\d[\d,]*(?:\.\d{1,2})?)',
  caseSensitive: false,
);

/// "Exchange rate GBP 1 = AED 4.8890".
final _aRate = RegExp(
  r'(?:\b1(?:\.0+)?\s*(?:[A-Z]{3}\s*)?=|\b[A-Z]{3}\s*1(?:\.0+)?\s*=|\brate\b[^\d]{0,12})\s*$',
  caseSensitive: false,
);
final _otherDirhams = RegExp(
  r'\b(?:bal(?:ance)?|limit|available|avail|avl|outstanding|due|minimum|charges?|fees?|vat|tax|above|over|exceeding|up to|worth|have)\b[^\d]{0,24}$|(?:الحد|الرصيد|المتاح|المتوفر)[^\d]{0,24}$',
  caseSensitive: false,
);

final _billed = RegExp(
  r'\b(?:on your statement is|equivalent billed[^.]{0,70}? is|this is|that is|equals|equal to|equivalent(?: to)?|billed|charged)\s*:?\s+(?:AED|Dhs?)\.?\s?(?<n>\d[\d,]*(?:\.\d{1,2})?)',
  caseSensitive: false,
);

/// The dirhams a line of its own puts on another currency: "This is AED 60.53
/// on your statement".
int? billedAmount(String text) {
  final m = _billed.firstMatch(text.replaceAll(RegExp(r'\s+'), ' '));
  return m == null ? null : parseMinorUnits(m.namedGroup('n')!);
}

/// The dirhams an alert in another currency says it came to, leaving out
/// balances, limits and fees. Null when it names none.
int? homeAmount(String text) {
  final t = text.replaceAll(RegExp(r'\s+'), ' ');
  for (final m in _dirhams.allMatches(t)) {
    final before = t.substring(m.start < 40 ? 0 : m.start - 40, m.start);
    if (_otherDirhams.hasMatch(before) || _aRate.hasMatch(before)) continue;
    final minor = parseMinorUnits(m.namedGroup('n')!);
    if (minor != null && minor > 0) return minor;
  }
  return null;
}

String currencyCode(String s) {
  final u = s.toUpperCase().replaceAll('.', '');
  return switch (u) {
    'RS' || '₹' => 'INR',
    'DH' || 'DHS' => 'AED',
    _ => u,
  };
}

/// The amount a label names as the one that moved, or null when no label
/// does.
({int minor, String currency})? labelledAmount(
  String text,
  Direction direction,
) {
  final t = text.replaceAll(RegExp(r'\s+'), ' ');
  final out = direction == Direction.debit;
  final label = out ? _bookedOut : _bookedIn;
  ({int minor, String currency})? booked;
  // "GBP 265.00 (AED 1,310.55)": what the account pays is in the brackets.
  final beside = _homeBeside.firstMatch(t);
  if (beside != null) {
    final minor = parseMinorUnits(beside.namedGroup('n')!);
    if (minor != null && minor > 0) {
      booked = (minor: minor, currency: currencyCode(beside.namedGroup('c')!));
    }
  }
  for (final m in _figure.allMatches(t)) {
    final before = t.substring(m.start < 80 ? 0 : m.start - 80, m.start);
    final total = out && _total.hasMatch(before);
    if (!total && (booked != null || !label.hasMatch(before))) continue;
    final minor = parseMinorUnits(m.namedGroup('n')!);
    if (minor == null || minor <= 0) continue;
    final hit = (minor: minor, currency: currencyCode(m.namedGroup('c')!));
    if (total) return hit;
    booked = hit;
  }
  return booked;
}

final _type = RegExp(
  r'(?<!card )(?<!account )(?<!a/c )\b(?:transaction |txn )?type\s*:\s*(credit|debit)\b(?! card)',
  caseSensitive: false,
);
final _cameIn = RegExp(
  r'\byou got paid\b|\bsent [A-Z]{3} ?[\d,.]+ to your\b'
  r'|\b(?:has|have) (?:just |now )?(?:arrived|landed)\b|\bjust (?:arrived|landed|came in)\b'
  r'|\b(?:has been|have been|was|were|is|just) credited (?:(?:to|in|into) (?:your|ur)|with|by|on)\b'
  r'|\bcredit transaction\b|\bcredited to your\b|\btransferred to your (?:account|a/c)\b'
  r'|\brefunded\b(?:[^.]|\.(?=\d)){0,40}?\b(?:to|on) your\b',
  caseSensitive: false,
);
final _wentOut = RegExp(
  r'\b(?:debited|deducted|withdrawn|withdrew|spent|charged|purchase|recovered)\b'
  r'|\b(?:paid|sent|transferred|moved|transfer|payment|processed)\b(?:[^.]|\.(?=\d)){0,90}?\bfrom (?:your|account|a/c)\b'
  r'|\bpaid from\b|\bfrom your\b|\byou(?:\x27ve|’ve| have)? (?:sent|paid|spent|moved|transferred)\b|\bdebit account\b',
  caseSensitive: false,
);

/// Said about the person's own account or card, so it settles the matter even
/// where the message also names what it came from.
final _surelyIn = RegExp(
  r'^\s*credit (?:alert|notification|advice)\b|^\s*credit\s*:\s*[a-z]{3} ?\d|\ba credit of [a-z]{3} ?[\d,.]+ (?:was|has|is)\b'
  r'|\bpaid you [a-z]{3} ?\d|\byou.ve been paid\b|\baccount\b[^.]{0,16}? was topped up with\b'
  r'|\bcard\b[^.]{0,30}? (?:got|received) a payment of\b'
  r'|\bthank you for your payment\b(?=[\s\S]*\bcard\b)(?![\s\S]*\b(?:from|debit(?:ed)? account|account ending)\b)'
  r'|\bpayment of (?:[a-z]{3}|rs\.?) ?[\d,.]+ (?:was |has been )?received (?:for|towards|on|against)\b[^.]{0,30}?\bcard\b'
  r'|(?:^|[:.] ?)credit of [a-z]{3} ?[\d,.]+ (?:on|to|in|into) (?:your )?(?:a/c|account)\b'
  r'|\bmoney in(?:to your\b|\s*:)|\bincoming transfer\b|\bcredited account\s*:'
  r'|\bis (?:now )?in your (?:[\w&]+ ){0,4}(?:account|a/c)\b|\byour\b[^.]{0,40}?\b(?:account|a/c)\b[^.]{0,24}? received [a-z]{3} ?\d'
  r'|\bwe(?:[\x27’]ve| have) credited\b|\bcredited back to your\b|\b(?:was|has been) returned to your (?:account|a/c)\b'
  r'|\bthank you for (?:your|the) payment of (?:[a-z]{3}|rs\.?) ?[\d,.]+ (?:to|towards|for)\b(?![^.]*\bfrom\b)[^.]{0,40}?\bcard\b',
  caseSensitive: false,
);

/// HSBC writes the sign after the figure: "AED 581.50-. Your available balance".
final _signAfter = RegExp(
  r'^from hsbc\b(?:(?!balance)[\s\S])*?\b[a-z]{3} ?[\d,]+\.\d\d([+\-])(?=[\s.]|$)',
  caseSensitive: false,
);

final _mySend = RegExp(
  r'\byour (?:funds? )?(?:transfer|payment|remittance)\b(?:[^.]|\.(?=\d)){0,60}? to (?!your\b)',
  caseSensitive: false,
);

/// Which way the money went when the text says so outright and nothing in it
/// says the opposite. Null leaves the reader's own answer.
Direction? statedDirection(String text) {
  final f = _type.firstMatch(text);
  if (f != null) {
    return f[1]!.toLowerCase() == 'credit' ? Direction.credit : Direction.debit;
  }
  if (_surelyIn.hasMatch(text)) return Direction.credit;
  final s = _signAfter.firstMatch(text);
  if (s != null) return s[1] == '+' ? Direction.credit : Direction.debit;
  // "Your transfer of AED 500 to RAVI has been credited": it left.
  if (_mySend.hasMatch(text)) return null;
  final i = _cameIn.hasMatch(text), o = _wentOut.hasMatch(text);
  if (i == o) return null;
  return i ? Direction.credit : null;
}
