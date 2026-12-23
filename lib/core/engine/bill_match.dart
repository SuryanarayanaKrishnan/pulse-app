/// Which card a bill payment was for, and how much of the bill it covers
/// (#703). The bank's debit often says only "Credit card payment AED 2,450":
/// the bill itself says which card owed exactly that.
///
/// Only called for a line already read as a card payment. An ordinary
/// purchase that happens to equal a bill never gets here.
///
/// Pure Dart, no Flutter and no I/O.
library;

import 'dates.dart';

/// What a payment did to the bill.
enum BillPaymentKind { full, minimum, part, over }

/// One card's latest bill.
class OpenBill {
  const OpenBill({
    required this.accountId,
    required this.currency,
    required this.dueOn,
    this.statementOn,
    this.totalMinor,
    this.minMinor,
    this.paidMinor = 0,
  });
  final String accountId, currency;
  final CalDate dueOn;
  final CalDate? statementOn;
  final int? totalMinor, minMinor;

  /// Already paid into the card since the statement, this payment left out.
  final int paidMinor;

  int? get leftMinor => totalMinor == null
      ? null
      : (totalMinor! - paidMinor).clamp(0, totalMinor!);
  int? get leftMinMinor =>
      minMinor == null ? null : (minMinor! - paidMinor).clamp(0, minMinor!);
}

class BillMatch {
  const BillMatch(this.accountId, this.kind);
  final String accountId;

  /// Null when the card is known but its bill is not.
  final BillPaymentKind? kind;
}

class BillAnswer {
  const BillAnswer({this.match, this.choices = const []});

  /// The one card it was for.
  final BillMatch? match;

  /// Cards it could have been for, when more than one fits: ask.
  final List<String> choices;
}

/// Late payments still belong to the bill this long after the due date.
const lateBillDays = 20;

/// With no statement date, a bill opens about this long before it is due.
const billOpenDays = 25;

bool _inPeriod(OpenBill b, CalDate on) {
  final from = b.statementOn ?? b.dueOn.addDays(-billOpenDays);
  return on >= from && on <= b.dueOn.addDays(lateBillDays);
}

/// What paying [amountMinor] does to [b].
BillPaymentKind? billKind(OpenBill b, int amountMinor) {
  final left = b.leftMinor;
  if (left == null) return null;
  if (amountMinor == left) return BillPaymentKind.full;
  if (amountMinor > left) return BillPaymentKind.over;
  final min = b.leftMinMinor;
  if (min != null && min > 0 && amountMinor == min) {
    return BillPaymentKind.minimum;
  }
  return BillPaymentKind.part;
}

/// The card a payment of [amountMinor] on [on] was for. [namedCardId] is the
/// card its text names, if any; [cardIds] every card the person has.
BillAnswer matchCardBill({
  required int amountMinor,
  required String currency,
  required CalDate on,
  required List<OpenBill> bills,
  required List<String> cardIds,
  String? namedCardId,
}) {
  final open = [
    for (final b in bills)
      if (b.currency == currency && _inPeriod(b, on)) b,
  ];
  if (namedCardId != null) {
    final b = open.where((b) => b.accountId == namedCardId).firstOrNull;
    return BillAnswer(
      match: BillMatch(
        namedCardId,
        b == null ? null : billKind(b, amountMinor),
      ),
    );
  }
  final exact = [
    for (final b in open)
      if ((b.leftMinor ?? 0) > 0 && b.leftMinor == amountMinor) b,
  ];
  if (exact.length == 1) {
    return BillAnswer(
      match: BillMatch(exact.single.accountId, BillPaymentKind.full),
    );
  }
  if (exact.length > 1) {
    return BillAnswer(choices: [for (final b in exact) b.accountId]);
  }
  final minimum = [
    for (final b in open)
      if ((b.leftMinMinor ?? 0) > 0 && b.leftMinMinor == amountMinor) b,
  ];
  if (minimum.length == 1) {
    return BillAnswer(
      match: BillMatch(minimum.single.accountId, BillPaymentKind.minimum),
    );
  }
  // One card in all: it can only be that one.
  if (cardIds.length == 1) {
    final b = open.where((b) => b.accountId == cardIds.single).firstOrNull;
    return BillAnswer(
      match: BillMatch(
        cardIds.single,
        b == null ? null : billKind(b, amountMinor),
      ),
    );
  }
  return BillAnswer(
    choices: [
      for (final b in minimum.isNotEmpty ? minimum : open)
        if (minimum.isNotEmpty || (b.leftMinor ?? 0) > 0) b.accountId,
    ],
  );
}
