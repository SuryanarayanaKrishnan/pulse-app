/// Which account a bank message is about, when it names more than one:
/// "sent from XXX4417 to XXXX9045", "Paid from: Account XXX052001 Paid to:
/// Credit Card XXXX3346". The person's own side is the one that matters; the
/// other side is only a clue for pairing (#699, #704).
///
/// Pure Dart, no Flutter and no I/O.
library;

import 'types.dart';

/// A word for an account and its digits, masked any way a bank does it. The
/// last three or four digits count.
final _account = RegExp(
  r'(?:(?<![A-Za-z])(?<word>a\s?/\s?c|ac|acct?|acc|account|savings|nre|nro|bank|card)\b\.?'
  r'(?:/(?:card|account))?'
  r'(?:\s*(?:no|number|num|debited|credited)\b\.?)?(?:\s*:)?'
  r'(?:\s*(?:is\s+)?(?:ending|ends)(?:\s+(?:with|in))?)?\s*\(?'
  r'|\b(?<bare>to|from|in|into)\s*:?\s+(?=[xX*•]{2}))'
  r'(?:(?:\d{4}[ \-]?)?(?:[xX*•]{4}[ \-]?){2,3}|\d{0,6}[xXN*•.#]+[ \-]?\d*?|)'
  // An American Express card prints its last five.
  r'(?:\d(?=\d{4}(?!\d)))?'
  r'(?<d>\d{3,4})(?![\dxX*•]|[,.]\d|[/\-]\d)',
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
              (after(a, 'debit') && !_isCard(a)) ||
              RegExp(r'debited', caseSensitive: false).hasMatch(a[0]!),
        )
        .firstOrNull;
    if (from != null) return from.namedGroup('d');
    // A debit card spends from an account; when both are named, the account
    // is the one with the balance.
    if (_debitCard.hasMatch(t)) {
      final acct = accounts
          .where((a) => a.namedGroup('word') != null && !_isCard(a))
          .firstOrNull;
      if (acct != null) return acct.namedGroup('d');
    }
    if (explicitOnly) return null;
    return (accounts
                .where((a) => !bare(a, 'to') && !after(a, 'to|beneficiary'))
                .firstOrNull ??
            accounts.firstOrNull)
        ?.namedGroup('d');
  }
  if (explicitOnly) return null;
  return (accounts
              .where(
                (a) =>
                    !bare(a, 'from') &&
                    !after(a, 'from|by|sender|remitter|linked to'),
              )
              .firstOrNull ??
          accounts.firstOrNull)
      ?.namedGroup('d');
}

final _debitCard = RegExp(r'\bdebit card\b', caseSensitive: false);

/// A debit card spend that may also name the account behind the card.
bool namesDebitCardAccount(String text) => _debitCard.hasMatch(text);

/// The digits printed on the debit card a text names, or null.
String? debitCardDigits(String text) {
  if (!_debitCard.hasMatch(text)) return null;
  for (final a in _account.allMatches(text.replaceAll(RegExp(r'\s+'), ' '))) {
    if (_isCard(a)) return a.namedGroup('d');
  }
  return null;
}

bool _isCard(RegExpMatch a) => a.namedGroup('word')?.toLowerCase() == 'card';

/// "AED 2,000.00 has been transferred from your account ending 5678 to your
/// account ending 9012": one message, both of the person's accounts (#704).
class OwnTransferNotice {
  const OwnTransferNotice({
    required this.amountMinor,
    required this.currency,
    required this.fromDigits,
    required this.toDigits,
  });
  final int amountMinor;
  final String currency, fromDigits, toDigits;
}

final _bothOwn = RegExp(
  r'\bfrom\s+(?:your\s+)?(?<f>[^.;]{0,60}?\d{3,4})(?!\d)\s*,?\s*to\s+your\s+(?<t>[^.;]{0,60}?\d{3,4})(?!\d)'
  r'|\bbetween\s+your\s+(?:own\s+)?(?<f2>[^.;]{0,50}?\d{3,4})(?!\d)\s+and\s+(?<t2>[^.;]{0,50}?\d{3,4})(?!\d)',
  caseSensitive: false,
);
final _amount = RegExp(
  r'(?<![A-Za-z])(AED|Dhs?\.?|INR|Rs\.?|₹|USD|EUR|GBP|SAR)\s*(\d[\d,]*(?:\.\d{1,2})?)',
  caseSensitive: false,
);
final _done = RegExp(
  r'\b(?:(?:has been|was|is|have been)\s+(?:successfully\s+)?(?:transferred|completed|processed|credited|successful)|transferred|completed|successful(?:ly)?)\b',
  caseSensitive: false,
);
final _notDone = RegExp(
  r'\b(?:will be|scheduled|failed|declined|unsuccessful|not (?:been )?(?:processed|completed|successful)|cancell?ed|rejected|could not|insufficient|request(?:ed)? to)\b',
  caseSensitive: false,
);

/// Null unless the message is one finished transfer between two accounts of
/// the person's, neither of them a card, with one amount.
OwnTransferNotice? parseOwnTransferNotice(String text) {
  final t = text.replaceAll(RegExp(r'\s+'), ' ').trim();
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
