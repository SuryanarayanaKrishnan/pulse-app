/// "Which card should I use?" at the till: the best of the user's own cards for
/// one purchase, given what each card has left of its monthly caps, and the
/// stacking chains the user can run with the cards they hold. Pure Dart.
///
/// Nothing here is typed in by hand. Rates and caps come from each card's
/// catalog entry ([CardSpec]), what is already used comes from the real ledger
/// ([RankableCard.state], which already pools a primary and its supplementary
/// card under one cap), and a chain's fee and confidence come from the sourced
/// combo flow exported by the backend ([ChainSpec]).
library;

import 'dart:math' as math;

import 'cap_tracker.dart';
import 'card_choice.dart';
import 'merchants.dart';
import 'rewards.dart';

/// How the purchase is paid. Some rates (SIB's 10%) only apply to online and
/// wallet payments, and the catalog tags those rules with a channel.
enum PayChannel {
  /// Apple Pay, Google Pay, Samsung Pay or an online payment.
  wallet,

  /// The physical card, chip or swipe.
  card,
}

/// A stacking chain: spend on one card, then repay that card's bill with
/// another card so the repayment earns a named rule (Tabby, repaid by SIB's
/// online rate). Read from the combo's flow, so rate and cap are the repaying
/// card's own catalog values, never copied.
class ChainSpec {
  const ChainSpec({
    required this.spendCatalogId,
    required this.repayCatalogId,
    required this.rule,
    required this.feeRate,
    required this.confidence,
    required this.confidenceLabel,
    this.how = '',
    this.comboId = '',
  });

  final String spendCatalogId;
  final String repayCatalogId;

  /// Name of the repaying card's rule the repayment earns.
  final String rule;

  /// Fee on the repaid amount (0.01 = 1%).
  final double feeRate;

  /// `verified` | `reported` | ... as the combo reports it.
  final String confidence;
  final String confidenceLabel;
  final String how;
  final String comboId;

  factory ChainSpec.fromJson(Map<String, Object?> j, {String comboId = ''}) =>
      ChainSpec(
        spendCatalogId: '${j['spend_card_id']}',
        repayCatalogId: '${j['repay_card_id']}',
        rule: '${j['rule']}',
        feeRate: ((j['fee_rate'] as num?) ?? 0).toDouble(),
        confidence: '${j['confidence'] ?? 'reported'}',
        confidenceLabel: '${j['confidence_label'] ?? ''}',
        how: '${j['how'] ?? ''}',
        comboId: comboId,
      );
}

/// The second half of a chain option.
class ChainLeg {
  const ChainLeg({
    required this.repayCardId,
    required this.repayTitle,
    required this.repayAmountMinor,
    required this.earnedMinor,
    required this.feeMinor,
    required this.confidenceLabel,
    required this.how,
  });
  final String repayCardId;
  final String repayTitle;

  /// How much of the purchase to repay with the repaying card: all of it, or
  /// only what the cap still pays for.
  final int repayAmountMinor;
  final int earnedMinor;
  final int feeMinor;
  final String confidenceLabel;
  final String how;
}

/// One way to pay, with what it earns and why.
class CheckoutOption {
  const CheckoutOption({
    required this.cardId,
    required this.title,
    required this.valueMinor,
    required this.amountMinor,
    required this.reason,
    this.rule,
    this.capLeftMinor,
    this.capReached = false,
    this.hitsCap = false,
    this.sharedWith = const [],
    this.chain,
    this.caveat,
    this.minLeftMinor,
  });

  /// The card you tap at the till (the spend card of a chain).
  final String cardId;
  final String title;

  /// Net reward in fils after any fee.
  final int valueMinor;
  final int amountMinor;

  /// One plain line built from the figures.
  final String reason;
  final String? rule;

  /// Reward cap left on the rule after this purchase, in fils; null = uncapped.
  final int? capLeftMinor;

  /// The rule's cap was already used up before this purchase.
  final bool capReached;

  /// This purchase uses up the rest of the cap.
  final bool hitsCap;

  /// Other cards whose spend counts toward the same cap.
  final List<String> sharedWith;
  final ChainLeg? chain;

  /// A condition worth knowing that the figure does not cover.
  final String? caveat;

  /// Set when the card that earns here will not reach its minimum monthly
  /// spend as things stand: how much more it needs, in fils. [reason] says so,
  /// and the option ranks as earning nothing.
  final int? minLeftMinor;
  bool get minShort => minLeftMinor != null;

  /// What this really earns this month, in fils.
  int get worthMinor => minShort ? 0 : valueMinor;

  bool get isChain => chain != null;
  double get ratePct => amountMinor == 0 ? 0 : valueMinor / amountMinor * 100;
}

class CheckoutAdvice {
  const CheckoutAdvice({
    required this.options,
    required this.amountMinor,
    required this.amountAssumed,
    required this.channel,
    this.merchant,
    this.category,
  });

  /// Best first.
  final List<CheckoutOption> options;
  final int amountMinor;

  /// No amount was given, so the figures are per AED 100.
  final bool amountAssumed;
  final PayChannel channel;
  final String? merchant;
  final String? category;

  CheckoutOption? get best => options.isEmpty ? null : options.first;
  List<CheckoutOption> get others =>
      options.length <= 1 ? const [] : options.sublist(1);
}

/// The spec as it applies to a [channel]: rules the issuer ties to another
/// channel are left out so the next rule (or the base rate) applies. Foreign
/// retail rules are always left out; the phone cannot tell where a till is.
CardSpec specForChannel(CardSpec s, PayChannel channel) => CardSpec(
  unit: s.unit,
  pointValueAed: s.pointValueAed,
  baseRate: s.baseRate,
  rules: [
    for (final r in s.rules)
      if (r.channel == null ||
          (r.channel == 'online' && channel == PayChannel.wallet))
        r,
  ],
  excludedCategories: s.excludedCategories,
  minMonthlySpendMinor: s.minMonthlySpendMinor,
  feeWaiverSpendMinor: s.feeWaiverSpendMinor,
  totalCapUnits: s.totalCapUnits,
  capCycle: s.capCycle,
);

String _aed(num minor) {
  final v = minor / 100;
  return v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}

String _pct(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

/// The advice for a purchase of [amountMinor] (fils; 0 = "per AED 100").
///
/// [held] and [statuses] come from the cap snapshot; [catalogIds] maps a
/// card's account id to its catalog id (needed to match chains).
CheckoutAdvice adviseCheckout({
  required List<RankableCard> held,
  required List<CardCapStatus> statuses,
  String? category,
  String? merchant,
  int amountMinor = 0,
  PayChannel channel = PayChannel.wallet,
  List<ChainSpec> chains = const [],
}) {
  final assumed = amountMinor <= 0;
  final amount = assumed ? 10000 : amountMinor;
  final key = merchantKey(merchant);
  final status = {for (final s in statuses) s.cardId: s};

  RankableCard withChannel(RankableCard c, [PayChannel? ch]) => RankableCard(
    id: c.id,
    title: c.title,
    spec: specForChannel(c.spec, ch ?? channel),
    state: c.state,
    createdOrder: c.createdOrder,
    projectedSpendMinor: c.projectedSpendMinor,
  );

  final options = <CheckoutOption>[];
  // Sending money or taking cash out: no card to suggest.
  if (!isCardPurchase(category: category, merchant: merchant)) {
    return CheckoutAdvice(
      options: options,
      amountMinor: amount,
      amountAssumed: assumed,
      channel: channel,
      merchant: merchant,
      category: category,
    );
  }

  for (final c in held) {
    // A primary and its supplementary card share one cap: show one of them.
    final st = status[c.id];
    if (st != null && st.isShared && !st.isShareLead) continue;
    final spec = specForChannel(c.spec, channel);
    final q = quote(spec, c.state, Spend(amount, category, key));
    final others = [
      if (st != null)
        for (final id in st.sharedWith)
          if (id != c.id) id,
    ];
    options.add(
      _direct(
        c,
        spec,
        q,
        amount,
        sharedWith: [
          for (final id in others)
            if (held.any((h) => h.id == id))
              held.firstWhere((h) => h.id == id).title,
        ],
        partner: st?.withPartner ?? false,
        category: category,
      ),
    );
  }

  // Chains: tap the spend card, then repay its bill with the repaying card.
  final byCatalog = {
    for (final c in held)
      if (status[c.id]?.catalogId != null) status[c.id]!.catalogId!: c,
  };
  for (final ch in chains) {
    final spendCard = byCatalog[ch.spendCatalogId];
    final repayCard = byCatalog[ch.repayCatalogId];
    if (spendCard == null || repayCard == null) continue;
    final opt = _chain(
      ch,
      spendCard,
      withChannel(repayCard, PayChannel.wallet),
      amount,
    );
    if (opt != null) options.add(opt);
  }

  final order = {for (final c in held) c.id: c.createdOrder};
  options.sort((a, b) {
    // What it really earns this month first; the rate alone only decides
    // between options that earn nothing yet.
    final w = b.worthMinor.compareTo(a.worthMinor);
    if (w != 0) return w;
    final v = b.valueMinor.compareTo(a.valueMinor);
    if (v != 0) return v;
    // At equal value a plain card beats a chain: fewer steps.
    if (a.isChain != b.isChain) return a.isChain ? 1 : -1;
    return (order[a.cardId] ?? 0).compareTo(order[b.cardId] ?? 0);
  });

  return CheckoutAdvice(
    options: options,
    amountMinor: amount,
    amountAssumed: assumed,
    channel: channel,
    merchant: merchant,
    category: category,
  );
}

CheckoutOption _direct(
  RankableCard c,
  CardSpec spec,
  Quote q,
  int amount, {
  required List<String> sharedWith,
  required bool partner,
  String? category,
}) {
  final value = spec.pointValueAed;
  final rule = q.rule;
  final units = q.units;
  final headroom = q.headroomUnits;
  final capReached = headroom != null && headroom <= 1e-9;
  final capLeft = headroom == null
      ? null
      : math.max(0, ((headroom - units) * value * 100).round());
  final hitsCap = headroom != null && q.capped && !capReached;
  final pct = amount == 0 ? 0.0 : q.valueMinor / amount * 100;

  final bits = <String>[];
  if (rule == null) {
    bits.add('Earns nothing on ${category ?? 'this'}');
  } else if (capReached) {
    bits.add('$rule cap reached this month: earns nothing more here');
  } else {
    bits.add('${_pct(pct)}% on ${rule.toLowerCase()}');
    if (capLeft != null) {
      bits.add(
        hitsCap
            ? 'uses the last of the monthly cap'
            : 'AED ${_aed(capLeft)} of cap left after this',
      );
    }
  }
  if (sharedWith.isNotEmpty || partner) {
    bits.add(
      sharedWith.isNotEmpty
          ? 'one cap shared with your other ${c.title}'
          : 'cap shared with your partner\'s card',
    );
  }

  String? caveat;
  final min = _minOf(c, amount);
  if (q.valueMinor > 0 && min.isShort) {
    bits.insert(0, _shortText(min));
  } else if (min.state == MinSpendState.likely) {
    caveat = min.leftMinor <= amount
        ? 'This payment reaches the ${wholeAed(min.minMinor)} it needs this month'
        : 'Earns only once you spend ${wholeAed(min.minMinor)} on it this month. '
              'At your pace so far you will';
  }

  return CheckoutOption(
    cardId: c.id,
    title: c.title,
    valueMinor: q.valueMinor,
    amountMinor: amount,
    reason: bits.join(' · '),
    rule: rule,
    capLeftMinor: capLeft,
    capReached: capReached,
    hitsCap: hitsCap,
    sharedWith: sharedWith,
    caveat: caveat,
    minLeftMinor: q.valueMinor > 0 && min.isShort ? min.leftMinor : null,
  );
}

MinSpend _minOf(RankableCard c, int amount) => minSpendOf(
  c.spec,
  c.state,
  purchaseMinor: amount,
  projectedMinor: c.projectedSpendMinor,
);

String _shortText(MinSpend m, [String on = 'it']) =>
    'Earns nothing this month until you spend ${wholeAed(m.leftMinor)} more on $on';

CheckoutOption? _chain(
  ChainSpec ch,
  RankableCard spendCard,
  RankableCard repayCard,
  int amount,
) {
  final spec = repayCard.spec;
  RuleSpec? rule;
  for (final r in spec.rules) {
    if (r.name == ch.rule) rule = r;
  }
  if (rule == null || rule.rate <= 0) return null;

  // A spend that lands on exactly that rule, whatever was bought: the repay
  // is what earns, not the original purchase.
  String? cat;
  String? merchant;
  if (rule.categories.isNotEmpty) {
    cat = (rule.categories.toList()..sort()).first;
  } else if (rule.merchants.isNotEmpty) {
    merchant = rule.merchants.first;
  }
  final landed = selectRule(spec, cat, merchant);
  if (landed == null || landed.name != rule.name) return null;

  final q = quote(spec, repayCard.state, Spend(amount, cat, merchant));
  if (q.units <= 0) return null;

  // Repay only what the cap still pays for; the rest is settled some other
  // way at no fee.
  final repayMinor = q.capped
      ? math.min(amount, (q.units / rule.rate * 100).round())
      : amount;
  final fee = (repayMinor * ch.feeRate).round();
  final net = q.valueMinor - fee;
  if (net <= 0 || repayMinor <= 0) return null;

  final remaining = q.headroomUnits == null
      ? null
      : math.max(
          0,
          ((q.headroomUnits! - q.units) * spec.pointValueAed * 100).round(),
        );
  final pct = net / amount * 100;
  final min = _minOf(repayCard, repayMinor);
  final bits = <String>[
    if (min.isShort) _shortText(min, repayCard.title),
    '${_pct(pct)}% after the repayment fee',
    'repay AED ${_aed(repayMinor)} of it with ${repayCard.title}'
        '${remaining == null ? '' : ', AED ${_aed(remaining)} of its cap left after'}',
  ];
  return CheckoutOption(
    cardId: spendCard.id,
    title: spendCard.title,
    valueMinor: net,
    amountMinor: amount,
    reason: bits.join(' · '),
    rule: rule.name,
    capLeftMinor: remaining,
    hitsCap: q.capped,
    minLeftMinor: min.isShort ? min.leftMinor : null,
    chain: ChainLeg(
      repayCardId: repayCard.id,
      repayTitle: repayCard.title,
      repayAmountMinor: repayMinor,
      earnedMinor: q.valueMinor,
      feeMinor: fee,
      confidenceLabel: ch.confidenceLabel,
      how: ch.how,
    ),
  );
}

// ---------------------------------------------------------------------------
// Merchant lookup
// ---------------------------------------------------------------------------

class MerchantChoice {
  const MerchantChoice(this.name, this.category);
  final String name;

  /// Reward category slug.
  final String category;
}

/// Dictionary merchants matching [query], best first: names that start with
/// the text, then names that contain it.
List<MerchantChoice> searchMerchants(String query, {int limit = 6}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return const [];
  final starts = <MerchantChoice>[];
  final has = <MerchantChoice>[];
  final seen = <String>{};
  for (final e in merchantDictionary) {
    if (notPurchaseCategories.contains(e.category) || !seen.add(e.name))
      continue;
    final n = e.name.toLowerCase();
    if (n.startsWith(q)) {
      starts.add(MerchantChoice(e.name, e.category));
    } else if (n.contains(q)) {
      has.add(MerchantChoice(e.name, e.category));
    }
  }
  return [...starts, ...has].take(limit).toList();
}

/// A typed merchant resolved through the same dictionary the ledger uses, so
/// the answer matches how the purchase will be categorised afterwards.
MerchantChoice? resolveMerchant(String text) {
  final e = matchEntry(text);
  if (e == null || notPurchaseCategories.contains(e.category)) return null;
  return MerchantChoice(e.name, e.category);
}
