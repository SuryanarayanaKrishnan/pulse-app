/// Tabby pay-later emails (pure, no I/O).
///
/// Two wordings, both seen in real Tabby Payments emails:
///
///  * "There's a payment coming up": "Your Example Shop payment of 25.00 is due in 5
///    days." followed by the whole schedule, one "date amount" pair per
///    instalment, and "Total order amount". Sent a few days before each
///    instalment; asking for more days to pay re-sends the new schedule.
///  * "Thanks for your payment": "Here's your receipt for Example Shop." with "Paid
///    today", "Total due" and "Next payment".
///
/// Amounts carry no currency (AED). The order number is deliberately never
/// read, so it can never be stored or leak into a fixture.
library;

import 'dates.dart';

class ScheduledInstalment {
  const ScheduledInstalment(this.dueOn, this.amountMinor);
  final CalDate dueOn;
  final int amountMinor;
}

class TabbySchedule {
  const TabbySchedule({
    required this.merchant,
    required this.items,
    required this.nextDueOn,
  });
  final String merchant;

  /// Every instalment of the order, oldest first.
  final List<ScheduledInstalment> items;

  /// The instalment the email is about; the ones before it are already paid.
  /// Null when the email gives no day count.
  final CalDate? nextDueOn;

  int get totalMinor => items.fold(0, (a, i) => a + i.amountMinor);

  /// Same order, same schedule: lets a re-sent email update the plan.
  String get key =>
      '${merchant.toLowerCase()}|${items.first.dueOn.toIso()}|$totalMinor';
}

class TabbyReceipt {
  const TabbyReceipt({
    required this.merchant,
    required this.paidMinor,
    this.nextPaymentOn,
  });
  final String merchant;
  final int paidMinor;
  final CalDate? nextPaymentOn;
}

const _months = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, //
  'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
};

String _flat(String s) => s
    .replaceAll(RegExp(r'<[^>]+>'), ' ')
    .replaceAll('&#39;', "'")
    .replaceAll('&amp;', '&')
    .replaceAll(RegExp(r'[\u200b-\u200f\u034f\u00ad]'), '')
    .replaceAll('\u2019', "'")
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

int? _minor(String s) {
  final parts = s.replaceAll(',', '').split('.');
  final whole = int.tryParse(parts[0]);
  if (whole == null) return null;
  final frac = parts.length > 1 ? parts[1] : '';
  final cents = int.tryParse(('${frac}00').substring(0, 2));
  return cents == null ? null : whole * 100 + cents;
}

CalDate? _date(String day, String mon, String year) {
  final m = _months[mon.substring(0, 3).toLowerCase()];
  final d = int.tryParse(day), y = int.tryParse(year);
  if (m == null || d == null || y == null) return null;
  final t = DateTime.utc(y, m, d);
  return t.month == m ? CalDate(y, m, d) : null;
}

final _head = RegExp(
  r"Your (.+?) payment of ([\d,]+(?:\.\d{1,2})?) is due (in (\d+) days?|today|tomorrow)",
  caseSensitive: false,
);
final _pair = RegExp(r'(\d{1,2}) ([A-Za-z]{3,9}),? (\d{4}) ([\d,]+\.\d{2})');
final _order = RegExp(
  r'Total order amount ([\d,]+\.\d{2})',
  caseSensitive: false,
);

/// The schedule in a "payment coming up" email, or null. Returns null rather
/// than guess: the instalments must be in date order and add up to the
/// order total when the email states it.
TabbySchedule? parseTabbySchedule(String text, {required DateTime receivedAt}) {
  final t = _flat(text);
  final head = _head.firstMatch(t);
  if (head == null ||
      !RegExp('payment coming up', caseSensitive: false).hasMatch(t)) {
    return null;
  }
  final items = <ScheduledInstalment>[];
  for (final m in _pair.allMatches(t.substring(head.end))) {
    final d = _date(m[1]!, m[2]!, m[3]!), a = _minor(m[4]!);
    if (d == null || a == null || a <= 0) return null;
    items.add(ScheduledInstalment(d, a));
  }
  if (items.length < 2) return null;
  for (var i = 1; i < items.length; i++) {
    if (items[i].dueOn <= items[i - 1].dueOn) return null;
  }
  final order = _order.firstMatch(t);
  final total = items.fold<int>(0, (a, i) => a + i.amountMinor);
  if (order != null && _minor(order[1]!) != total) return null;

  final today = CalDate(receivedAt.year, receivedAt.month, receivedAt.day);
  final when = head[3]!.toLowerCase();
  final days = when == 'today'
      ? 0
      : when == 'tomorrow'
      ? 1
      : int.tryParse(head[4] ?? '');
  CalDate? next;
  if (days != null) {
    final target = today.addDays(days);
    next = items.where((i) => i.dueOn == target).firstOrNull?.dueOn;
    // The day count and the schedule must agree, or the email is not read.
    if (next == null) return null;
  }
  return TabbySchedule(
    merchant: head[1]!.trim(),
    items: items,
    nextDueOn: next,
  );
}

final _receipt = RegExp(
  r"receipt for (.+?)\.? (?:Manage|Order|Paid)",
  caseSensitive: false,
);
final _paid = RegExp(
  r'Paid today ([\d,]+(?:\.\d{1,2})?)',
  caseSensitive: false,
);
final _next = RegExp(
  r'Next payment (\d{1,2}) ([A-Za-z]{3,9}),? (\d{4})',
  caseSensitive: false,
);

/// A "Thanks for your payment" receipt for one instalment, or null.
TabbyReceipt? parseTabbyReceipt(String text) {
  final t = _flat(text);
  if (!RegExp('Thanks for your payment', caseSensitive: false).hasMatch(t)) {
    return null;
  }
  final m = _receipt.firstMatch(t), p = _paid.firstMatch(t);
  if (m == null || p == null) return null;
  final minor = _minor(p[1]!);
  if (minor == null || minor <= 0) return null;
  final n = _next.firstMatch(t);
  return TabbyReceipt(
    merchant: m[1]!.trim(),
    paidMinor: minor,
    nextPaymentOn: n == null ? null : _date(n[1]!, n[2]!, n[3]!),
  );
}
