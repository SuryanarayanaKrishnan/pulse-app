import '../../core/engine/card_choice.dart';
import '../../core/source/payment_source.dart' show cardSourceName;
import '../../core/utils/money.dart';
import '../../data/card_util.dart' show rewardFor;
import '../../data/models.dart';

/// "What this changed" for one payment (prototype, tx detail + add).
///
/// Pure and honest: a line is only produced from data that exists. No
/// budget plan for the category means no invented "left" number; no known
/// card means no cashback claim; a payment outside the current month
/// never borrows this month's budget figures.
enum TxImpactKind { budget, card, provenance, excluded }

class TxImpactLine {
  const TxImpactLine(this.kind, this.text);
  final TxImpactKind kind;
  final String text;
}

String _aed(double v) => Money.aed(v, decimals: v != v.roundToDouble());

/// [v] in [currency], with fils or paise only when there are some; exactly
/// [_aed] for AED.
String _in(double v, String currency) =>
    Money.fmt(v, currency, decimals: v != v.roundToDouble());

bool _sameMonth(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month;

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// Consequence lines for [tx] as currently categorised ([category] may
/// differ from `tx.category` after an in-sheet re-categorise, so the card
/// answers the change immediately). [budget] is the current month's
/// overview and [card] the card it was paid with, when either is known.
List<TxImpactLine> txImpactLines(
  Transaction tx, {
  required SpendCategory category,
  BudgetOverview? budget,
  CreditCard? card,
  required DateTime now,
  String home = 'AED',
}) {
  // Budget figures and your share are in the home currency [home] (#583);
  // card figures stay in the card's billing currency (#581).
  final lines = <TxImpactLine>[];

  if (tx.excluded) {
    lines.add(
      const TxImpactLine(
        TxImpactKind.excluded,
        'Not counted in budgets or totals',
      ),
    );
  } else if (tx.isOwnTransfer) {
    lines.add(
      const TxImpactLine(
        TxImpactKind.excluded,
        'Money moving between your own accounts — not spending',
      ),
    );
  } else if (!tx.inHome) {
    lines.add(
      TxImpactLine(
        TxImpactKind.excluded,
        'In ${tx.chargedCurrency}, so it is listed but not added into $home '
        'totals',
      ),
    );
  } else if (tx.isIncome && !tx.refund) {
    lines.add(
      TxImpactLine(
        TxImpactKind.budget,
        'Counts as ${category.label} income, not spending',
      ),
    );
  } else {
    // Spending (a refund lowers its category instead of counting as income).
    final share = tx.spendAmount;
    final split = tx.othersShare > 0 && !tx.refund
        ? 'Your share ${_in(share, home)} counts; '
              // In the currency the payment is shown in (#635).
              '${_in(tx.shownOthersShare, tx.shownCurrency)} is owed back'
        : null;
    final line = budget?.lines
        .where((l) => l.category.id == category.id)
        .firstOrNull;
    if (_sameMonth(tx.date, now) && line != null && line.planned > 0) {
      final left = line.planned - line.spent;
      final state = left >= 0
          ? '${_in(left, home)} left'
          : '${_in(-left, home)} over plan';
      lines.add(
        TxImpactLine(
          TxImpactKind.budget,
          '${tx.refund ? 'Refund lowers ${category.label}. ' : ''}'
          '${category.label} this month: ${_in(line.spent, home)} of '
          '${_in(line.planned, home)} planned · $state'
          '${split == null ? '' : '\n$split'}',
        ),
      );
    } else if (_sameMonth(tx.date, now)) {
      lines.add(
        TxImpactLine(
          TxImpactKind.budget,
          tx.refund
              ? 'Lowers ${category.label} spending this month'
              : 'Counts toward ${category.label} this month'
                    '${split == null ? '' : ' · $split'}',
        ),
      );
    } else {
      lines.add(
        TxImpactLine(
          TxImpactKind.budget,
          'Counted in ${_months[tx.date.month - 1]} ${category.label}',
        ),
      );
    }
  }

  // Card consequence, only for a known card on a real spend.
  if (card != null &&
      !tx.isIncome &&
      !tx.excluded &&
      !tx.isOwnTransfer &&
      tx.currency == 'AED' &&
      isCardPurchase(category: category.id, merchant: tx.merchant)) {
    final back = rewardFor(card, category, tx.amount);
    final cap = card.caps[category];
    final capWords = cap == null
        ? ''
        : cap.reached
        ? ' · ${category.label} cashback cap reached'
        : ' · ${_aed(cap.remaining)} of ${category.label} cap left';
    lines.add(
      TxImpactLine(
        TxImpactKind.card,
        back >= 0.01
            ? 'Earns about ${_aed(back)} back on ${cardSourceName(card)}$capWords'
            : 'No cashback on ${cardSourceName(card)} for ${category.label}$capWords',
      ),
    );
  }

  // Provenance consequence: merged sightings are one payment, counted once.
  final wires = tx.sources.toSet();
  if (wires.length > 1) {
    lines.add(
      TxImpactLine(
        TxImpactKind.provenance,
        'Seen ${wires.length} ways (${wires.join(' + ')}) — counted once',
      ),
    );
  }
  return lines;
}

/// Live preview while adding: what Save will change, before it is tapped.
/// Null until there is an amount to talk about.
String? addImpactLine({
  required double? amount,
  required SpendCategory category,
  required bool income,
  required DateTime date,
  BudgetOverview? budget,
  CreditCard? card,
  String? merchant,
  required DateTime now,
  String home = 'AED',

  /// [amount] in the card's billing currency, AED, when it differs from the
  /// home currency figure (#633); [amount] itself when null.
  double? cardAmount,
}) {
  // [amount] is in the home currency [home] (#580), like the budget.
  if (amount == null || amount <= 0) return null;
  if (income) return 'Will count as ${category.label} income';
  final parts = <String>[];
  final line = budget?.lines
      .where((l) => l.category.id == category.id)
      .firstOrNull;
  if (_sameMonth(date, now) && line != null && line.planned > 0) {
    final leftAfter = line.planned - line.spent - amount;
    parts.add(
      leftAfter >= 0
          ? '${category.label}: ${_in(leftAfter, home)} left this month after this'
          : '${category.label}: ${_in(-leftAfter, home)} over plan after this',
    );
  } else {
    parts.add('Counts toward ${category.label}');
  }
  if (card != null &&
      isCardPurchase(category: category.id, merchant: merchant)) {
    final back = rewardFor(card, category, cardAmount ?? amount);
    if (back >= 0.01) parts.add('about ${_aed(back)} back');
  }
  return parts.join(' · ');
}
