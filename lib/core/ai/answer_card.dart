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
  });
  final String name;

  /// Signed minor units (fils). Totals are summed from rows, never stated.
  final int amountMinor;
  final DateTime? date;
  final AnswerRowKind kind;
  final String? detail;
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

  List<AnswerRow> rowsFor(AnswerFilter? f) {
    if (f?.withinDays == null) return rows;
    final end = DateTime(
      asOf.year,
      asOf.month,
      asOf.day,
    ).add(Duration(days: f!.withinDays!));
    return [
      for (final r in rows)
        if (r.date != null && !r.date!.isAfter(end)) r,
    ];
  }

  int totalMinorFor(AnswerFilter? f) =>
      rowsFor(f).fold(0, (a, r) => a + r.amountMinor);

  int get totalMinor => totalMinorFor(null);
}
