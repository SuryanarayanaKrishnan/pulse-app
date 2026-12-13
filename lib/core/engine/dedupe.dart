/// Cross-source dedupe: one purchase, one row, however many channels saw it
/// (SMS, wallet notification, Apple Pay shortcut, statement line).
///
/// Port of `statements/matching.py`, `find_capture_duplicate` and
/// `find_statement_transaction` (pulse-api). Pure Dart.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'dates.dart';
import 'fuzzy.dart';
import 'merchants.dart';
import 'superapps.dart';
import 'types.dart';

const dateWindowDays = 3;

/// Card statements can post a purchase up to a week after it was made (a
/// weekend, a foreign merchant, a hotel settling late). Past [dateWindowDays]
/// a line still matches, but only on near-exact merchant evidence and only
/// when exactly one capture and one line fit, so two same-priced buys a few
/// days apart are never folded together.
const lateWindowDays = 7;
const lateMerchantScore = 90;
const minMerchantScore = 60;

/// A lone same-amount candidate one day away is accepted on weaker merchant
/// evidence.
const weakScore = 30;

/// A tap and its SMS arrive within minutes of each other.
const captureWindow = Duration(minutes: 60);

/// A bank email may be read hours after the text or tap for the same payment
/// (a Gmail backfill, a delayed alert). Each channel still claims a row once,
/// so two real same-price payments that both channels saw stay two.
const emailCaptureWindow = Duration(hours: 24);

/// 0-100 similarity of two merchant descriptors; null when either is empty.
int? merchantScore(String? a, String? b) {
  if (a == null || a.isEmpty || b == null || b.isEmpty) return null;
  final ea = matchEntry(a), eb = matchEntry(b);
  if (ea != null && identical(ea, eb)) return 100;
  // "NOON.COM" and "Noon Food" are one merchant seen through two channels.
  if (sameFamily(a, b)) return 100;
  final ca = cleanDescriptor(a).toLowerCase();
  final cb = cleanDescriptor(b).toLowerCase();
  if (ca.isEmpty || cb.isEmpty) return null;
  final s = tokenSetRatio(ca, cb);
  final p = partialRatio(ca, cb) * 0.9;
  return (s > p ? s : p).truncate();
}

/// [merchantScore] for two captures of one payment through different
/// channels. A wallet tap that gave no shop name is stored as "Apple Pay":
/// that says nothing about the shop, so it neither matches nor rules out a
/// merchant. Statement matching keeps the plain score.
int? captureMerchantScore(String? a, String? b) {
  if (a != null && _noShopName.hasMatch(a.trim())) return null;
  if (b != null && _noShopName.hasMatch(b.trim())) return null;
  return merchantScore(a, b);
}

final _noShopName = RegExp(
  r'^(?:apple pay|google pay|samsung pay|wallet tap|wallet)$',
  caseSensitive: false,
);

class StatementLine {
  const StatementLine({
    required this.postedOn,
    required this.description,
    required this.amountMinor,
    required this.currency,
    required this.direction,
    this.foreignAmountMinor,
    this.foreignCurrency,
  });
  final CalDate postedOn;
  final String description;
  final int amountMinor;
  final String currency;
  final Direction direction;
  final int? foreignAmountMinor;
  final String? foreignCurrency;
}

class TxnLike {
  const TxnLike({
    required this.postedAt,
    required this.amountMinor,
    required this.currency,
    required this.direction,
    this.merchantRaw,
    this.merchantNormalized,
  });
  final DateTime postedAt;
  final int amountMinor;
  final String currency;
  final Direction direction;
  final String? merchantRaw;
  final String? merchantNormalized;
}

class LineMatch {
  const LineMatch(this.lineIndex, this.txnIndex, this.score);
  final int lineIndex, txnIndex, score;
}

bool amountsEqual(StatementLine line, TxnLike txn) {
  if (txn.amountMinor == line.amountMinor && txn.currency == line.currency) {
    return true;
  }
  return line.foreignAmountMinor != null &&
      txn.amountMinor == line.foreignAmountMinor &&
      txn.currency == line.foreignCurrency;
}

/// Matches statement lines to captured transactions. Same direction, same
/// amount (account or foreign currency), within [dateWindowDays] days and a
/// similar merchant; greedy by best score so each transaction is claimed by
/// at most one line.
List<LineMatch> matchLines(List<StatementLine> lines, List<TxnLike> txns) {
  final pairs = <(int, int, int, int)>[]; // (-score, gap, line, txn)
  for (var li = 0; li < lines.length; li++) {
    final line = lines[li];
    final feasible = <(int, int, int?)>[];
    for (var ti = 0; ti < txns.length; ti++) {
      final txn = txns[ti];
      if (txn.direction != line.direction || !amountsEqual(line, txn)) continue;
      final gap = toDubaiDate(txn.postedAt).daysSince(line.postedOn).abs();
      if (gap > dateWindowDays) continue;
      final score = merchantScore(
        txn.merchantNormalized ?? txn.merchantRaw,
        line.description,
      );
      feasible.add((ti, gap, score));
    }
    for (final (ti, gap, score) in feasible) {
      int accepted;
      if (score != null && score >= minMerchantScore) {
        accepted = score;
      } else if (feasible.length == 1 &&
          gap <= 1 &&
          (score == null || score >= weakScore)) {
        accepted = score ?? 40;
      } else {
        continue;
      }
      pairs.add((-accepted, gap, li, ti));
    }
  }
  pairs.sort((a, b) {
    for (final c in [
      a.$1.compareTo(b.$1),
      a.$2.compareTo(b.$2),
      a.$3.compareTo(b.$3),
      a.$4.compareTo(b.$4),
    ]) {
      if (c != 0) return c;
    }
    return 0;
  });
  final usedLines = <int>{}, usedTxns = <int>{};
  final out = <LineMatch>[];
  for (final (negScore, _, li, ti) in pairs) {
    if (usedLines.contains(li) || usedTxns.contains(ti)) continue;
    usedLines.add(li);
    usedTxns.add(ti);
    out.add(LineMatch(li, ti, -negScore));
  }
  // Late postings: a line left over whose only candidate is a leftover
  // capture 4-7 days away with a near-exact merchant, and that capture fits
  // no other leftover line.
  final late = <int, List<(int, int)>>{}; // line -> [(txn, score)]
  final byTxn = <int, Set<int>>{};
  for (var li = 0; li < lines.length; li++) {
    if (usedLines.contains(li)) continue;
    final line = lines[li];
    for (var ti = 0; ti < txns.length; ti++) {
      if (usedTxns.contains(ti)) continue;
      final txn = txns[ti];
      if (txn.direction != line.direction || !amountsEqual(line, txn)) continue;
      // Late means the bank posted after the purchase, never before it.
      final gap = line.postedOn.daysSince(toDubaiDate(txn.postedAt));
      if (gap < 0 || gap > lateWindowDays) continue;
      final score = merchantScore(
        txn.merchantNormalized ?? txn.merchantRaw,
        line.description,
      );
      if (score == null || score < lateMerchantScore) {
        // Any same-amount capture nearby makes the pairing ambiguous.
        (late[li] ??= []).add((ti, -1));
        (byTxn[ti] ??= {}).add(li);
        continue;
      }
      (late[li] ??= []).add((ti, score));
      (byTxn[ti] ??= {}).add(li);
    }
  }
  for (final MapEntry(key: li, value: cands) in late.entries) {
    if (cands.length != 1) continue;
    final (ti, score) = cands.single;
    if (score < 0 || byTxn[ti]!.length != 1) continue;
    out.add(LineMatch(li, ti, score));
  }
  out.sort((a, b) => a.lineIndex.compareTo(b.lineIndex));
  return out;
}

/// An already-stored transaction considered by the capture dedupe.
class StoredTxn {
  const StoredTxn({
    required this.id,
    required this.accountId,
    required this.amountMinor,
    required this.currency,
    required this.direction,
    required this.postedAt,
    required this.source,
    this.sources = const [],
    this.merchantRaw,
    this.merchantNormalized,
    this.claimedByMessage = false,
  });
  final String id;
  final String accountId;
  final int amountMinor;
  final String currency;
  final Direction direction;
  final DateTime postedAt;
  final TxnSource source;

  /// Every channel that already saw this purchase.
  final List<String> sources;
  final String? merchantRaw;
  final String? merchantNormalized;

  /// A message already maps to this (statement) row.
  final bool claimedByMessage;
}

/// A late SMS / tap for a purchase a statement already produced: same
/// account, amount, direction, within +-[dateWindowDays] days and a similar
/// merchant. Statement rows only.
StoredTxn? findStatementTransaction(
  Iterable<StoredTxn> stored, {
  required String accountId,
  required int amountMinor,
  required String currency,
  required Direction direction,
  required String? merchant,
  required DateTime postedAt,
}) {
  final day = toDubaiDate(postedAt);
  StoredTxn? best;
  var bestScore = -1;
  final lateFits = <(StoredTxn, int?)>[];
  for (final t in stored) {
    if (t.source != TxnSource.statement ||
        t.accountId != accountId ||
        t.amountMinor != amountMinor ||
        t.currency != currency ||
        t.direction != direction ||
        t.claimedByMessage) {
      continue;
    }
    final gap = toDubaiDate(t.postedAt).daysSince(day);
    if (gap.abs() > lateWindowDays || gap < -dateWindowDays) continue;
    if (gap > dateWindowDays) {
      // The statement posted 4-7 days after the text: a late posting.
      lateFits.add((
        t,
        merchantScore(merchant, t.merchantNormalized ?? t.merchantRaw),
      ));
      continue;
    }
    final score = merchantScore(
      merchant,
      t.merchantNormalized ?? t.merchantRaw,
    );
    final acceptable =
        (score != null && score >= minMerchantScore) ||
        (score == null && merchant == null);
    if (acceptable && (best == null || (score ?? 0) > bestScore)) {
      best = t;
      bestScore = score ?? 0;
    }
  }
  if (best == null && lateFits.length == 1) {
    final (t, score) = lateFits.single;
    if (score != null && score >= lateMerchantScore) return t;
  }
  return best;
}

/// The same purchase already captured through a *different* channel (SMS vs
/// wallet tap...). Deliberately tight: same account, amount, direction, within
/// an hour, merchant compatible. Two real coffees at the same price must stay
/// two transactions, so a second capture on the same channel never merges.
StoredTxn? findCaptureDuplicate(
  Iterable<StoredTxn> stored, {
  required String accountId,
  required TxnSource channel,
  required int amountMinor,
  required String currency,
  required Direction direction,
  required String? merchant,
  required DateTime postedAt,
  Duration window = captureWindow,
  bool dateOnly = false,
}) {
  final tight = _findCapture(
    stored,
    accountId: accountId,
    channel: channel,
    amountMinor: amountMinor,
    currency: currency,
    direction: direction,
    merchant: merchant,
    postedAt: postedAt,
    window: window,
    sameDay: false,
  );
  if (tight.isNotEmpty || !dateOnly) return tight.firstOrNull;
  // The source showed its own date but no time (a screenshot or receipt of an
  // earlier order): fall back to the same Dubai day and amount, but only when
  // exactly one purchase fits, so two same-priced buys are never guessed.
  final loose = _findCapture(
    stored,
    accountId: accountId,
    channel: channel,
    amountMinor: amountMinor,
    currency: currency,
    direction: direction,
    merchant: merchant,
    postedAt: postedAt,
    window: window,
    sameDay: true,
  );
  return loose.length == 1 ? loose.single : null;
}

/// Candidates for a capture duplicate, best merchant match first.
List<StoredTxn> _findCapture(
  Iterable<StoredTxn> stored, {
  required String accountId,
  required TxnSource channel,
  required int amountMinor,
  required String currency,
  required Direction direction,
  required String? merchant,
  required DateTime postedAt,
  required Duration window,
  required bool sameDay,
}) {
  final out = <(StoredTxn, int, int)>[];
  final day = toDubaiDate(postedAt);
  for (final t in stored) {
    if (t.source == TxnSource.statement ||
        t.accountId != accountId ||
        t.amountMinor != amountMinor ||
        t.currency != currency ||
        t.direction != direction) {
      continue;
    }
    if (sameDay) {
      if (toDubaiDate(t.postedAt) != day) continue;
    } else if (t.postedAt.difference(postedAt).abs() > window) {
      continue;
    }
    final seen = t.sources.isEmpty ? [t.source.wire] : t.sources;
    if (seen.contains(channel.wire)) continue;
    final score = captureMerchantScore(
      merchant,
      t.merchantNormalized ?? t.merchantRaw,
    );
    if (score != null && score < minMerchantScore) continue;
    // Ties go to the closest in time, so with two same-price payments a day
    // apart each email claims its own one.
    out.add((t, score ?? 0, t.postedAt.difference(postedAt).inSeconds.abs()));
  }
  out.sort((a, b) {
    final c = b.$2.compareTo(a.$2);
    return c != 0 ? c : a.$3.compareTo(b.$3);
  });
  return [for (final e in out) e.$1];
}

final _ws = RegExp(r'\s+');

/// Stable dedupe key of a raw message. A client-provided [externalId] wins;
/// otherwise the content (sender, text, structured fields, timestamp) is
/// hashed, so two genuinely identical messages at different times stay
/// distinct. There is a single local user, so no user id is mixed in.
String computeExternalHash(
  TxnSource channel, {
  String? externalId,
  String? sender,
  String? rawText,
  String? fieldsJson,
  DateTime? receivedAt,
}) {
  final String basis;
  if (externalId != null && externalId.isNotEmpty) {
    basis = 'id:$externalId';
  } else {
    final text = (rawText ?? '').trim().replaceAll(_ws, ' ').toLowerCase();
    final ts = receivedAt?.toUtc().toIso8601String() ?? '';
    basis = '${sender ?? ''}|$text|${fieldsJson ?? ''}|$ts';
  }
  return sha256.convert(utf8.encode('${channel.wire}|$basis')).toString();
}

/// How long an identical copy of a bank text still counts as the same
/// message resent. Plain wordings like "Purchase of AED 12 at CAFE" can be
/// two real coffees, so only two minutes. A clock time or a reference number
/// is unique to one purchase, so an identical copy is the bank resending it,
/// up to half a day. The balance or limit left after a purchase changes with
/// the next one, so an identical copy within an hour is a resend (batch 8:
/// banks resend 1 to 30 minutes later); past that a bank may be repeating a
/// stale balance on a real second purchase, so it is kept, and the statement
/// check settles any that were wrong. By design, a bank that repeats a stale
/// limit on a real second purchase within the hour is merged into one row;
/// the statement check is the backstop that brings the second one back.
Duration redeliveryWindowFor(String normalisedText) =>
    switch (alertMarkerFor(normalisedText)) {
      AlertMarker.unique => const Duration(hours: 12),
      AlertMarker.balance => const Duration(hours: 1),
      AlertMarker.plain => const Duration(minutes: 2),
    };

/// How strongly an alert's own words identify one purchase. [unique] carries
/// a clock time or reference; [balance] carries the balance/limit left after
/// it; [plain] could describe a genuine repeat purchase word for word.
enum AlertMarker { unique, balance, plain }

AlertMarker alertMarkerFor(String text) {
  final norm = text.trim().replaceAll(_ws, ' ').toLowerCase();
  if (_uniqueToOnePurchase.hasMatch(norm)) return AlertMarker.unique;
  if (_balanceLeft.hasMatch(norm)) return AlertMarker.balance;
  return AlertMarker.plain;
}

/// How long an identical alert that was *not* auto-collapsed stays worth a
/// human look. Past the redelivery window it may be a genuine repeat (two
/// coffees, a stale balance), so it is kept and only flagged: the person
/// taps Same payment / Keep both, and the statement count is the backstop.
/// A unique marker (time/reference) is still suspicious days later; plain
/// and balance wordings are only flagged within a day, after which a repeat
/// purchase is the likelier story and flagging would be noise.
Duration possibleDuplicateWindowFor(AlertMarker marker) => switch (marker) {
  AlertMarker.unique => const Duration(days: 7),
  AlertMarker.balance || AlertMarker.plain => const Duration(hours: 24),
};

/// Identity of one alert's words on one channel from one sender, as a hash
/// so review logic never needs the raw text. Null for empty text. Two
/// deliveries of the same alert share a key; a genuine repeat with a changed
/// balance, time or reference does not.
String? identicalAlertKey({
  required String channel,
  String? sender,
  required String text,
}) {
  final norm = text.trim().replaceAll(_ws, ' ').toLowerCase();
  if (norm.isEmpty) return null;
  return sha256
      .convert(utf8.encode('identical|$channel|${sender ?? ''}|$norm'))
      .toString();
}

final _uniqueToOnePurchase = RegExp(
  // 14:32, 9:29pm, 9:29PM, 12:05:00. No \b after the minutes: "9:29PM".
  r'\b[0-2]?\d:[0-5]\d(?!\d)'
  r'|\b(?:ref|reference|txn ?id|transaction ?id|auth(?:orization)? code|approval code)\b[^0-9]{0,6}[a-z0-9]{6,}',
  caseSensitive: false,
  unicode: true,
);

/// "Avl Bal AED 1,234.56", "Available Limit is AED 24069.74",
/// "Limit: 21,307.50 AED", "avl cr. limit: aed 9,955.00".
final _balanceLeft = RegExp(
  r'\b(?:avl|avail|available|bal|balance|limit|lmt)\b[^0-9\n]{0,30}?\d[\d,]*(?:\.\d+)?',
  caseSensitive: false,
  unicode: true,
);
