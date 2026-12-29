/// Statement vs. capture: for one statement, which lines Pulse had already
/// captured, which it had missed, and which captured payments the bank does
/// not list.
///
/// Pure Dart, no database. Lines the importer already linked to a transaction
/// keep that link; the rest are paired by the same rules the importer and the
/// live capture dedupe use ([matchLines]), so the report never disagrees with
/// what the ledger did.
library;

import '../utils/plural.dart';
import 'dates.dart';
import 'dedupe.dart' as dd;
import 'types.dart';

/// How many of the period's last days a captured payment may still be missing
/// from the statement because the bank had not posted it yet.
const postingLagDays = 2;

/// A statement line may be a purchase whose amount shifted by up to this share
/// between the SMS and the bank's figure (card FX markup, rounding).
const amountDriftShare = 0.03;

/// A bigger gap still offered when the merchant clearly matches and the days
/// are close: a restaurant tip, a fuel pre-authorisation or a hotel deposit
/// that settles at the final bill. Only ever an offer; nothing merges by
/// itself.
const finalBillShare = 0.20;
const _finalBillMerchantScore = 80;

/// The bank may post a purchase this many days after the SMS and still be the
/// same purchase, when the merchant and amount agree.
const looseWindowDays = 10;

/// Tag on a captured payment the user chose to keep although the statement
/// does not list it.
const reconKeptTag = 'recon_kept';

class ReconLineIn {
  const ReconLineIn({
    required this.index,
    required this.postedOn,
    required this.description,
    required this.amountMinor,
    required this.currency,
    required this.direction,
    this.foreignAmountMinor,
    this.foreignCurrency,
    this.txnId,
    this.ownTransfer = false,
  });
  final int index;
  final CalDate postedOn;
  final String description;
  final int amountMinor;
  final String currency;
  final Direction direction;
  final int? foreignAmountMinor;
  final String? foreignCurrency;

  /// The transaction the importer made or merged this line into, if any.
  final String? txnId;

  /// Paying one of your cards or moving money between your own accounts.
  final bool ownTransfer;
}

class ReconTxnIn {
  const ReconTxnIn({
    required this.id,
    required this.postedAt,
    required this.amountMinor,
    required this.currency,
    required this.direction,
    required this.source,
    this.sources = const [],
    this.merchant,
    this.statementLocked = false,
    this.acknowledged = false,
  });
  final String id;
  final DateTime postedAt;
  final int amountMinor;
  final String currency;
  final Direction direction;

  /// The channel that first made the row (`sms`, `statement`, ...).
  final String source;

  /// Every channel that has seen the purchase.
  final List<String> sources;
  final String? merchant;

  /// A statement line already confirmed this row.
  final bool statementLocked;

  /// The user said "keep" to a "not on the statement" prompt.
  final bool acknowledged;

  /// Some channel other than a statement saw it.
  bool get capturedElsewhere {
    final all = sources.isEmpty ? [source] : sources;
    return all.any((s) => s != 'statement');
  }
}

enum LineState {
  /// Pulse had already captured it (SMS, tap, Shortcut, manual).
  matched,

  /// Pulse had missed it; the statement's line created the transaction.
  added,

  /// On the statement and not in the ledger (statement not imported).
  notCaptured,

  /// Your own money moving, not a purchase.
  ownTransfer,

  /// The transaction it became was deleted by the user.
  dismissed,
}

class LineResult {
  const LineResult(this.index, this.state, {this.txnId});
  final int index;
  final LineState state;
  final String? txnId;
}

/// A captured payment the bank lists under another amount or day: probably the
/// same purchase seen twice.
class MergeSuggestion {
  const MergeSuggestion({
    required this.lineIndex,
    required this.addedTxnId,
    required this.capturedTxnId,
    required this.why,
  });
  final int lineIndex;

  /// The row the statement created.
  final String addedTxnId;

  /// The captured row it probably duplicates.
  final String capturedTxnId;
  final String why;
}

class ReconOutcome {
  const ReconOutcome({
    required this.lines,
    required this.extras,
    required this.late,
    required this.suggestions,
  });
  final List<LineResult> lines;

  /// Captured, inside the period, not on the statement.
  final List<String> extras;

  /// Captured in the last days of the period: the bank may list it next time.
  final List<String> late;
  final List<MergeSuggestion> suggestions;

  int _count(LineState s) => lines.where((l) => l.state == s).length;
  int get matched => _count(LineState.matched);
  int get added => _count(LineState.added);
  int get notCaptured => _count(LineState.notCaptured);

  /// Lines Pulse did not have before this statement.
  int get missing => added + notCaptured;

  /// Whether any other source saw this account in the period. Without one the
  /// statement is the only record and a percentage would only say "0%".
  bool get hadCapture => matched > 0 || extras.isNotEmpty || late.isNotEmpty;

  /// Share of purchases on the statement that Pulse had already, 0 to 100.
  /// Null when there is nothing to compare against.
  int? get matchedPercent {
    final total = matched + missing;
    if (total == 0 || !hadCapture) return null;
    return (matched * 100 / total).round();
  }
}

/// Compares [lines] with [txns] (this account's live transactions around the
/// statement period). [periodStart] and [periodEnd] bound the "captured, not
/// on the statement" check.
ReconOutcome matchStatement({
  required List<ReconLineIn> lines,
  required List<ReconTxnIn> txns,
  required CalDate? periodStart,
  required CalDate? periodEnd,
}) {
  final byId = {for (final t in txns) t.id: t};
  final used = <String>{};
  final result = <int, LineResult>{};

  LineResult linkedTo(ReconLineIn l, ReconTxnIn t) => LineResult(
    l.index,
    t.capturedElsewhere ? LineState.matched : LineState.added,
    txnId: t.id,
  );

  // 1. Lines the importer already tied to a transaction keep that tie.
  for (final l in lines) {
    final id = l.txnId;
    if (id == null) continue;
    final t = byId[id];
    if (t == null) {
      result[l.index] = LineResult(l.index, LineState.dismissed);
    } else if (used.add(id)) {
      result[l.index] = linkedTo(l, t);
    }
  }

  // 2. The rest are paired by amount, day and merchant, best first.
  final loose = [
    for (final l in lines)
      if (!result.containsKey(l.index)) l,
  ];
  final free = [
    for (final t in txns)
      if (!used.contains(t.id)) t,
  ];
  final pairs = dd.matchLines(
    [
      for (final l in loose)
        dd.StatementLine(
          postedOn: l.postedOn,
          description: l.description,
          amountMinor: l.amountMinor,
          currency: l.currency,
          direction: l.direction,
          foreignAmountMinor: l.foreignAmountMinor,
          foreignCurrency: l.foreignCurrency,
        ),
    ],
    [
      for (final t in free)
        dd.TxnLike(
          postedAt: t.postedAt,
          amountMinor: t.amountMinor,
          currency: t.currency,
          direction: t.direction,
          merchantRaw: t.merchant,
        ),
    ],
  );
  for (final m in pairs) {
    final l = loose[m.lineIndex], t = free[m.txnIndex];
    used.add(t.id);
    result[l.index] = linkedTo(l, t);
  }
  for (final l in loose) {
    result.putIfAbsent(
      l.index,
      () => LineResult(
        l.index,
        l.ownTransfer ? LineState.ownTransfer : LineState.notCaptured,
      ),
    );
  }

  // 3. Captured in the period, absent from the statement.
  final extras = <String>[], late = <String>[];
  if (periodStart != null && periodEnd != null) {
    final lateFrom = periodEnd.addDays(1 - postingLagDays);
    for (final t in txns) {
      if (used.contains(t.id) ||
          t.statementLocked ||
          t.acknowledged ||
          !t.capturedElsewhere) {
        continue;
      }
      final d = toDubaiDate(t.postedAt);
      if (d.compareTo(periodStart) < 0 || d.compareTo(periodEnd) > 0) continue;
      (d.compareTo(lateFrom) >= 0 ? late : extras).add(t.id);
    }
  }

  return ReconOutcome(
    lines: [for (final l in lines) result[l.index]!],
    extras: extras,
    late: late,
    suggestions: _suggest(lines, result, byId, extras),
  );
}

/// Pairs each statement-created row with the captured row it most likely
/// duplicates: same direction and merchant, amount within [amountDriftShare]
/// (or [finalBillShare] for a clear merchant match) or the same amount a few
/// days apart.
List<MergeSuggestion> _suggest(
  List<ReconLineIn> lines,
  Map<int, LineResult> result,
  Map<String, ReconTxnIn> byId,
  List<String> extras,
) {
  final cands = <(int score, int line, String added, String cap, String why)>[];
  for (final l in lines) {
    final r = result[l.index]!;
    if (r.state != LineState.added || r.txnId == null) continue;
    for (final id in extras) {
      final t = byId[id]!;
      if (t.direction != l.direction) continue;
      final score = dd.merchantScore(t.merchant, l.description);
      if (score == null || score < dd.minMerchantScore) continue;
      final gap = toDubaiDate(t.postedAt).daysSince(l.postedOn).abs();
      final diff = (t.amountMinor - l.amountMinor).abs();
      final share = l.amountMinor == 0 ? 1.0 : diff / l.amountMinor;
      String? why;
      if (diff == 0 && gap <= looseWindowDays) {
        why =
            'Same amount, ${gap == 0 ? 'same day' : '${counted(gap, 'day')} apart'}';
      } else if (share <= amountDriftShare && gap <= dd.dateWindowDays) {
        why = 'Amount differs slightly (card conversion or rounding)';
      } else if (share <= finalBillShare &&
          gap <= dd.dateWindowDays &&
          score >= _finalBillMerchantScore) {
        why = 'Amount differs (a tip or the final bill)';
      }
      if (why == null) continue;
      cands.add((
        score - gap - (diff == 0 ? 0 : 5),
        l.index,
        r.txnId!,
        id,
        why,
      ));
    }
  }
  cands.sort((a, b) {
    final c = b.$1.compareTo(a.$1);
    return c != 0 ? c : a.$2.compareTo(b.$2);
  });
  final usedLine = <int>{}, usedCap = <String>{};
  final out = <MergeSuggestion>[];
  for (final c in cands) {
    if (usedLine.contains(c.$2) || usedCap.contains(c.$4)) continue;
    usedLine.add(c.$2);
    usedCap.add(c.$4);
    out.add(
      MergeSuggestion(
        lineIndex: c.$2,
        addedTxnId: c.$3,
        capturedTxnId: c.$4,
        why: c.$5,
      ),
    );
  }
  out.sort((a, b) => a.lineIndex.compareTo(b.lineIndex));
  return out;
}
