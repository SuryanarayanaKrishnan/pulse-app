/// Virtual round-ups, pure. Each card payment is rounded up to the next
/// step (AED 1, 5 or 10) and the difference is tallied towards one goal.
/// Pulse never holds or moves money: the tally is a suggestion of what the
/// person could move themselves, and only counts as saved once they say they
/// moved it.
///
/// Rules, so the tally is exact and repeatable:
///  * a payment already on a step adds nothing (AED 20.00 at step 5);
///  * a refund takes back the round-up of the amount refunded, so a full
///    refund reverses its payment's round-up exactly;
///  * each payment counts once, by id (merged captures share one id);
///  * the month's tally never goes below zero and stops at the monthly cap.
library;

import 'dates.dart';

/// The steps a person can round up to, in fils.
const roundUpSteps = <int>[100, 500, 1000];

/// What the person chose. Off unless they turned it on.
class RoundUpPrefs {
  const RoundUpPrefs({
    this.enabled = false,
    this.goalId,
    this.stepMinor = 500,
    this.capMinor,
    this.moved = const {},
  });

  final bool enabled;

  /// The goal the change is tallied towards.
  final String? goalId;

  /// Round each payment up to the next multiple of this (fils).
  final int stepMinor;

  /// At most this much a month; null for no cap.
  final int? capMinor;

  /// What the person said they moved, by budget month key (`YYYY-MM-01`).
  final Map<String, int> moved;

  RoundUpPrefs copyWith({
    bool? enabled,
    String? goalId,
    int? stepMinor,
    int? capMinor,
    bool clearCap = false,
    Map<String, int>? moved,
  }) => RoundUpPrefs(
    enabled: enabled ?? this.enabled,
    goalId: goalId ?? this.goalId,
    stepMinor: stepMinor ?? this.stepMinor,
    capMinor: clearCap ? null : (capMinor ?? this.capMinor),
    moved: moved ?? this.moved,
  );

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'goalId': goalId,
    'stepMinor': stepMinor,
    'capMinor': capMinor,
    'moved': moved,
  };

  static RoundUpPrefs fromJson(Object? raw) {
    if (raw is! Map) return const RoundUpPrefs();
    final step = raw['stepMinor'];
    final cap = raw['capMinor'];
    final moved = raw['moved'];
    return RoundUpPrefs(
      enabled: raw['enabled'] == true,
      goalId: raw['goalId'] is String ? raw['goalId'] as String : null,
      stepMinor: step is int && roundUpSteps.contains(step) ? step : 500,
      capMinor: cap is int && cap > 0 ? cap : null,
      moved: {
        if (moved is Map)
          for (final e in moved.entries)
            if (e.value is int && (e.value as int) > 0)
              '${e.key}': e.value as int,
      },
    );
  }
}

/// What rounding [amountMinor] up to [stepMinor] adds: 0 when it is already
/// on a step.
int roundUpOf(int amountMinor, int stepMinor) {
  if (amountMinor <= 0 || stepMinor <= 0) return 0;
  final r = amountMinor % stepMinor;
  return r == 0 ? 0 : stepMinor - r;
}

/// One card payment or refund, as the tally reads it.
class RoundUpLine {
  const RoundUpLine({
    required this.id,
    required this.amountMinor,
    required this.on,
    this.refund = false,
  });
  final String id;

  /// Always positive.
  final int amountMinor;
  final CalDate on;
  final bool refund;
}

class RoundUpTally {
  const RoundUpTally({
    required this.rawMinor,
    required this.tallyMinor,
    required this.payments,
    required this.refunds,
    required this.capMinor,
    required this.movedMinor,
  });

  /// Before the cap.
  final int rawMinor;

  /// After the cap: what the month rounded up.
  final int tallyMinor;

  /// Payments that added something, and refunds that took some back.
  final int payments, refunds;
  final int? capMinor;

  /// What the person already said they moved this month.
  final int movedMinor;

  bool get capReached => capMinor != null && rawMinor >= capMinor!;

  /// What they could still move this month.
  int get toMoveMinor {
    final left = tallyMinor - movedMinor;
    return left < 0 ? 0 : left;
  }
}

/// The tally of [lines] dated from [start] up to (not including) [end].
RoundUpTally tallyRoundUps(
  Iterable<RoundUpLine> lines, {
  required CalDate start,
  required CalDate end,
  required int stepMinor,
  int? capMinor,
  int movedMinor = 0,
}) {
  final seen = <String>{};
  var raw = 0, payments = 0, refunds = 0;
  for (final l in lines) {
    if (l.on < start || !(l.on < end)) continue;
    if (!seen.add(l.id)) continue;
    final r = roundUpOf(l.amountMinor, stepMinor);
    if (r == 0) continue;
    if (l.refund) {
      raw -= r;
      refunds++;
    } else {
      raw += r;
      payments++;
    }
  }
  if (raw < 0) raw = 0;
  final capped = capMinor != null && raw > capMinor ? capMinor : raw;
  return RoundUpTally(
    rawMinor: raw,
    tallyMinor: capped,
    payments: payments,
    refunds: refunds,
    capMinor: capMinor,
    movedMinor: movedMinor,
  );
}
