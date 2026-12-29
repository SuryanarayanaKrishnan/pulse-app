/// Which of the person's own accounts a bank message names, and what each one
/// did in it: gave the money or got it (#704).
///
/// The wordings elsewhere find accounts by the sentence around them. This goes
/// the other way: the person's accounts are known, so their digits are looked
/// for and the nearest word that says "out of" or "into" settles each. A bank
/// can put the sentence any way it likes.
///
/// Pure Dart, no Flutter and no I/O.
library;

import 'account_digits.dart' show OwnTransferNotice;
import 'types.dart';

/// One of the person's accounts.
class OwnEnd {
  const OwnEnd({
    required this.id,
    required this.digits,
    required this.currency,
    required this.isCard,
    this.bank,
  });
  final String id, digits, currency;
  final bool isCard;

  /// Key of the bank it is kept at.
  final String? bank;
}

/// An own account as a message names it. [way] is debit when the money left
/// it, credit when it arrived there, null when the message does not say.
class EndInText {
  const EndInText(this.end, this.way, this.at);
  final OwnEnd end;
  final Direction? way;
  final int at;
}

final _outOf = RegExp(
  r'\b(?:from|frm|fm|debit(?:ed)?(?!\s+card)|sold|source|out of|left|withdrawn|deducted|taken|paid using|using|sender|dr)\b',
  caseSensitive: false,
);
final _into = RegExp(
  r'\b(?:to|into|credit(?:ed)?(?!\s+card)|bought|received?|receives|destination|deposit(?:ed)?|towards|beneficiary|payee|recipient|topped up|added|'
  r'(?:in|on) (?:your|a/c|account|acct)|arrived|landed|reached|cr)\b',
  caseSensitive: false,
);
final _anAccount = RegExp(
  r'(?:[xX*•·#.…]{2,}[ \-]?|[*•·#]|\b(?:a/c|ac|acct?|account|card|iban|ending|ends|no|number)\b[^\d]{0,16}\(?|\(|: ?|\b(?:from|to|into) )$',
  caseSensitive: false,
);

final _stop = RegExp(
  r'[;!?]|\.(?=\s+[A-Z])|(?:&|\b[Aa]nd\b)(?=\s+(?:your )?(?:[Aa]/[Cc]|A/?C|[Aa]cc?t|ACCT|[Aa]ccount)\b)',
);

/// "to your Active Saver A/C XXX3058", "from your account 1618": said of the
/// account itself, with nothing in between.
Direction? saidOf(String text, String digits) {
  final t = text.replaceAll(RegExp(r'\s+'), ' ');
  final m = RegExp(
    '(?<!charged |billed |debited |applied )\\b(to|into|from|out of) your (?:[\\w&-]+ ){0,4}?(?:a/c|account|acct)\\b[^\\d.;:]{0,16}$digits(?!\\d)',
    caseSensitive: false,
  ).allMatches(t).toList();
  final ways = {
    for (final x in m)
      const {'to', 'into'}.contains(x[1]!.toLowerCase())
          ? Direction.credit
          : Direction.debit,
  };
  return ways.length == 1 ? ways.single : null;
}

/// The own accounts [text] names, in the order it names them.
List<EndInText> ownEndsIn(String text, List<OwnEnd> own) {
  final t = text.replaceAll(RegExp(r'\s+'), ' ');
  final hits = <(int, int, OwnEnd)>[];
  for (final e in own) {
    if (!RegExp(r'^\d{4}$').hasMatch(e.digits)) continue;
    // Two of the person's accounts can share digits: then nobody can tell.
    if (own.where((o) => o.digits == e.digits).length > 1) continue;
    for (final m in RegExp(
      '(?<!\\d|\\d[.,/:]|(?<!\\.)[.]|[,/:])${e.digits}(?!\\d|[.,/:]\\d)',
    ).allMatches(t)) {
      final before = t.substring(m.start < 30 ? 0 : m.start - 30, m.start);
      if (!_anAccount.hasMatch(before)) continue;
      hits.add((m.start, m.end, e));
    }
  }
  hits.sort((a, b) => a.$1.compareTo(b.$1));
  final found = <EndInText>[];
  for (var i = 0; i < hits.length; i++) {
    final (start, end, e) = hits[i];
    var lo = start - 64;
    if (i > 0 && hits[i - 1].$2 > lo) lo = hits[i - 1].$2;
    if (lo < 0) lo = 0;
    var hi = end + 44;
    if (i + 1 < hits.length && hits[i + 1].$1 < hi) hi = hits[i + 1].$1;
    if (hi > t.length) hi = t.length;
    // The words of its own sentence first: "Acct XX6841 debited for Rs 60,000;
    // Kotak Acct XX2293 credited".
    final before = t.substring(lo, start), after = t.substring(end, hi);
    final cut = before.lastIndexOf(_stop);
    final own = cut < 0 ? before : before.substring(cut + 1);
    final next = after.indexOf(_stop);
    found.add(
      EndInText(
        e,
        _nearest(own, last: true) ??
            _nearest(next < 0 ? after : after.substring(0, next), last: false),
        start,
      ),
    );
  }
  return found;
}

Direction? _nearest(String s, {required bool last}) {
  final out = _outOf.allMatches(s), into = _into.allMatches(s);
  if (out.isEmpty && into.isEmpty) return null;
  if (out.isEmpty) return Direction.credit;
  if (into.isEmpty) return Direction.debit;
  return last
      ? (out.last.start > into.last.start ? Direction.debit : Direction.credit)
      : (out.first.start < into.first.start
            ? Direction.debit
            : Direction.credit);
}

final _figure = RegExp(
  r'(?<![A-Za-z])(AED|Dhs?\.?|Dirhams?|INR|Rs\.?|₹|USD|EUR|GBP|SAR)(?:\) ?-?)?\s*(?:amount\s*)?:?\s*(-?\d(?:[\d,]*\d)?(?:\.\d{1,2})?)(?!\d)|'
  r'(?<![\w.,])(\d(?:[\d,]*\d)?(?:\.\d{1,2})?) ?(AED|INR|USD|EUR|GBP|SAR|dirhams?|rupees)\b(?!(?: amount)? ?:? ?-?\d)',
  caseSensitive: false,
);
final _aside = RegExp(
  r'\b(?:bal(?:ance)?|avl|avail(?:able)?|limit|outstanding|due|minimum|fees?|charges?|commission|vat|rate|now have|now holds?|leaves you with|left with)\b\.?[^\d.;]{0,24}$|\b1 [A-Z]{3} ?= ?$|= ?$',
  caseSensitive: false,
);

/// A sum of money in a message that is what moved: no balance, limit, fee or
/// exchange rate.
class MovedSum {
  const MovedSum(this.minor, this.currency, this.at);
  final int minor, at;
  final String currency;
}

/// What moved, or the fee when a fee is all there is.
List<MovedSum> movedSums(String text) {
  final all = _sums(text, _aside);
  return all.isEmpty ? _sums(text, _left) : all;
}

final _left = RegExp(
  r'\b(?:bal(?:ance)?|avl|avail(?:able)?|limit|outstanding|due|minimum|rate)\b\.?[^\d.;]{0,24}$|\b1 [A-Z]{3} ?= ?$|= ?$',
  caseSensitive: false,
);

List<MovedSum> _sums(String text, RegExp aside) {
  final t = text.replaceAll(RegExp(r'\s+'), ' ');
  final out = <MovedSum>[];
  for (final m in _figure.allMatches(t)) {
    final before = t.substring(m.start < 44 ? 0 : m.start - 44, m.start);
    if (aside.hasMatch(before)) continue;
    // "1 AED = 24.30 INR", "Rate: 24.30".
    if (RegExp(r'^ ?=').hasMatch(t.substring(m.end))) continue;
    final minor = parseMinorUnits((m[2] ?? m[3])!.replaceFirst('-', ''));
    if (minor == null || minor <= 0) continue;
    out.add(MovedSum(minor, _code((m[1] ?? m[4])!), m.start));
  }
  return out;
}

String _code(String s) {
  final c = s.toUpperCase().replaceAll('.', '');
  if (c.startsWith('DH') || c.startsWith('DIRHAM')) return 'AED';
  return c == 'RS' || c == '₹' || c == 'RUPEES' ? 'INR' : c;
}

final _arrow = RegExp(r'\d{4}\)?\s*(?:>|→|->|=>|»)\s*[^\d>]{0,24}\d{4}');

final _onTheCard = RegExp(
  r'\bpayment\b(?:[^.]|\.(?=\d)){0,30}?\b(?:received|credited|posted)\b[^.]{0,30}\bcard\b|\bcard\b[^.]{0,40}\b(?:payment (?:is |was |has been )?(?:received|credited)|has been credited|was credited)\b',
  caseSensitive: false,
);

/// One message about two of the person's bank accounts: which gave, which got,
/// and what each saw in its own currency. Null when any of it is unclear.
/// Whether the message is about a finished transfer is for the caller to know.
OwnTransferNotice? moveBetween(String text, List<OwnEnd> own) {
  final seen = ownEndsIn(text, own);
  final ends = {for (final s in seen) s.end.id: s.end};
  if (ends.length != 2) return null;
  // A card's bill is on the account that paid. Both are told only when the
  // card's bank says that the payment has come.
  final cards = ends.values.where((e) => e.isCard);
  if (cards.isNotEmpty &&
      (cards.length > 1 ||
          ends.values.map((e) => e.bank).toSet().length > 1 ||
          !_onTheCard.hasMatch(text.replaceAll(RegExp(r'\s+'), ' ')))) {
    return null;
  }
  Direction? way(OwnEnd e) {
    final said = {
      for (final s in seen)
        if (s.end.id == e.id && s.way != null) s.way,
    };
    return said.length == 1 ? said.single : null;
  }

  final a = ends.values.first, b = ends.values.last;
  var wa = way(a), wb = way(b);
  // "acct *4406 > acct *4417".
  if (_arrow.hasMatch(text)) {
    wa = Direction.debit;
    wb = Direction.credit;
  }
  // The card's bank says that the payment came: it can only be this way.
  if (cards.isNotEmpty) {
    wa = a.isCard ? Direction.credit : Direction.debit;
    wb = b.isCard ? Direction.credit : Direction.debit;
  }
  if (wa == wb) return null;
  final from = wa == Direction.debit || wb == Direction.credit ? a : b;
  if (from.isCard) return null;
  final to = identical(from, a) ? b : a;
  final sums = movedSums(text);
  int? one(String currency) =>
      sums.where((s) => s.currency == currency).map((s) => s.minor).firstOrNull;
  final left = one(from.currency), came = one(to.currency);
  if (left == null || came == null) return null;
  final same = from.currency == to.currency;
  // Two figures in one currency: one of them is a fee nobody named.
  if (same && sums.map((s) => s.minor).toSet().length > 1) return null;
  return OwnTransferNotice(
    amountMinor: left,
    currency: from.currency,
    fromDigits: from.digits,
    toDigits: to.digits,
    arrivedMinor: same ? null : came,
    arrivedCurrency: same ? null : to.currency,
  );
}
