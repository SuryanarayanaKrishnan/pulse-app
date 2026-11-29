/// Reminders before a credit card's payment is due, with the amount that
/// avoids interest (pure, no I/O).
///
/// The amount comes from what the phone knows: the latest card statement, or
/// a Tabby "payment due" email. Money already paid into the card since the
/// statement (payments Pulse saw and paired as card bills) is taken off, and a
/// card that is paid in full gets no reminder at all.
///
/// Wording is careful: only the full statement amount avoids interest; the
/// minimum only avoids the late fee.
library;

import 'dates.dart';
import 'dues.dart' show aed, nextDueFromDay;
import 'valuation.dart' show notificationIdFor;

/// Days before the due date a reminder fires (09:00 local). 0 is the due day.
const dueReminderOffsets = [3, 1, 0];

const _monthNames = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// What a statement (or a due email) said about one bill.
class DueSnapshot {
  const DueSnapshot({
    required this.dueOn,
    this.totalMinor,
    this.minMinor,
    this.statementOn,
    this.source = 'statement',
  });
  final CalDate dueOn;

  /// Full statement amount: pay this to avoid interest.
  final int? totalMinor;

  /// Minimum (no-fee) amount.
  final int? minMinor;

  /// The day the statement closed, when known.
  final CalDate? statementOn;

  /// statement | email
  final String source;

  Map<String, Object?> toJson() => {
    'due_on': dueOn.toIso(),
    'total_minor': totalMinor,
    'min_minor': minMinor,
    'statement_on': statementOn?.toIso(),
    'source': source,
  };

  static DueSnapshot? fromJson(Object? j) {
    if (j is! Map) return null;
    final due = parseCalDate(j['due_on']);
    if (due == null) return null;
    return DueSnapshot(
      dueOn: due,
      totalMinor: j['total_minor'] as int?,
      minMinor: j['min_minor'] as int?,
      statementOn: parseCalDate(j['statement_on']),
      source: (j['source'] as String?) ?? 'statement',
    );
  }
}

CalDate? parseCalDate(Object? v) {
  if (v is! String) return null;
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(v);
  if (m == null) return null;
  return CalDate(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}

/// One card, as the planner needs it.
class DueCardInput {
  const DueCardInput({
    required this.accountId,
    required this.label,
    this.snapshot,
    this.dueDay,
    this.paidMinor = 0,
  });
  final String accountId;

  /// "Tabby Card ····1234".
  final String label;
  final DueSnapshot? snapshot;

  /// Day of month from the card's settings; used when no snapshot is current.
  final int? dueDay;

  /// Card payments seen since the statement closed.
  final int paidMinor;
}

/// One notification to schedule.
class DueReminder {
  const DueReminder({
    required this.accountId,
    required this.offset,
    required this.at,
    required this.title,
    required this.body,
  });
  final String accountId;
  final int offset;
  final DateTime at;
  final String title, body;

  int get notificationId => dueNotificationId(accountId, offset);
}

int dueNotificationId(String accountId, int offset) =>
    notificationIdFor('card-due:$accountId:$offset');

/// The bill to remind about for [c]: its due date and what is still owed.
class DuePlan {
  const DuePlan({
    required this.dueOn,
    this.remainingTotalMinor,
    this.remainingMinMinor,
    this.totalMinor,
    required this.paid,
  });
  final CalDate dueOn;

  /// Still to pay to clear the statement; null when no amount is known.
  final int? remainingTotalMinor, remainingMinMinor, totalMinor;

  /// Nothing left to pay on this bill.
  final bool paid;
}

/// Null when there is nothing to remind about (no due date known, the bill
/// is already past, or it is paid).
DuePlan? duePlanFor(DueCardInput c, CalDate today) {
  final s = c.snapshot;
  if (s != null && s.dueOn >= today) {
    final total = s.totalMinor;
    if (total != null) {
      final rem = total - c.paidMinor;
      if (rem <= 0)
        return DuePlan(dueOn: s.dueOn, paid: true, totalMinor: total);
      final min = s.minMinor == null
          ? null
          : (s.minMinor! - c.paidMinor).clamp(0, s.minMinor!);
      return DuePlan(
        dueOn: s.dueOn,
        paid: false,
        totalMinor: total,
        remainingTotalMinor: rem,
        remainingMinMinor: min,
      );
    }
    return DuePlan(dueOn: s.dueOn, paid: false);
  }
  final day = c.dueDay;
  if (day != null && day > 0) {
    // The last statement is old: the date is known, the amount is not.
    return DuePlan(dueOn: nextDueFromDay(today, day), paid: false);
  }
  return null;
}

String _dateText(CalDate d) => '${d.day} ${_monthNames[d.month - 1]}';

String _when(int offset) => switch (offset) {
  0 => 'today',
  1 => 'tomorrow',
  _ => 'in $offset days',
};

/// The notifications for every card, from [now] on. Cards that are paid, have
/// no due date, or whose moment already passed produce none.
List<DueReminder> planDueReminders(List<DueCardInput> cards, DateTime now) {
  final today = CalDate(now.year, now.month, now.day);
  final out = <DueReminder>[];
  for (final c in cards) {
    final plan = duePlanFor(c, today);
    if (plan == null || plan.paid) continue;
    for (final offset in dueReminderOffsets) {
      final day = plan.dueOn.addDays(-offset);
      final at = DateTime(day.year, day.month, day.day, 9);
      if (!at.isAfter(now)) continue;
      out.add(
        DueReminder(
          accountId: c.accountId,
          offset: offset,
          at: at,
          title: '${c.label} is due ${_when(offset)}',
          body: dueReminderBody(plan),
        ),
      );
    }
  }
  return out;
}

String dueReminderBody(DuePlan p) {
  final by = _dateText(p.dueOn);
  final rem = p.remainingTotalMinor;
  if (rem == null) {
    return 'Payment due $by. Add the statement in Pulse to see the exact '
        'amount that avoids interest.';
  }
  final partial = p.totalMinor != null && rem < p.totalMinor!;
  final lead = partial
      ? 'Pay ${aed(rem)} more by $by to avoid interest '
            '(${aed(p.totalMinor!)} statement, part already paid).'
      : 'Pay ${aed(rem)} in full by $by to avoid interest.';
  final min = p.remainingMinMinor;
  if (min == null) return lead;
  if (min == 0) return '$lead The minimum is already covered.';
  return '$lead The minimum ${aed(min)} only avoids the late fee.';
}
