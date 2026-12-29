/// The one daily review inbox: a generic item model plus the pure logic that
/// finds possible duplicate payments and orders everything.
///
/// Category checks, own-account transfers and possible duplicates are all
/// [ReviewItem]s. Anything else that wants the person's attention later (a
/// statement line with no match, say) is a [ReviewKind.other] item that
/// carries its own words and its own two actions.
///
/// Pure Dart, no Flutter and no I/O.
library;

import 'dedupe.dart'
    show
        AlertMarker,
        merchantScore,
        minMerchantScore,
        possibleDuplicateWindowFor;
import 'receipts/receipt_booking.dart' show exactAmountMergeWindow;
import 'review.dart';

enum ReviewKind {
  /// "Is this category right?" Looks right / Fix it, or one-tap chips.
  category,

  /// Money between your own accounts. Yes, a transfer / Not a transfer.
  transfer,

  /// Two rows that may be one payment. Same payment / Keep both.
  duplicate,

  /// Anything a later feature adds; it brings its own words and actions.
  other,
}

/// One thing waiting for a tap. Right means yes, left means no or fix.
class ReviewItem {
  const ReviewItem({
    required this.id,
    required this.kind,
    this.txIds = const [],
    this.amount = 0,
    this.currency = 'AED',
    this.confidence = 1,
    required this.date,
    this.title,
    this.subtitle,
    this.merchant,
    this.acceptLabel,
    this.rejectLabel,
    this.onAccept,
    this.onReject,
    this.onUndo,
  });

  /// Stable across rebuilds (`dup:a|b`, `tx:a`).
  final String id;
  final ReviewKind kind;

  /// The payments this item is about. For a duplicate the first is the one
  /// kept when the pair is merged.
  final List<String> txIds;
  final double amount;

  /// The currency [amount] is in: a payment's own, or the home currency for
  /// a subscription (#583).
  final String currency;
  final double confidence;
  final DateTime date;

  /// Only for [ReviewKind.other]: what to show and what the two taps do.
  final String? title;
  final String? subtitle;

  /// The shop it is about when no payment is attached (a subscription), so
  /// its card leads with the shop's mark like every other row (#338).
  final String? merchant;
  final String? acceptLabel;
  final String? rejectLabel;
  final Future<void> Function()? onAccept;
  final Future<void> Function()? onReject;
  final Future<void> Function()? onUndo;
}

/// What duplicate detection needs to know about one payment.
class DupCandidate {
  const DupCandidate({
    required this.id,
    required this.merchant,
    required this.amountMinor,
    required this.isIncome,
    required this.cardId,
    required this.date,
    required this.source,
    this.reviewed = false,
    this.confidence = 1,
    this.skip = false,
    this.identicalAlerts = const {},
  });
  final String id;
  final String merchant;
  final int amountMinor;
  final bool isIncome;
  final String cardId;
  final DateTime date;

  /// Any label that differs between channels (sms, wallet, statement).
  final String source;
  final bool reviewed;
  final double confidence;

  /// Transfers, holds and excluded rows never pair up.
  final bool skip;

  /// Hashes of the alert words that produced this row, by marker strength
  /// (see `identicalAlertKey`). Two rows sharing a key got word-identical
  /// alerts on the same channel from the same sender: a bank resend or a
  /// genuine repeat purchase, which only the person (or the statement) can
  /// tell apart, so they are flagged, never silently merged.
  final Map<String, AlertMarker> identicalAlerts;
}

/// [DupCandidate.source] of a payment booked from a shop's receipt alone.
const receiptOnlySource = 'emailReceipt';

/// Two captures of the same payment arrive within minutes of each other.
const duplicateWindow = Duration(minutes: 10);

/// Different channels can be a day apart (SMS now, statement line tomorrow).
const crossSourceWindow = Duration(hours: 24);

/// Order-independent key for a pair, used to remember "keep both".
String pairKey(String a, String b) => a.compareTo(b) <= 0 ? '$a|$b' : '$b|$a';

/// Pairs that may be one payment seen twice: same card, same amount, same
/// direction, a similar merchant, and close in time. At least one of the two
/// must still be unreviewed (old, settled history is left alone), and a pair
/// the person already said is two payments is never offered again.
///
/// In each pair the row to keep comes first: the more confident one, then
/// the earlier one.
List<List<String>> findPossibleDuplicates(
  Iterable<DupCandidate> items, {
  Set<String> distinct = const {},
}) {
  final rows = [
    for (final i in items)
      if (!i.skip && i.amountMinor > 0) i,
  ]..sort((a, b) => a.date.compareTo(b.date));
  final used = <String>{};
  final out = <List<String>>[];
  for (var i = 0; i < rows.length; i++) {
    final a = rows[i];
    if (used.contains(a.id)) continue;
    for (var j = i + 1; j < rows.length; j++) {
      final b = rows[j];
      final gap = b.date.difference(a.date);
      if (gap > const Duration(days: 7)) break;
      if (used.contains(b.id)) continue;
      if (a.amountMinor != b.amountMinor || a.isIncome != b.isIncome) {
        continue;
      }
      if (a.reviewed && b.reviewed) continue;
      if (distinct.contains(pairKey(a.id, b.id))) continue;
      // A payment booked from a shop's receipt alone and a card charge of
      // exactly that amount soon after under an unrelated name: the card
      // line may be that payment (it was not merged, since the names do not
      // match) or a second one. Only the person can tell, so ask.
      final receiptPair =
          (a.source == receiptOnlySource) != (b.source == receiptOnlySource) &&
          gap <= exactAmountMergeWindow;
      if (receiptPair) {
        final keepA = a.confidence >= b.confidence;
        out.add(keepA ? [a.id, b.id] : [b.id, a.id]);
        used
          ..add(a.id)
          ..add(b.id);
        break;
      }
      if (a.cardId != b.cardId) continue;
      final close = gap <= duplicateWindow;
      final otherChannel = a.source != b.source;
      // Word-identical alerts on the same channel: auto-collapse already had
      // its window at ingest (see redeliveryWindowFor); anything that still
      // became two rows is ambiguous, so flag it for a tap within the
      // marker's window instead of guessing either way. Two statement rows
      // are two statement lines, never a resend.
      final shared = [
        for (final e in a.identicalAlerts.entries)
          if (b.identicalAlerts[e.key] == e.value) e.value,
      ];
      final identical =
          shared.isNotEmpty &&
          !(a.source == 'statement' && b.source == 'statement') &&
          shared.any((m) => gap <= possibleDuplicateWindowFor(m));
      if (!identical) {
        if (gap > crossSourceWindow) continue;
        if (!close && !otherChannel) continue;
        final score = merchantScore(a.merchant, b.merchant);
        if (score == null || score < minMerchantScore) continue;
      }
      final keepA = a.confidence >= b.confidence;
      out.add(keepA ? [a.id, b.id] : [b.id, a.id]);
      used
        ..add(a.id)
        ..add(b.id);
      break;
    }
  }
  return out;
}

/// Everything in the order to show it. Possible duplicates first (they change
/// your totals), then everything else by the same rule as before: the unsure
/// ones, the biggest amounts, the least confident, the newest. Stable.
List<ReviewItem> orderInbox(Iterable<ReviewItem> items) {
  final list = items.toList();
  int rank(ReviewItem i) => switch (i.kind) {
    ReviewKind.duplicate => 0,
    // A card that stopped capturing means every later payment is missing too.
    ReviewKind.other when i.id.startsWith('cap:') => 0,
    _ => 1,
  };
  final byId = {for (final i in list) i.id: i};
  final order = orderReviewQueue([
    for (final i in list)
      ReviewCandidate(
        id: i.id,
        amount: i.amount,
        confidence: i.confidence,
        date: i.date,
      ),
  ]);
  final pos = {for (var n = 0; n < order.length; n++) order[n]: n};
  final out = [for (final id in order) byId[id]!];
  out.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    return r != 0 ? r : pos[a.id]!.compareTo(pos[b.id]!);
  });
  return out;
}

/// Stored form of the "keep both" pairs, newest last and capped.
String encodeDistinct(Set<String> pairs, {int keep = 500}) {
  final l = pairs.toList();
  return l.skip(l.length > keep ? l.length - keep : 0).join(',');
}

Set<String> decodeDistinct(String? s) => {
  if (s != null)
    for (final p in s.split(','))
      if (p.contains('|')) p,
};
