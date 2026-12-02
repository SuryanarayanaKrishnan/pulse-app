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

/// [t] in AED. The AED the bank billed (an `aed_billed:` tag, from the alert
/// or the matched statement) is exact; otherwise [book]'s rate is used and
/// the row is marked approximate. A currency with no rate stays foreign (and
/// callers leave it out of totals). The original amount rides along as an
/// `fx:CCY:minor:exact|approx` tag.
TxRow rowInAed(TxRow t, PriceBook book) {
  if (t.currency == 'AED') return t;
  final billed = _billedTag.firstMatch(t.tags);
  final int? aed;
  final bool exact;
  if (billed != null) {
    aed = int.parse(billed.group(1)!);
    exact = true;
  } else {
    final rate = book.fx(t.currency);
    aed = rate == null ? null : (t.amountMinor * rate).round();
    exact = false;
  }
  if (aed == null) return t;
  final tags = (jsonDecode(t.tags) as List).cast<Object?>();
  return t.copyWith(
    amountMinor: aed,
    currency: 'AED',
    tags: jsonEncode([
      ...tags,
      'fx:${t.currency}:${t.amountMinor}:${exact ? 'exact' : 'approx'}',
    ]),
  );
}

/// [rows] in AED (see [rowInAed]). With [onlyAed], rows that could not be
/// converted are dropped, which is what every total wants.
List<TxRow> rowsInAed(
  List<TxRow> rows,
  PriceBook? book, {
  bool onlyAed = false,
}) {
  if (rows.every((t) => t.currency == 'AED')) return rows;
  final b = book ?? bundledPriceBook();
  return [
    for (final t in rows)
      if (rowInAed(t, b) case final r when !onlyAed || r.currency == 'AED') r,
  ];
}
