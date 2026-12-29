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
import 'types.dart';
import 'unread_message.dart' show looksLikeUnreadMoneyMessage;

/// How sure the model has to be to read what no wording could, and to turn a
/// guess around. On samples it was not trained on, nothing that moved no money
/// ever passed the first, and 6 of 3,821 payments were wrong at the second.
const _sureMoved = .93, _sureWay = .9, _sureTurn = .97;

/// The message says a movement is over, not planned, failed or merely priced.
bool saysFinishedMove(String text) =>
    looksLikeUnreadMoneyMessage(text, knownSender: true) &&
    MessageSense.of(text).moved > .6;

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
  final seen = ownEndsIn(text, own);
  if (read == null) {
    return knownSender ? _anew(text, sender, own, seen, receivedAt) : null;
  }
  var p = read;
  // A wording that knew the bank is not turned; a keyword guess is.
  if (p.confidence <= .6 && statedDirection(text) == null) {
    final s = MessageSense.of(text);
    if (s.way != p.direction && s.waySure > _sureTurn && s.moved > .8) {
      p = p.copyWith(
        direction: s.way,
        merchantRaw: otherPartyIn(text, s.way),
        clearMerchant: otherPartyIn(text, s.way) == null,
      );
    }
  }
  final mine = _account(p.direction, sender, own, seen);
  final at = own.where((e) => e.digits == p.last4).firstOrNull;
  if (at == null) {
    // The digits it took are nobody's here, and an own account is named.
    return p.last4 == null && mine != null && !mine.isCard
        ? p.copyWith(last4: mine.digits)
        : p;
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
  if (sender == null || !looksLikeUnreadMoneyMessage(text, knownSender: true)) {
    return null;
  }
  final s = MessageSense.of(text);
  if (s.moved < _sureMoved || s.waySure < _sureWay) return null;
  final mine = _account(s.way, sender, own, seen);
  if (mine == null) return null;
  final said = {
    for (final e in seen)
      if (e.end.id == mine.id && e.way != null) e.way,
  };
  // The words beside the account and the whole message must not disagree.
  if (said.length == 1 && said.single != s.way) return null;
  final sums = movedSums(text);
  if (sums.isEmpty) return null;
  final sum =
      sums.where((x) => x.currency == mine.currency).firstOrNull ?? sums.first;
  final name = otherPartyIn(text, s.way);
  return ParsedTransaction(
    amountMinor: sum.minor,
    currency: sum.currency,
    direction: s.way,
    merchantRaw: name == null || name.isEmpty ? null : name,
    last4: mine.digits,
    postedAt: receivedAt,
    institution: sender,
    confidence: .4,
  );
}
