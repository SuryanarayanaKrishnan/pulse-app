/// Tabby pay-in-4: a purchase split into dated instalments (pure, no I/O).
///
/// The schedule is typed in by the person (or read from an order email once
/// its wording is known); this module only splits, reminds and matches.
library;

import 'dates.dart';
import 'dues.dart' show aed;
import 'rewards.dart' show daysInMonth;
import 'valuation.dart' show notificationIdFor;

/// Days before the due date an instalment reminder fires (09:00 local).
const instalmentReminderOffsets = [1, 0];

/// A payment is matched to an instalment when it posted within this many days
/// of the due date.
const instalmentMatchDays = 4;

class Instalment {
  const Instalment({
    required this.dueOn,
    required this.amountMinor,
    this.paidOn,
    this.paidTxId,
  });
  final CalDate dueOn;
  final int amountMinor;

  /// Set when paid, by a matched payment or by the person.
  final CalDate? paidOn;

  /// The transaction that paid it; null when marked by hand.
  final String? paidTxId;

  bool get paid => paidOn != null;

  Instalment copyWith({
    CalDate? paidOn,
    String? paidTxId,
    bool unpay = false,
  }) => Instalment(
    dueOn: dueOn,
    amountMinor: amountMinor,
    paidOn: unpay ? null : (paidOn ?? this.paidOn),
    paidTxId: unpay ? null : (paidTxId ?? this.paidTxId),
  );

  Map<String, Object?> toJson() => {
    'due_on': dueOn.toIso(),
    'amount_minor': amountMinor,
    'paid_on': paidOn?.toIso(),
    'paid_tx': paidTxId,
  };

  static Instalment? fromJson(Object? j) {
    if (j is! Map) return null;
    final due = _date(j['due_on']), amount = j['amount_minor'];
    if (due == null || amount is! int) return null;
    return Instalment(
      dueOn: due,
      amountMinor: amount,
      paidOn: _date(j['paid_on']),
      paidTxId: j['paid_tx'] as String?,
    );
  }
}

CalDate? _date(Object? v) {
  if (v is! String) return null;
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(v);
  return m == null
      ? null
      : CalDate(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}

class InstalmentPlan {
  const InstalmentPlan({
    required this.id,
    required this.merchant,
    required this.items,
    this.key,
    this.paidWithCardId,
  });
  final String id, merchant;

  /// The card the instalments are paid from (a SIB card paying Tabby), when
  /// known: picked by the person or seen on a matched payment. The debt is
  /// Tabby's; this card only funds it.
  final String? paidWithCardId;

  /// Identifies the order a schedule email described, so a re-sent email
  /// updates this plan instead of adding another. Null for typed-in plans.
  final String? key;
  final List<Instalment> items;

  int get totalMinor => items.fold(0, (a, i) => a + i.amountMinor);
  int get remainingMinor =>
      items.where((i) => !i.paid).fold(0, (a, i) => a + i.amountMinor);
  bool get done => items.every((i) => i.paid);

  InstalmentPlan withItems(List<Instalment> next) => InstalmentPlan(
    id: id,
    merchant: merchant,
    items: next,
    key: key,
    paidWithCardId: paidWithCardId,
  );

  InstalmentPlan withPaidWith(String? cardId) => InstalmentPlan(
    id: id,
    merchant: merchant,
    items: items,
    key: key,
    paidWithCardId: cardId,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'merchant': merchant,
    'key': key,
    'paid_with': paidWithCardId,
    'items': [for (final i in items) i.toJson()],
  };

  static InstalmentPlan? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String || j['items'] is! List) return null;
    final items = [for (final i in j['items'] as List) ?Instalment.fromJson(i)];
    if (items.isEmpty) return null;
    return InstalmentPlan(
      id: j['id'] as String,
      merchant: (j['merchant'] as String?) ?? 'Tabby',
      items: items,
      key: j['key'] as String?,
      paidWithCardId: j['paid_with'] as String?,
    );
  }
}

/// [first] plus [months] whole months, clamped to the month's length.
CalDate addMonths(CalDate first, int months) {
  final idx = first.year * 12 + first.month - 1 + months;
  final y = idx ~/ 12, m = idx % 12 + 1;
  final d = first.day > daysInMonth(y, m) ? daysInMonth(y, m) : first.day;
  return CalDate(y, m, d);
}

/// Splits [totalMinor] into [count] instalments, the first due on [first],
/// then every [everyDays] days, or monthly when [everyDays] is null. Cents
/// that do not divide evenly go on the first instalment, so they add up.
List<Instalment> splitInstalments({
  required int totalMinor,
  required CalDate first,
  int count = 4,
  int? everyDays,
}) {
  final base = totalMinor ~/ count;
  final extra = totalMinor - base * count;
  return [
    for (var i = 0; i < count; i++)
      Instalment(
        dueOn: everyDays == null
            ? addMonths(first, i)
            : first.addDays(everyDays * i),
        amountMinor: base + (i == 0 ? extra : 0),
      ),
  ];
}

/// A payment that could settle an instalment.
class InstalmentPayment {
  const InstalmentPayment({
    required this.txId,
    required this.amountMinor,
    required this.on,
    this.cardId,
  });
  final String txId;
  final int amountMinor;
  final CalDate on;

  /// The card the payment was taken from, when it was a card.
  final String? cardId;
}

/// Marks instalments paid by matching payments (same amount, within
/// [instalmentMatchDays] of the due date). Each payment settles one
/// instalment; the closest due date wins. A plan with no paying card yet
/// takes the card of its first matched payment. Returns the updated plans.
List<InstalmentPlan> matchInstalmentPayments(
  List<InstalmentPlan> plans,
  List<InstalmentPayment> payments,
) {
  final used = <String>{
    for (final p in plans)
      for (final i in p.items)
        if (i.paidTxId != null) i.paidTxId!,
  };
  final out = <InstalmentPlan>[];
  for (final plan in plans) {
    final items = [...plan.items];
    var paidWith = plan.paidWithCardId;
    for (var k = 0; k < items.length; k++) {
      final it = items[k];
      if (it.paid) continue;
      InstalmentPayment? best;
      var bestGap = instalmentMatchDays + 1;
      for (final p in payments) {
        if (used.contains(p.txId) || p.amountMinor != it.amountMinor) continue;
        final gap = p.on.daysSince(it.dueOn).abs();
        if (gap < bestGap) {
          best = p;
          bestGap = gap;
        }
      }
      if (best != null) {
        used.add(best.txId);
        items[k] = it.copyWith(paidOn: best.on, paidTxId: best.txId);
        paidWith ??= best.cardId;
      }
    }
    out.add(plan.withItems(items).withPaidWith(paidWith));
  }
  return out;
}

class InstalmentReminder {
  const InstalmentReminder({
    required this.planId,
    required this.index,
    required this.offset,
    required this.at,
    required this.title,
    required this.body,
  });
  final String planId;
  final int index, offset;
  final DateTime at;
  final String title, body;

  int get notificationId => instalmentNotificationId(planId, index, offset);
}

int instalmentNotificationId(String planId, int index, int offset) =>
    notificationIdFor('tabby-inst:$planId:$index:$offset');

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// Notifications for every unpaid instalment whose moment is still ahead.
List<InstalmentReminder> planInstalmentReminders(
  List<InstalmentPlan> plans,
  DateTime now,
) {
  final out = <InstalmentReminder>[];
  for (final p in plans) {
    for (var i = 0; i < p.items.length; i++) {
      final it = p.items[i];
      if (it.paid) continue;
      for (final offset in instalmentReminderOffsets) {
        final day = it.dueOn.addDays(-offset);
        final at = DateTime(day.year, day.month, day.day, 9);
        if (!at.isAfter(now)) continue;
        final when = offset == 0 ? 'today' : 'tomorrow';
        out.add(
          InstalmentReminder(
            planId: p.id,
            index: i,
            offset: offset,
            at: at,
            title: 'Tabby instalment due $when',
            body:
                '${aed(it.amountMinor)} for ${p.merchant}, '
                'payment ${i + 1} of ${p.items.length}, due '
                '${it.dueOn.day} ${_months[it.dueOn.month - 1]}.',
          ),
        );
      }
    }
  }
  return out;
}
