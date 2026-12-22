/// Structured Ask Pulse answers: a lead sentence, a hero figure, a list
/// (or a verdict, or a comparison), where the numbers came from and how
/// they were worked out. Not a paragraph.
///
/// Rules/tools build these from real records; the model never invents rows,
/// amounts or totals. The sheet renders them with the widgets in
/// lib/features/assistant/answers/. [AssistantTurn.say] stays the plain
/// text fallback (and what the chat history keeps).
library;

/// Which question an answer is for, so the sheet can pick the right body.
enum AnswerKind {
  due,
  subscriptions,
  spend,
  payments,
  compare,
  afford,
  safeToSpend,
  balances,
  transaction,
  cashback,
  bestCard,
  benefits,
}

/// One run of the lead sentence; [bold] runs carry the key facts.
class LeadPart {
  const LeadPart(this.text, {this.bold = false});
  final String text;
  final bool bold;

  @override
  bool operator ==(Object other) =>
      other is LeadPart && other.text == text && other.bold == bold;
  @override
  int get hashCode => Object.hash(text, bold);
  @override
  String toString() => bold ? '**$text**' : text;
}

/// Builds a lead from light markup: `**2 payments**, both on **17 Dec**.`
/// Only `**` is special, so amounts and names pass through untouched.
List<LeadPart> leadOf(String marked) {
  final parts = <LeadPart>[];
  final bits = marked.split('**');
  for (var i = 0; i < bits.length; i++) {
    if (bits[i].isEmpty) continue;
    parts.add(LeadPart(bits[i], bold: i.isOdd));
  }
  return parts;
}

/// The lead as plain text (accessibility, tests, history).
String leadText(List<LeadPart> parts) => parts.map((p) => p.text).join();

/// "Can I afford it?" in one word.
enum AnswerVerdict { yes, almost, notYet }

/// One number behind a verdict or a comparison: "Free until payday
/// AED 1,240". [amountMinor] null means [text] carries the value
/// ("9 days"). [barMinor] draws a comparison bar against the largest one.
class AnswerFact {
  const AnswerFact(
    this.label, {
    this.amountMinor,
    this.text,
    this.strong = false,
    this.bar = false,
  });
  final String label;
  final int? amountMinor;
  final String? text;

  /// The fact the answer turns on (drawn in ink, the rest muted).
  final bool strong;

  /// Drawn as a bar, scaled against the other bars in the card.
  final bool bar;
}

enum AnswerRowKind {
  merchant,
  bank,
  other,

  /// "12 more payments": the rows not listed, summed, so the total stays
  /// exact without a 40-row list.
  more,
}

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
    this.flagged = false,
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

  /// Worth a look (over budget, price went up): the "flagged" filter.
  final bool flagged;
}

class AnswerFilter {
  const AnswerFilter(this.label, this.withinDays)
    : pastDays = null,
      flaggedOnly = false;

  /// Rows dated within the last [pastDays] days, today included.
  const AnswerFilter.past(this.label, int this.pastDays)
    : withinDays = null,
      flaggedOnly = false;

  /// Rows marked [AnswerRow.flagged].
  const AnswerFilter.flagged(this.label)
    : withinDays = null,
      pastDays = null,
      flaggedOnly = true;

  final String label;

  /// Rows dated within this many days of the card's [AnswerCard.asOf];
  /// null = all rows.
  final int? withinDays;
  final int? pastDays;
  final bool flaggedOnly;
}

class AnswerCard {
  const AnswerCard({
    required this.eyebrow,
    required this.headline,
    required this.rows,
    required this.provenance,
    required this.asOf,
    this.kind = AnswerKind.due,
    this.lead = const [],
    this.heroAmountMinor,
    this.heroContext,
    this.listTitle,
    this.from,
    this.to,
    this.workings = const [],
    this.verdict,
    this.facts = const [],
    this.filters = const [],
    this.followUps = const [],
    this.totalLabel = 'Total',
    this.rowNoun = 'payment',
    this.confidence = 'Exact from your records',
    this.sumRows = true,
    this.showTotal = true,
    this.showHero = true,
    this.currency = 'AED',
  });

  final AnswerKind kind;

  /// The currency every amount on the card is in (#584): the home currency
  /// for spending, budgets and what is due; AED for card balances, cashback
  /// and benefits, which cards bill in.
  final String currency;

  /// One sentence with the key facts in bold. Empty: [headline] is used.
  final List<LeadPart> lead;

  /// The hero figure when it is not the sum of the rows (afford: the
  /// amount asked about; safe to spend: today's figure).
  final int? heroAmountMinor;

  /// One short line under the hero, only when it is true ("Already set
  /// aside in your plan").
  final String? heroContext;

  /// Title of the list card ("Coming up"). Null: no title.
  final String? listTitle;

  /// The dates the answer covers, for the provenance line. Both null for
  /// an answer that is not about a span (your cards now).
  final DateTime? from, to;

  /// What was checked, in order, with real counts ("Read 3 cards with a
  /// due date"). Shown under "How I worked this out".
  final List<String> workings;

  /// Afford answers only.
  final AnswerVerdict? verdict;

  /// The numbers behind a verdict or a comparison.
  final List<AnswerFact> facts;

  /// False when the hero would only repeat the list (one transaction).
  final bool showHero;

  /// The hero's small-caps label with its range, e.g. "DUE · 16–30 DEC".
  final String eyebrow;

  /// Short plain summary, e.g. "2 payments, both on 17 Dec". The fallback
  /// lead when [lead] is empty.
  final String headline;
  final List<AnswerRow> rows;

  /// Where the numbers came from, e.g. "From your cards + subscriptions".
  /// The date range ([from]–[to]) is added by the sheet.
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
    if (f == null) return rows;
    final today = DateTime(asOf.year, asOf.month, asOf.day);
    DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
    if (f.flaggedOnly)
      return [
        for (final r in rows)
          if (r.flagged) r,
      ];
    if (f.pastDays != null) {
      final start = today.subtract(Duration(days: f.pastDays! - 1));
      return [
        for (final r in rows)
          if (r.date != null &&
              !day(r.date!).isBefore(start) &&
              !day(r.date!).isAfter(today))
            r,
      ];
    }
    if (f.withinDays == null) return rows;
    final end = today.add(Duration(days: f.withinDays!));
    return [
      for (final r in rows)
        // "Due this week" is today..today+N: a row already past (a stale
        // subscription date) is not due this week and must not inflate it.
        if (r.date != null &&
            !day(r.date!).isBefore(today) &&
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

  /// The hero figure: [heroAmountMinor], else the rows' total.
  int get heroMinor => heroAmountMinor ?? totalMinor;

  /// The lead to show: [lead], else [headline] as one plain run.
  List<LeadPart> get leadParts => lead.isNotEmpty ? lead : [LeadPart(headline)];

  /// True when any amount on the card has fils, so whole-dirham display
  /// would not add up; the sheet then shows two decimals.
  bool get needsDecimals =>
      rows.any((r) => r.trailingLabel == null && r.amountMinor % 100 != 0) ||
      (heroAmountMinor ?? 0) % 100 != 0 ||
      facts.any((f) => (f.amountMinor ?? 0) % 100 != 0);
}
