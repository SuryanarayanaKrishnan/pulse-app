import 'models.dart';

/// How a card's automatic capture looks right now.
enum CaptureHealthLevel {
  /// Every automatic path that normally delivers is still delivering.
  healthy,

  /// A path that normally delivers has gone quiet for longer than usual.
  attention,

  /// Not enough history to know what normal is. Shown as nothing, so a
  /// rarely used card never raises a false alarm.
  learning,
}

/// The answer for one card: a level plus, when something looks wrong, a plain
/// hint about the likely fix.
class CaptureHealth {
  const CaptureHealth(
    this.level, {
    this.source,
    this.silentDays = 0,
    this.lastSeen,
    this.hint,
  });

  final CaptureHealthLevel level;

  /// The path that went quiet (attention) or most recently delivered (healthy).
  final TxSource? source;

  /// Whole days since [source] last delivered.
  final int silentDays;
  final DateTime? lastSeen;

  /// Fix hint, set only for [CaptureHealthLevel.attention].
  final String? hint;

  bool get needsAttention => level == CaptureHealthLevel.attention;
}

/// Capture paths that deliver on their own, in the order they are checked.
/// Statements are a monthly import, not a capture path, and manual entries
/// are the person's own doing, so neither counts.
const _paths = [
  TxSource.sms,
  TxSource.applePayShortcut,
  TxSource.walletNotification,
];

/// Fewest arrivals a path needs before its normal rhythm is trusted.
const int minArrivals = 4;

/// Only the most recent arrivals shape the rhythm, so a card used heavily last
/// year and rarely now is judged by now.
const int _window = 12;

/// Never warn before this many quiet days, however busy the card was.
const int minQuietDays = 7;

/// A path is quiet when its silence passes this many typical gaps.
const double _gapsBeforeWarning = 4;

/// Judges one card from its own transactions.
///
/// The normal rhythm of each path is the median gap between its recent
/// arrivals. A path warns only when it has at least [minArrivals] arrivals and
/// has been silent for [minQuietDays] and for four typical gaps. A card used
/// once a month never gets there (too few arrivals, long gaps), so rarely used
/// cards raise no false alarm.
CaptureHealth evaluateCaptureHealth({
  required List<Transaction> txs,
  required DateTime now,
  required String issuer,
}) {
  final today = DateTime(now.year, now.month, now.day);
  CaptureHealth? worst;
  double worstScore = 0;
  CaptureHealth? best;

  for (final path in _paths) {
    final days =
        txs
            .where((t) => t.source == path && !t.date.isAfter(now))
            .map((t) => DateTime(t.date.year, t.date.month, t.date.day))
            .toList()
          ..sort();
    if (days.length < minArrivals) continue;
    final recent = days.sublist(
      days.length > _window ? days.length - _window : 0,
    );
    final gaps = <int>[
      for (var i = 1; i < recent.length; i++)
        recent[i].difference(recent[i - 1]).inDays,
    ]..sort();
    final median = _median(gaps);
    final last = recent.last;
    final silent = today.difference(last).inDays;
    // Arrivals on the same day give a median of 0; treat that as one day so
    // the threshold stays at the weekly floor.
    final typical = median < 1 ? 1.0 : median;
    final threshold = _max(
      minQuietDays.toDouble(),
      typical * _gapsBeforeWarning,
    );

    final healthy = CaptureHealth(
      CaptureHealthLevel.healthy,
      source: path,
      silentDays: silent,
      lastSeen: last,
    );
    if (best == null || last.isAfter(best.lastSeen!)) best = healthy;

    if (silent >= threshold) {
      final score = silent / threshold;
      if (score > worstScore) {
        worstScore = score;
        worst = CaptureHealth(
          CaptureHealthLevel.attention,
          source: path,
          silentDays: silent,
          lastSeen: last,
          hint: captureHint(path, issuer, silent),
        );
      }
    }
  }

  if (worst != null) return worst;
  return best ?? const CaptureHealth(CaptureHealthLevel.learning);
}

/// Plain-words hint for a quiet path.
String captureHint(TxSource path, String issuer, int days) {
  final span = days == 1 ? '1 day' : '$days days';
  switch (path) {
    case TxSource.sms:
      return 'No SMS from $issuer in $span, is forwarding still on?';
    case TxSource.applePayShortcut:
      return 'No Apple Pay taps from $issuer in $span, '
          'is the Shortcut automation still on?';
    case TxSource.walletNotification:
      return 'No wallet notifications from $issuer in $span, '
          'is notification access still on?';
    case TxSource.email:
      return 'No bank emails from $issuer in $span, is Gmail still connected?';
    case TxSource.statement:
    case TxSource.emailReceipt:
    case TxSource.manual:
      return 'No captures from $issuer in $span.';
  }
}

double _median(List<int> sorted) {
  if (sorted.isEmpty) return 0;
  final mid = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[mid].toDouble()
      : (sorted[mid - 1] + sorted[mid]) / 2;
}

double _max(double a, double b) => a > b ? a : b;
