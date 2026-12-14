/// Structured Ask Pulse answers: a table/card, not a paragraph.
///
/// Rules/tools build these from real records; the model never invents rows,
/// amounts or totals. The sheet renders date + merchant/bank logo + name +
/// amount rows, filter chips, a total footer and a provenance line.
library;

enum AnswerRowKind { merchant, bank, other }

class AnswerRow {
  const AnswerRow({
    required this.name,
    required this.amountMinor,
    this.date,
    this.kind = AnswerRowKind.merchant,
    this.detail,
    this.issuer,
    this.categoryId,
    this.trailingLabel,
    this.trailingUrgent = false,
  });
  final String name;

  /// Signed minor units (fils). Totals are summed from rows, never stated.
  final int amountMinor;
  final DateTime? date;
  final AnswerRowKind kind;
  final String? detail;

  /// Issuer for bank rows, so the sheet shows the bank's own logo
  /// (BankMark) instead of a merchant mark. Falls back to [name].
  final String? issuer;

  /// Spend-category id for the row's mark, when known. Null means the sheet
  /// must use a neutral mark — never guess a category (it used to render
  /// every merchant and every category row as Bills, which could also pick
  /// the wrong shop logo domain).
  final String? categoryId;

  /// Shown instead of the amount when the row's point is not money
  /// (a benefit: "3 left", "expires in 5d"). Null = show the amount.
  /// Never put a made-up AED figure where this belongs.
  final String? trailingLabel;
  final bool trailingUrgent;
}

class AnswerFilter {
  const AnswerFilter(this.label, this.withinDays);
  final String label;

  /// Rows dated within this many days of the card's [AnswerCard.asOf];
  /// null = all rows.
  final int? withinDays;
}

class AnswerCard {
  const AnswerCard({
    required this.eyebrow,
    required this.headline,
    required this.rows,
    required this.provenance,
    required this.asOf,
    this.filters = const [],
    this.followUps = const [],
    this.totalLabel = 'Total',
    this.rowNoun = 'payment',
    this.confidence = 'Exact from your records',
    this.sumRows = true,
    this.showTotal = true,
  });

  /// e.g. "DUE · 13–27 DEC"
  final String eyebrow;

  /// e.g. "2 payments, both on 17 Dec"
  final String headline;
  final List<AnswerRow> rows;

  /// Where the numbers came from, e.g. "From your cards + subscriptions".
  final String provenance;
  final DateTime asOf;
  final List<AnswerFilter> filters;
  final List<String> followUps;
  final String totalLabel;

  /// What one row is, for the footer count ("3 subscriptions").
  final String rowNoun;

  /// How sure the numbers are, in plain words: exact records vs an
  /// estimate from card rates. Never a model-stated percentage.
  final String confidence;

  /// False for ranked answers (best card): the big number is the top
  /// row, never a sum of alternatives.
  final bool sumRows;

  /// False when there is no honest money total (benefits): the headline
  /// is the hero and no AED 0 total/footer is printed.
  final bool showTotal;

  List<AnswerRow> rowsFor(AnswerFilter? f) {
    if (f?.withinDays == null) return rows;
    final today = DateTime(asOf.year, asOf.month, asOf.day);
    final end = today.add(Duration(days: f!.withinDays!));
    return [
      for (final r in rows)
        // "Due this week" is today..today+N: a row already past (a stale
        // subscription date) is not due this week and must not inflate it.
        if (r.date != null &&
            !DateTime(
              r.date!.year,
              r.date!.month,
              r.date!.day,
            ).isBefore(today) &&
            !r.date!.isAfter(end))
          r,
    ];
  }

  int totalMinorFor(AnswerFilter? f) {
    final rs = rowsFor(f);
    if (!sumRows) return rs.isEmpty ? 0 : rs.first.amountMinor;
    return rs.fold(0, (a, r) => a + r.amountMinor);
  }

  int get totalMinor => totalMinorFor(null);
}
