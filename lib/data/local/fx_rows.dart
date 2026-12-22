/// Foreign-currency ledger rows as AED, shared by every place that totals
/// spend: the repository (budgets, Home, cash flow) and the card engines
/// (cashback caps, statement cycles, fee waivers, monthly review). Before
/// this lived only in the repository, so a USD purchase counted in the budget
/// but not toward the card's cashback cap or its fee-waiver spend.
library;

import 'dart:convert';

import '../../core/engine/prices.dart';
import 'database.dart';

final _billedTag = RegExp(r'"aed_billed:(\d+)"');

/// [t] in [target] (a currency code such as `AED` or `INR`). Same rules as
/// [rowInAed], generalised: the AED the bank billed (an `aed_billed:` tag) is
/// exact only when [target] is AED; for any other target that billed AED is
/// crossed to [target] with [PriceBook.fxTo] and the row is marked
/// approximate. Without a billed tag [book]'s cross rate is used (approximate).
/// A row with no rate stays in its own currency (callers leave it out of
/// totals). The original amount rides along as an `fx:CCY:minor:exact|approx`
/// tag.
TxRow rowInCurrency(TxRow t, String target, PriceBook book) {
  if (t.currency == target) return t;
  final toAed = target.toUpperCase() == 'AED';
  final billed = _billedTag.firstMatch(t.tags);
  final int? amount;
  final bool exact;
  if (billed != null && toAed) {
    amount = int.parse(billed.group(1)!);
    exact = true;
  } else if (billed != null) {
    final rate = book.fxTo('AED', target);
    amount = rate == null ? null : (int.parse(billed.group(1)!) * rate).round();
    exact = false;
  } else {
    final rate = book.fxTo(t.currency, target);
    amount = rate == null ? null : (t.amountMinor * rate).round();
    exact = false;
  }
  if (amount == null) return t;
  final tags = (jsonDecode(t.tags) as List).cast<Object?>();
  return t.copyWith(
    amountMinor: amount,
    currency: target,
    tags: jsonEncode([
      ...tags,
      'fx:${t.currency}:${t.amountMinor}:${exact ? 'exact' : 'approx'}',
    ]),
  );
}

/// [rows] in [target] (see [rowInCurrency]). With [onlyTarget], rows that
/// could not be converted are dropped, which is what every total wants.
List<TxRow> rowsInCurrency(
  List<TxRow> rows,
  String target,
  PriceBook? book, {
  bool onlyTarget = false,
}) {
  if (rows.every((t) => t.currency == target)) return rows;
  final b = book ?? bundledPriceBook();
  return [
    for (final t in rows)
      if (rowInCurrency(t, target, b) case final r
          when !onlyTarget || r.currency == target)
        r,
  ];
}

/// [t] in AED. The AED the bank billed (an `aed_billed:` tag, from the alert
/// or the matched statement) is exact; otherwise [book]'s rate is used and
/// the row is marked approximate. A currency with no rate stays foreign (and
/// callers leave it out of totals). The original amount rides along as an
/// `fx:CCY:minor:exact|approx` tag. A thin wrapper over [rowInCurrency].
TxRow rowInAed(TxRow t, PriceBook book) => rowInCurrency(t, 'AED', book);

/// [rows] in AED (see [rowInAed]). With [onlyAed], rows that could not be
/// converted are dropped, which is what every total wants.
List<TxRow> rowsInAed(
  List<TxRow> rows,
  PriceBook? book, {
  bool onlyAed = false,
}) => rowsInCurrency(rows, 'AED', book, onlyTarget: onlyAed);
