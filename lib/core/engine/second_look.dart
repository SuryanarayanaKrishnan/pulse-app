/// The second look at a bank message, by someone who knows the person's own
/// accounts (#699, #704, #706).
///
/// The wordings in `sms_parser.dart` read one message with no idea whose
/// accounts are in it. Three things settle more than any wording can:
///
/// 1. A bank writes about accounts it keeps. Digits of the person's account at
///    another bank are the other end, never the account the money moved on.
/// 2. The accounts are known, so the words next to their digits say which gave
///    and which got ([ownEndsIn]).
/// 3. How the whole message is put says whether money moved and which way
///    ([MessageSense]).
///
/// Pure Dart, no Flutter and no I/O.
library;

import 'account_roles.dart';
import 'alert_fields.dart' show statedDirection;
import 'message_sense.dart';
import 'sms_parser.dart';
import 'transfer_match.dart' show accountDigitsIn;
import 'types.dart';

/// How sure the model has to be to read what no wording could, and to turn a
/// guess around. On samples it was not trained on, nothing that moved no money
/// ever passed the first, and 6 of 3,821 payments were wrong at the second.
const _sureNothing = .95;
const _sureMoved = .9, _sureWay = .85, _sureTurn = .9;

/// Sure enough to go against the word next to the account ("put on your card
/// 3318"), or to read a message that names no account at all.
const _sureAlone = .97;

/// The message says a movement is over, not planned, failed or merely priced.
bool saysFinishedMove(String text) {
  if (isOtpMessage(text) || isPaymentReminder(text) || isNoMoneyMoved(text)) {
    return false;
  }
  final moved = MessageSense.of(text).moved;
  return moved > (isNonTransactionNotice(text) ? .97 : .6);
}

/// [read] put right by what is known of the person's accounts, or read anew
/// when no wording could. [sender] is the key of the bank that wrote.
ParsedTransaction? secondLook(
  ParsedTransaction? read,
  String text, {
  required String? sender,
  required List<OwnEnd> own,
  required DateTime? receivedAt,
  required bool knownSender,
}) {
  final p = _look(
    read,
    text,
    sender: sender,
    own: own,
    receivedAt: receivedAt,
    knownSender: knownSender,
  );
  if (p == null || p.currency != 'AED') return p;
  // "You received USD 1,000.00 … Original amount AED 3,672.50": a dollar
  // account got the dollars.
  final at = own.where((e) => e.digits == p.last4).toList();
  if (at.length != 1 || at.single.isCard || at.single.currency == 'AED') {
    return p;
  }
  final sums = {
    for (final s in movedSums(text))
      if (s.currency == at.single.currency) s.minor,
  };
  return sums.length == 1
      ? p.copyWith(amountMinor: sums.single, currency: at.single.currency)
      : p;
}

ParsedTransaction? _look(
  ParsedTransaction? read,
  String text, {
  required String? sender,
  required List<OwnEnd> own,
  required DateTime? receivedAt,
  required bool knownSender,
}) {
  final seen = ownEndsIn(text, own);
  if (read == null) {
    return knownSender ? _anew(text, sender, own, seen, receivedAt) : null;
  }
  // The words of a payment in a message that tells of none.
  final none = MessageSense.of(text).nothing;
  if (none > (read.confidence <= .6 ? _sureNothing : .98)) {
    return null;
  }
  var p = read;
  // A wording that knew the bank is not turned; a keyword guess is.
  if (p.confidence <= .6) {
    final s = MessageSense.of(text);
    final sure = statedDirection(text) == null ? _sureTurn : .98;
    if (s.way != p.direction && s.waySure > sure && s.moved > .8) {
      p = p.copyWith(
        direction: s.way,
        merchantRaw: otherPartyIn(text, s.way),
        clearMerchant: otherPartyIn(text, s.way) == null,
      );
    }
    // The account's own bank says "to your account": it came.
    final named = {
      for (final e in seen)
        if (!e.end.isCard && (sender == null || e.end.bank == sender))
          e.end.digits,
    };
    final said = named.length == 1 ? saidOf(text, named.single) : null;
    if (sender != null && said != null && said != p.direction) {
      p = p.copyWith(direction: said);
    }
    // The words beside the account and the whole message, against a keyword.
    final kept = {
      for (final e in seen)
        if (e.way != null && (sender == null || e.end.bank == sender)) e.way,
    };
    if (s.way != p.direction &&
        kept.length == 1 &&
        kept.single == s.way &&
        statedDirection(text) != p.direction) {
      p = p.copyWith(direction: s.way);
    }
  }
  final mine = _account(p.direction, sender, own, seen);
  final at = own.where((e) => e.digits == p.last4).firstOrNull;
  if (at == null) {
    // The digits it took are nobody's here, and an own account is named.
    final sure =
        mine != null &&
        !mine.isCard &&
        (p.last4 == null ||
            seen.any((s) => s.end.id == mine.id && s.way == p.direction) &&
                !_namesAccount(text, p.last4!));
    return sure ? p.copyWith(last4: mine.digits) : p;
  }
  if (sender == null || at.bank == null || _family(at.bank!, sender)) return p;
  final here = own.where((e) => e.bank != null && _family(e.bank!, sender));
  if (here.isEmpty) return p;
  if (mine != null) return p.copyWith(last4: mine.digits);
  final accounts = here.where((e) => !e.isCard).toList();
  return accounts.length == 1
      ? p.copyWith(last4: accounts.single.digits)
      : p.copyWith(clearLast4: true);
}

/// The digits stand for an account in [text], not for an amount or a year.
bool _namesAccount(String text, String digits) => RegExp(
  '(?:[xX*•#]{2,}[ \\-]?|\\b(?:ending|ends)(?: in| with)? |\\b(?:a/c|account|acct?|card)\\b[^\\d]{0,12})$digits(?!\\d|[.,]\\d)',
  caseSensitive: false,
).hasMatch(text);

/// Liv is part of Emirates NBD and Mashreq Neo of Mashreq: one writes for the
/// other.
bool _family(String a, String b) {
  const one = [
    {'enbd', 'liv', 'emirates_nbd', 'emiratesnbd'},
    {'mashreq', 'mashreq_neo', 'neo'},
  ];
  return a == b || one.any((f) => f.contains(a) && f.contains(b));
}

/// The own account the message is an alert of, when that is certain.
OwnEnd? _account(
  Direction way,
  String? sender,
  List<OwnEnd> own,
  List<EndInText> seen,
) {
  final kept = [
    for (final s in seen)
      if (sender == null || s.end.bank == null || _family(s.end.bank!, sender))
        s,
  ];
  final fits = {
    for (final s in kept)
      if (s.way == way) s.end.id: s.end,
  };
  if (fits.length == 1) return fits.values.single;
  final open = {for (final s in kept) s.end.id: s.end};
  return fits.isEmpty && open.length == 1 ? open.values.single : null;
}

ParsedTransaction? _anew(
  String text,
  String? sender,
  List<OwnEnd> own,
  List<EndInText> seen,
  DateTime? receivedAt,
) {
  if (sender == null || !saysFinishedMove(text)) return null;
  final s = MessageSense.of(text);
  if (s.moved < _sureMoved) return null;
  // "Cr. AED3000.00 A/c XXX1023": the alert opens with which way it went.
  final mark = RegExp(
    r'^\s*(cr|dr)\b\.? ?(?=[A-Z₹]{0,3}\.? ?\d)',
    caseSensitive: false,
  ).firstMatch(text)?[1]?.toLowerCase();
  final way = mark == null
      ? s.way
      : mark == 'cr'
      ? Direction.credit
      : Direction.debit;
  final mine = _account(way, sender, own, seen);
  final sureAlone = s.moved >= _sureAlone && s.waySure >= _sureAlone;
  // "You just paid Noor Pharmacy 37 dirhams with your Liv card".
  final unnamed = mine == null && seen.isEmpty && accountDigitsIn(text).isEmpty;
  if (mine == null && !(unnamed && sureAlone)) return null;
  final said = {
    for (final e in seen)
      if (e.end.id == mine?.id && e.way != null) e.way,
  };
  // The words beside the account and the whole message must not disagree, and
  // one of them has to be sure.
  if (said.length == 1
      ? said.single != way && !sureAlone
      : mark == null && s.waySure < _sureWay) {
    return null;
  }
  final sums = movedSums(text);
  if (sums.isEmpty) return null;
  final sum =
      sums.where((x) => x.currency == mine?.currency).firstOrNull ?? sums.first;
  final name = otherPartyIn(text, way);
  return ParsedTransaction(
    amountMinor: sum.minor,
    currency: sum.currency,
    direction: way,
    merchantRaw: name == null || name.isEmpty ? null : name,
    last4: mine?.digits,
    postedAt: receivedAt,
    institution: sender,
    confidence: .4,
  );
}
