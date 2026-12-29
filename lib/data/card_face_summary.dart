import '../core/engine/benefits_wallet.dart';
import '../core/utils/money.dart';
import 'card_glance.dart';
import 'card_util.dart' show billNotInYet;
import 'models.dart';

/// What a card's face in the stack must say at a glance (user spec,
/// 2026-12-13): due date and amount, minimum due, cashback hit against its
/// cap as a ring, utilisation, best use, and a dot when a benefit is ready.
/// Pure derivation from [CardGlance] so the stack, the glance list and the
/// detail header can never disagree, and so it is unit-testable without
/// widgets. Nothing is invented: unknown minimums and missing caps say so.
enum CardDueState {
  overdue,
  dueToday,
  dueSoon,
  dueLater,
  nothingDue,
  billUnknown,
  noDueDay,
}

class CardFaceSummary {
  const CardFaceSummary({
    required this.state,
    required this.dueChip,
    required this.minLabel,
    required this.capRing,
    required this.capLabel,
    required this.utilisation,
    required this.bestFor,
    required this.benefitReady,
    required this.semantics,
  });

  final CardDueState state;

  /// Short pill for the visible top edge of a stacked card,
  /// e.g. "Due in 4d · AED 2,340", "Overdue 2d · AED 900", "Paid up",
  /// "Bill not in yet, due 5 Jan".
  final String dueChip;

  /// "Min AED 120" or "Min on statement" (never a fake AED 0).
  final String minLabel;

  /// 0..1 of the tightest cashback cap used; null when the card has no cap.
  final double? capRing;

  /// "AED 89 cap left", "Cap hit", or "No cap".
  final String capLabel;

  /// 0..1 balance over limit.
  final double utilisation;

  final List<String> bestFor;

  /// A voucher/lounge benefit is ready to use (from the benefits wallet,
  /// #393). Shown as a dot, never as a count we cannot prove.
  final bool benefitReady;

  /// Full spoken label for the stack card.
  final String semantics;

  bool get urgent =>
      state == CardDueState.overdue || state == CardDueState.dueToday;
}

/// [v] in [currency], whole units: "AED 1,234" as before for AED, "₹1,234"
/// for an Indian card.
String _cardMoney(double v, String currency) => currency.toUpperCase() == 'AED'
    ? _aed(v)
    : Money.fmt(v.roundToDouble(), currency, decimals: false);

String _aed(double v) {
  final n = v.round();
  final s = n.abs().toString();
  final buf = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return 'AED $buf';
}

CardFaceSummary cardFaceSummary(
  CardGlance g, {
  bool benefitReady = false,
  String? cardLabel,
}) {
  final card = g.card;
  final due = g.due;
  final CardDueState state;
  final String chip;
  if (due == null) {
    state = CardDueState.noDueDay;
    chip = switch (card.billState) {
      BillState.unknown => '${billNotInYet(card)} · add due day',
      BillState.owing => '${_aed(card.totalDue)} · add due day',
      BillState.paid => 'Add a due day',
    };
  } else if (!due.billKnown) {
    state = CardDueState.billUnknown;
    chip = billNotInYet(card);
  } else if (due.totalDue <= 0) {
    state = CardDueState.nothingDue;
    chip = 'Paid up';
  } else if (due.daysLeft < 0) {
    state = CardDueState.overdue;
    chip = 'Overdue ${-due.daysLeft}d · ${_aed(due.totalDue)}';
  } else if (due.daysLeft == 0) {
    state = CardDueState.dueToday;
    chip = 'Due today · ${_aed(due.totalDue)}';
  } else if (due.daysLeft == 1) {
    state = CardDueState.dueSoon;
    chip = 'Due tomorrow · ${_aed(due.totalDue)}';
  } else {
    state = due.daysLeft <= 5 ? CardDueState.dueSoon : CardDueState.dueLater;
    chip = 'Due in ${due.daysLeft}d · ${_aed(due.totalDue)}';
  }
  final minLabel = !card.billKnown
      ? 'Min on statement'
      : due == null || due.totalDue <= 0 || due.minCovered
      ? 'No minimum due'
      : due.minKnown
      ? 'Min ${_aed(due.minDue)}'
      : 'Min on statement';
  final capLabel = g.exhausted
      ? 'Cap hit'
      : g.hasCap
      ? '${_cardMoney(g.capLeftAed ?? 0, g.currency)} cap left'
      : 'No cap';
  final semantics = [
    ?cardLabel,
    chip,
    if (card.billKnown && due != null && due.totalDue > 0) minLabel,
    if (!card.billKnown && card.balance > 0)
      '${_cardMoney(card.balance, g.currency)} spent',
    if (g.earnedAed > 0)
      '${_cardMoney(g.earnedAed, g.currency)} cashback this cycle',
    capLabel,
    'utilisation ${(card.utilisation * 100).round()}%',
    if (g.bestFor.isNotEmpty) 'best for ${g.bestFor.take(3).join(', ')}',
    if (benefitReady) 'a benefit is ready to use',
  ].join('. ');
  return CardFaceSummary(
    state: state,
    dueChip: chip,
    minLabel: minLabel,
    capRing: g.hasCap ? g.capUsed : null,
    capLabel: capLabel,
    utilisation: card.utilisation.clamp(0.0, 1.0).toDouble(),
    bestFor: g.bestFor,
    benefitReady: benefitReady,
    semantics: semantics,
  );
}

/// Card-detail transaction filters. Credits are money back (refunds,
/// cashback, payments received), never mixed into spend.
enum CardTxFilter { all, spent, credits }

List<Transaction> filterCardTxs(List<Transaction> txs, CardTxFilter f) {
  bool credit(Transaction t) => t.isIncome || t.refund;
  return switch (f) {
    CardTxFilter.all => txs,
    CardTxFilter.spent => [
      for (final t in txs)
        if (!credit(t) && !t.isOwnTransfer) t,
    ],
    CardTxFilter.credits => [
      for (final t in txs)
        if (credit(t) || t.isOwnTransfer) t,
    ],
  };
}

/// Card keys (held-card id or catalog id) with a benefit ready to use
/// right now — the stack-face dot (#397). Only real perks count: derived
/// points/cap rows and hidden/expired/used-up/locked items never light
/// the dot, and nothing is claimed from an unknown-state entry.
Set<String> benefitReadyCardKeys(List<BenefitItem> items, DateTime now) => {
  for (final b in items)
    if (!b.hidden &&
        b.state(now) == BenefitState.ready &&
        b.kind != BenefitKind.points &&
        b.kind != BenefitKind.cashback)
      b.cardKey,
};

/// Cashback left on the table on one card this month, in fils, from the
/// month review's missed spends. Zero when nothing was missed or the
/// card was never compared — the detail row hides rather than invent.
int missedOnCardMinor(
  List<({String cardId, int missedMinor})> missed,
  String cardId,
) => missed
    .where((m) => m.cardId == cardId)
    .fold(0, (a, m) => a + m.missedMinor);
