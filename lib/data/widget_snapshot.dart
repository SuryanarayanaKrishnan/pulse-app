import 'package:intl/intl.dart';

import '../core/source/payment_source.dart' show cardSourceName;
import '../core/utils/money.dart';
import 'card_util.dart';
import 'insights.dart' show SafeToSpend;
import 'models.dart';

/// What the Home Screen widget shows, worked out in Dart so the native side
/// only lays out text it is handed. Every line is final wording.
///
/// When the app lock is on, [hidden] is true and no amount, card or bill is
/// included: the widget sits outside the lock, on the Home Screen.
///
/// [sensitive] asks iOS to redact the amount, bill and picks while the phone
/// is locked (`privacySensitive`), for the Lock Screen widget families.
class WidgetSnapshot {
  const WidgetSnapshot({
    required this.hidden,
    this.sensitive = true,
    required this.headline,
    required this.amount,
    required this.caption,
    required this.dueLine,
    required this.picks,
    required this.updated,
  });

  final bool hidden;

  /// Redact amounts while the phone is locked ("Hide amounts on the lock
  /// screen").
  final bool sensitive;

  /// "Safe pace per day".
  final String headline;

  /// "AED 412", or "" when hidden or not known yet.
  final String amount;

  /// "18 days to payday" / "Open Pulse to see today's number".
  final String caption;

  /// "Next card bill: FAB Cashback, AED 2,350 on 5 Jan", or "".
  final String dueLine;

  /// Up to three "Groceries: ENBD Go4it, 5%" lines.
  final List<String> picks;

  /// "Updated 21:40".
  final String updated;

  Map<String, Object?> toJson() => {
    'v': 1,
    'hidden': hidden,
    'sensitive': sensitive,
    'headline': headline,
    'amount': amount,
    'caption': caption,
    'dueLine': dueLine,
    'picks': picks,
    'updated': updated,
  };
}

/// Builds the widget's text. [now] is the moment of the update (Dubai time
/// is the caller's job: pass `AppClock.now()`).
WidgetSnapshot buildWidgetSnapshot({
  required SafeToSpend? safe,
  required List<CreditCard> cards,
  required List<(String label, BestCardPick? pick)> best,
  required DateTime now,
  bool locked = false,
  bool hideOnLockScreen = true,
  String currency = 'AED',
}) {
  // Today's number is in the home currency [currency] (#583); the card bill
  // line stays in the card's billing currency (#581).
  final updated = 'Updated ${DateFormat('HH:mm').format(now)}';
  if (locked) {
    return WidgetSnapshot(
      hidden: true,
      sensitive: hideOnLockScreen,
      headline: 'Safe pace per day',
      amount: '',
      caption: 'Open Pulse to see today’s number',
      dueLine: '',
      picks: const [],
      updated: updated,
    );
  }

  final today = DateTime(now.year, now.month, now.day);
  final String amount;
  final String caption;
  if (safe == null) {
    amount = '';
    caption = 'Open Pulse to work out today’s number';
  } else if (!safe.known) {
    // No balance and no budget yet: not known is not AED 0 (#728).
    amount = '';
    caption = 'Open Pulse to set up today’s number';
  } else {
    amount = Money.fmt(
      safe.today < 0 ? 0 : safe.today,
      currency,
      decimals: false,
    );
    final d = safe.daysLeft;
    final until = safe.nextPayday != null ? 'payday' : 'month end';
    caption = d <= 0
        ? 'Last day before $until'
        : '$d ${d == 1 ? 'day' : 'days'} to $until';
  }

  final bill = nextCardBill(cards, today: today);
  final dueLine = bill == null ? '' : 'Next card bill: $bill';

  final picks = <String>[
    for (final (label, p) in best)
      if (p != null && p.ratePct > 0 && p.earnsNow)
        '$label: ${p.name}, ${_pct(p.ratePct)}',
  ].take(3).toList();

  return WidgetSnapshot(
    hidden: false,
    sensitive: hideOnLockScreen,
    headline: 'Safe pace per day',
    amount: amount,
    caption: caption,
    dueLine: dueLine,
    picks: picks,
    updated: updated,
  );
}

String _pct(double v) {
  final r = (v * 10).round() / 10;
  return r == r.roundToDouble() ? '${r.toInt()}%' : '$r%';
}

/// The earliest card bill still ahead, with everything due that same day
/// summed: "FAB Cashback, AED 2,350 on 5 Jan", "2 cards, AED 4,100
/// tomorrow". A bill that is not in yet has a date but no amount: "FAB
/// Cashback, bill not in yet, due 5 Jan". Null when nothing is owed.
/// Overdue bills and cards with no due day are left out.
String? nextCardBill(List<CreditCard> cards, {required DateTime today}) {
  final owing = [
    for (final c in cards)
      if (c.hasDueDate && c.billState != BillState.paid)
        dueInfo(c, today: today),
  ]..removeWhere((d) => d.overdue);
  if (owing.isEmpty) return null;
  owing.sort((a, b) => a.daysLeft.compareTo(b.daysLeft));
  final first = owing.first;
  final onDay = owing.where((d) => d.daysLeft == first.daysLeft).toList();
  final same = onDay.where((d) => d.billKnown).toList();
  final total = same.fold<double>(0, (s, d) => s + d.totalDue);
  final when = first.daysLeft == 0
      ? 'today'
      : first.daysLeft == 1
      ? 'tomorrow'
      : 'on ${DateFormat('d MMM').format(first.card.dueDate)}';
  if (same.isEmpty) {
    final who = onDay.length == 1
        ? cardSourceName(first.card)
        : '${onDay.length} cards';
    return '$who, bill${onDay.length == 1 ? '' : 's'} not in yet, '
        'due ${first.daysLeft <= 1 ? when : when.substring(3)}';
  }
  final who = same.length == 1
      ? cardSourceName(first.card)
      : '${same.length} cards';
  return '$who, ${Money.aed(total, decimals: false)} $when';
}
