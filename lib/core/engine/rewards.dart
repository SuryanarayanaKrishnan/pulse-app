/// Rewards engine: pure, deterministic card-reward maths (no network, no
/// database). Port of `app/services/rewards.py` and the ranking / nudge logic
/// of `rewards_service.py` (pulse-api).
///
/// A card's `reward_structure` (JSON in the catalog):
///
///     {"unit": "cashback" | "points", "point_value_aed": 0.025,
///      "base_rate": 0.01,
///      "rules": [{"name": "Dining", "categories": ["dining"],
///                 "merchants": ["talabat"], "rate": 0.05,
///                 "monthly_cap_units": 100}],
///      "excluded_categories": ["fees", "cc_payment", "transfer"],
///      "min_monthly_spend_minor": 200000,
///      "fee_waiver_spend_minor": 2000000}
///
/// Rule choice: a merchant match beats a category match beats the base rate;
/// an excluded category earns nothing. Caps are per rule per statement cycle
/// (AED for cashback, points otherwise).
library;

import 'dart:math' as math;

import 'card_choice.dart';
import 'dates.dart';
import 'types.dart';

class RuleSpec {
  const RuleSpec({
    required this.name,
    required this.rate,
    this.categories = const {},
    this.merchants = const [],
    this.capUnits,
    this.channel,
  });
  final String name;

  /// Where the issuer says the rate applies: `online` (saved-card online and
  /// wallet payments), `international`, or null for any channel.
  final String? channel;
  final double rate;
  final Set<String> categories;
  final List<String> merchants;
  final double? capUnits;
}

class CardSpec {
  const CardSpec({
    required this.unit,
    required this.pointValueAed,
    required this.baseRate,
    this.rules = const [],
    this.excludedCategories = const {},
    this.minMonthlySpendMinor = 0,
    this.feeWaiverSpendMinor,
    this.totalCapUnits,
    this.capCycle,
  });
  final String unit;
  final double pointValueAed;
  final double baseRate;
  final List<RuleSpec> rules;
  final Set<String> excludedCategories;
  final int minMonthlySpendMinor;
  final int? feeWaiverSpendMinor;

  /// Monthly cap on everything the card earns (AED for cashback, points
  /// otherwise), shared by all rules. Null = the catalog has none.
  final double? totalCapUnits;

  /// `calendar` or `statement` when the issuer's terms say which month the
  /// caps run on; null = not recorded (the card's statement day is used when
  /// the user set one, else the calendar month).
  final String? capCycle;

  bool get isCashback => unit == 'cashback';

  /// Value in fils of [units] (AED for cashback, points otherwise).
  int valueMinor(double units) =>
      roundHalfEven(_clean(units * pointValueAed * 100));
}

double _clean(double x) => (x * 1e9).round() / 1e9;

/// Validates and loads a reward structure; throws [FormatException] on garbage.
CardSpec parseStructure(Map<String, Object?> data) {
  final unit = (data['unit'] as String?) ?? 'cashback';
  if (unit != 'cashback' && unit != 'points') {
    throw const FormatException('unit must be cashback or points');
  }
  final value = ((data['point_value_aed'] as num?) ?? 1).toDouble();
  final base = ((data['base_rate'] as num?) ?? 0).toDouble();
  if (value <= 0 || base < 0) {
    throw const FormatException(
      'point_value_aed must be positive and base_rate non-negative',
    );
  }
  final rules = <RuleSpec>[];
  for (final r in (data['rules'] as List? ?? const [])) {
    final m = Map<String, Object?>.from(r as Map);
    final rate = (m['rate'] as num?)?.toDouble();
    final cats = (m['categories'] as List? ?? const []).cast<String>();
    final merchants = (m['merchants'] as List? ?? const []).cast<String>();
    if (rate == null || rate < 0 || (cats.isEmpty && merchants.isEmpty)) {
      throw FormatException(
        'rule ${m['name']} needs a rate and categories or merchants',
      );
    }
    rules.add(
      RuleSpec(
        name: '${m['name']}',
        rate: rate,
        categories: cats.toSet(),
        merchants: [for (final x in merchants) x.toLowerCase()],
        capUnits: (m['monthly_cap_units'] as num?)?.toDouble(),
        channel: switch (m['channel']) {
          'online' => 'online',
          'international' => 'international',
          _ => null,
        },
      ),
    );
  }
  return CardSpec(
    unit: unit,
    pointValueAed: value,
    baseRate: base,
    rules: rules,
    excludedCategories: ((data['excluded_categories'] as List?) ?? const [])
        .cast<String>()
        .toSet(),
    minMonthlySpendMinor:
        (data['min_monthly_spend_minor'] as num?)?.toInt() ?? 0,
    feeWaiverSpendMinor: (data['fee_waiver_spend_minor'] as num?)?.toInt(),
    totalCapUnits: _totalCap(data),
    capCycle: switch (data['cap_cycle']) {
      'calendar' => 'calendar',
      'statement' => 'statement',
      _ => null,
    },
  );
}

/// The catalog spells the card-wide cap three ways; a null value means none.
double? _totalCap(Map<String, Object?> data) {
  for (final k in const [
    'monthly_total_cap_units',
    'monthly_cap_total_units',
    'monthly_cap_points_total',
  ]) {
    final v = (data[k] as num?)?.toDouble();
    if (v != null && v > 0) return v;
  }
  return null;
}

const baseRuleName = 'Base';

/// Key of the card-wide cap in [CycleResult.usage].
const totalCapKey = '\u0000total';

/// The rule that earns for this spend; null when the category is excluded.
RuleSpec? selectRule(CardSpec spec, String? category, String? merchantKey) {
  if (category != null && spec.excludedCategories.contains(category))
    return null;
  if (merchantKey != null && merchantKey.isNotEmpty) {
    for (final r in spec.rules) {
      if (r.merchants.any(merchantKey.contains)) return r;
    }
  }
  if (category != null) {
    for (final r in spec.rules) {
      if (r.categories.contains(category)) return r;
    }
  }
  return RuleSpec(name: baseRuleName, rate: spec.baseRate);
}

class Spend {
  const Spend(this.amountMinor, [this.category, this.merchantKey]);
  final int amountMinor;
  final String? category;
  final String? merchantKey;

  /// False for a transfer, cash out, a card bill and the like: no card is
  /// ever suggested or compared for it.
  bool get isPurchase =>
      isCardPurchase(category: category, merchant: merchantKey);
}

class CapUsage {
  CapUsage(this.rule, this.capUnits);
  final String rule;
  final double? capUnits;
  double usedUnits = 0;

  double? get remainingUnits =>
      capUnits == null ? null : math.max(0, capUnits! - usedUnits);
  double? get pctUsed => (capUnits == null || capUnits == 0)
      ? null
      : math.min(100, usedUnits / capUnits! * 100);
}

class CycleResult {
  int spendMinor = 0;
  double earnedUnits = 0;
  final Map<String, CapUsage> usage = {};
  bool minSpendMet = true;

  int earnedValueMinor(CardSpec spec) =>
      minSpendMet ? spec.valueMinor(earnedUnits) : 0;
}

/// Units earned by one spend given what the cycle already used (mutates
/// [usage]).
(double, RuleSpec?) earn(
  CardSpec spec,
  Spend spend,
  Map<String, CapUsage> usage,
) {
  final rule = selectRule(spec, spend.category, spend.merchantKey);
  if (rule == null || spend.amountMinor <= 0) return (0, rule);
  var units = spend.amountMinor / 100 * rule.rate;
  final state = usage.putIfAbsent(
    rule.name,
    () => CapUsage(rule.name, rule.capUnits),
  );
  if (state.capUnits != null) {
    units = math.min(units, math.max(0, state.capUnits! - state.usedUnits));
  }
  final total = spec.totalCapUnits == null
      ? null
      : usage.putIfAbsent(
          totalCapKey,
          () => CapUsage('Card total', spec.totalCapUnits),
        );
  if (total != null) {
    units = math.min(units, math.max(0, total.capUnits! - total.usedUnits));
    total.usedUnits += units;
  }
  state.usedUnits += units;
  return (units, rule);
}

/// Applies a cycle's spends in order (caps bind chronologically).
CycleResult computeCycle(CardSpec spec, List<Spend> spends) {
  final res = CycleResult();
  for (final sp in spends) {
    res.spendMinor += math.max(0, sp.amountMinor);
    final (units, _) = earn(spec, sp, res.usage);
    res.earnedUnits += units;
  }
  res.minSpendMet = res.spendMinor >= spec.minMonthlySpendMinor;
  return res;
}

class Quote {
  const Quote(
    this.units,
    this.valueMinor,
    this.rule,
    this.headroomUnits,
    this.capped,
  );
  final double units;
  final int valueMinor;
  final String? rule;

  /// Cap left on the rule before this spend (null = uncapped).
  final double? headroomUnits;

  /// This spend would hit (part of) the cap.
  final bool capped;
}

/// What a spend would earn on top of the cycle so far (state is not modified).
Quote quote(CardSpec spec, CycleResult state, Spend spend) {
  final rule = selectRule(spec, spend.category, spend.merchantKey);
  if (rule == null || spend.amountMinor <= 0)
    return const Quote(0, 0, null, null, false);
  final used = state.usage[rule.name];
  double? headroom;
  if (rule.capUnits != null) {
    headroom = math.max(0, rule.capUnits! - (used?.usedUnits ?? 0));
  }
  final full = spend.amountMinor / 100 * rule.rate;
  var units = headroom == null ? full : math.min(full, headroom);
  if (spec.totalCapUnits != null) {
    final left = math.max(
      0,
      spec.totalCapUnits! - (state.usage[totalCapKey]?.usedUnits ?? 0),
    );
    headroom = headroom == null
        ? left.toDouble()
        : math.min(headroom, left.toDouble());
    units = math.min(units, left.toDouble());
  }
  return Quote(
    units,
    spec.valueMinor(units),
    rule.name,
    headroom,
    units < full,
  );
}

// ---------------------------------------------------------------------------
// Cycle dates
// ---------------------------------------------------------------------------

int daysInMonth(int year, int month) => DateTime.utc(year, month + 1, 0).day;

CalDate _clamp(int year, int month, int day) =>
    CalDate(year, month, math.min(day, daysInMonth(year, month)));

/// (first day, last day) of the reward cycle containing [today]. With a
/// statement day the cycle runs from the day after one statement date to the
/// next one; without it, the calendar month.
(CalDate, CalDate) cycleBounds(CalDate today, int? statementDay) {
  if (statementDay == null) {
    return (
      CalDate(today.year, today.month, 1),
      _clamp(today.year, today.month, 31),
    );
  }
  final thisMonth = _clamp(today.year, today.month, statementDay);
  final last = thisMonth < today
      ? thisMonth
      : _clamp(
          today.year - (today.month == 1 ? 1 : 0),
          (today.month - 2) % 12 + 1,
          statementDay,
        );
  final nxtMonth = last.month % 12 + 1;
  final nxt = _clamp(
    last.year + (last.month == 12 ? 1 : 0),
    nxtMonth,
    statementDay,
  );
  return (last.addDays(1), nxt);
}

// ---------------------------------------------------------------------------
// Ranking and nudges
// ---------------------------------------------------------------------------

/// How a card stands against its minimum monthly spend. Below the minimum the
/// issuer pays nothing for the whole cycle, whatever the rate.
enum MinSpendState {
  /// The catalog has no minimum for this card.
  none,

  /// Already reached this cycle.
  met,

  /// Not reached yet, but it will be: this purchase reaches it, or the spend
  /// so far kept up to the end of the cycle does ([paceSpendMinor]).
  likely,

  /// Neither: a purchase on it earns nothing this cycle as things stand.
  short,
}

class MinSpend {
  const MinSpend(this.state, this.minMinor, this.leftMinor);
  final MinSpendState state;
  final int minMinor;

  /// Still to spend this cycle, before the purchase in question; 0 when met.
  final int leftMinor;
  bool get isShort => state == MinSpendState.short;
}

/// "AED 2,400", rounded up: a target must not read lower than it is.
String wholeAed(int minor) => 'AED ${groupThousands((minor / 100).ceil())}';

/// Where [state] stands against [spec]'s minimum once [purchaseMinor] is
/// added. [projectedMinor] is the cycle's total at the current pace, when
/// there is enough of the cycle to tell.
MinSpend minSpendOf(
  CardSpec spec,
  CycleResult state, {
  int purchaseMinor = 0,
  int? projectedMinor,
}) {
  final min = spec.minMonthlySpendMinor;
  if (min <= 0) return const MinSpend(MinSpendState.none, 0, 0);
  final left = math.max(0, min - state.spendMinor);
  if (left == 0) return MinSpend(MinSpendState.met, min, 0);
  final likely =
      left <= purchaseMinor ||
      (projectedMinor != null && projectedMinor >= min);
  return MinSpend(
    likely ? MinSpendState.likely : MinSpendState.short,
    min,
    left,
  );
}

/// The cycle's total if its spend so far keeps the same pace to the end. Null
/// with fewer than 5 days or 3 payments: one early purchase is not a pace.
int? paceSpendMinor({
  required int spentMinor,
  required int payments,
  required CalDate start,
  required CalDate end,
  required CalDate today,
}) {
  final gone = today.daysSince(start) + 1;
  final days = end.daysSince(start) + 1;
  if (payments < 3 || gone < 5 || gone > days) return null;
  return (spentMinor * days / gone).round();
}

/// One owned card with its cycle state, ready to be ranked.
class RankableCard {
  RankableCard({
    required this.id,
    required this.title,
    required this.spec,
    required this.state,
    this.createdOrder = 0,
    this.projectedSpendMinor,
  });
  final String id;
  final String title;
  final CardSpec spec;
  final CycleResult state;

  /// This cycle's total spend at the current pace ([paceSpendMinor]).
  final int? projectedSpendMinor;
  final int createdOrder;
}

class RankedCard {
  const RankedCard(this.card, this.quote, this.min);
  final RankableCard card;

  /// What the rate and caps give, before the monthly minimum is considered.
  final Quote quote;
  final MinSpend min;

  /// What the purchase will really earn this cycle, in fils: nothing on a
  /// card that is not going to reach its minimum spend.
  int get worthMinor => min.isShort ? 0 : quote.valueMinor;
}

/// Cards ranked best first by what the purchase will really earn this cycle
/// ([RankedCard.worthMinor]). When none earns, the better rate goes first; then
/// the older card. A first card with `min.isShort` must be shown with that.
List<RankedCard> rankCards(
  List<RankableCard> cards, {
  String? category,
  String? merchantKey,
  required int amountMinor,
  String? excludeId,
}) {
  final out = [
    for (final c in cards)
      if (c.id != excludeId)
        RankedCard(
          c,
          quote(c.spec, c.state, Spend(amountMinor, category, merchantKey)),
          minSpendOf(
            c.spec,
            c.state,
            purchaseMinor: amountMinor,
            projectedMinor: c.projectedSpendMinor,
          ),
        ),
  ];
  out.sort((a, b) {
    final w = b.worthMinor.compareTo(a.worthMinor);
    if (w != 0) return w;
    final v = b.quote.valueMinor.compareTo(a.quote.valueMinor);
    return v != 0 ? v : a.card.createdOrder.compareTo(b.card.createdOrder);
  });
  return out;
}

const nearCapPct = 80.0;

class RewardNudge {
  const RewardNudge({
    required this.level,
    required this.message,
    required this.cardId,
    this.suggestedCardId,
    this.extraValueMinor = 0,
    this.capUnit = 'AED',
  });

  /// `near_cap` or `capped`.
  final String level;
  final String message;
  final String cardId;
  final String? suggestedCardId;
  final int extraValueMinor;
  final String capUnit;
}

/// After a capture: when the card's cap for this spend is reached (or nearly)
/// point at the user's other card that earns more for it. Null when nothing
/// useful can be said. [state] must already include the captured spend.
RewardNudge? nudgeFor({
  required RankableCard card,
  required List<RankableCard> all,
  required CalDate cycleEnd,
  String? category,
  String? merchantKey,
}) {
  if (!isCardPurchase(category: category, merchant: merchantKey)) return null;
  final rule = selectRule(card.spec, category, merchantKey);
  if (rule == null || rule.capUnits == null) return null;
  final pct = card.state.usage[rule.name]?.pctUsed;
  if (pct == null || pct < nearCapPct) return null;
  final level = pct >= 100 ? 'capped' : 'near_cap';
  final unit = card.spec.isCashback ? 'AED' : 'points';
  final base =
      '${card.title}: ${rule.name} ${level == 'capped' ? 'cap reached' : '${pct.toStringAsFixed(0)}% of the cap used'}';
  final alts = rankCards(
    all,
    category: category,
    merchantKey: merchantKey,
    amountMinor: 10000,
    excludeId: card.id,
  );
  final mine = quote(
    card.spec,
    card.state,
    Spend(10000, category, merchantKey),
  ).valueMinor;
  final best = alts.isNotEmpty && alts.first.worthMinor > mine
      ? alts.first
      : null;
  if (best == null) {
    return RewardNudge(
      level: level,
      message:
          '$base (until ${cycleEnd.toIso()}); no other card of yours earns more for this.',
      cardId: card.id,
      capUnit: unit,
    );
  }
  return RewardNudge(
    level: level,
    message:
        '$base. Use ${best.card.title} for ${rule.name.toLowerCase()} until ${cycleEnd.toIso()}: '
        'it earns about AED ${(best.quote.valueMinor / 100).toStringAsFixed(2)} per AED 100 vs AED ${(mine / 100).toStringAsFixed(2)}.',
    cardId: card.id,
    suggestedCardId: best.card.id,
    extraValueMinor: best.quote.valueMinor - mine,
    capUnit: unit,
  );
}

/// Annual-fee waiver progress.
class FeeWaiver {
  const FeeWaiver(
    this.annualFeeMinor,
    this.thresholdMinor,
    this.spendThisYearMinor,
  );
  final int annualFeeMinor, thresholdMinor, spendThisYearMinor;
  double get progressPct =>
      math.min(100, spendThisYearMinor / thresholdMinor * 100);
  bool get waived => spendThisYearMinor >= thresholdMinor;
}
