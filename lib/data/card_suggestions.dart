import '../core/engine/catalog.dart';
import '../core/engine/institutions.dart' show normName;
import '../core/engine/rewards.dart';
import '../core/engine/welcome_offers.dart' show bankPageOf;
import '../core/engine/which_card.dart' show PayChannel, specForChannel;
import 'card_util.dart';
import 'models.dart';

/// Monthly spend (AED) assumed when the ledger has too little to learn from.
/// Round numbers for a UAE household; the UI says it is typical, not yours.
final typicalMonthlySpend = <SpendCategory, double>{
  SpendCategory.groceries: 1500,
  SpendCategory.dining: 900,
  SpendCategory.transport: 600,
  SpendCategory.shopping: 700,
  SpendCategory.travel: 400,
  SpendCategory.entertainment: 250,
};

/// One category in a suggestion's working, for one month.
class SuggestionLine {
  const SuggestionLine({
    required this.category,
    required this.spend,
    required this.earns,
    required this.have,
  });
  final SpendCategory category;

  /// AED a month spent here, what this card earns on it after its caps, and
  /// what the best card already held earns (0 with none).
  final double spend, earns, have;
  double get gain => earns - have;
}

/// A limit on what the card pays in a month; [on] is null for the whole card.
typedef SuggestionCap = ({String? on, double aed});

class CardSuggestion {
  const CardSuggestion({
    required this.card,
    required this.annualGain,
    required this.topCategory,
    required this.typical,
    this.lines = const [],
    this.spend = const {},
    this.hasCards = true,
    this.minSalary,
    this.overSalary = false,
    this.minMonthlySpend = 0,
    this.caps = const [],
    this.joiningFee = 0,
    this.pointValue,
    this.verified = false,
    this.bankPage,
    this.topRate,
    this.shopRatesLeftOut = false,
  });
  final CreditCard card;

  /// Extra rewards a year over the best card you already hold in each
  /// category, minus this card's annual fee. AED.
  final double annualGain;
  final SpendCategory topCategory;

  /// Worked out from a typical profile, not from the user's own spend.
  final bool typical;

  /// The working: [annualGain] is their gains times 12, less the fee.
  final List<SuggestionLine> lines;

  /// The monthly spending assumed, every category.
  final Map<SpendCategory, double> spend;

  /// Compared with cards already held; false when there are none.
  final bool hasCards;

  /// AED a month the bank asks for; null when the catalog does not say.
  final double? minSalary;

  /// [minSalary] is above the salary Pulse knows.
  final bool overSalary;

  /// AED a month to spend on it, or it earns nothing; 0 for none.
  final double minMonthlySpend;
  final List<SuggestionCap> caps;

  /// One-time fee, not part of [annualGain].
  final double joiningFee;

  /// AED each point is counted at; null for cashback in dirhams.
  final double? pointValue;

  /// The figures were checked against the bank's terms.
  final bool verified;

  /// The bank's own page, when the catalog has one.
  final String? bankPage;

  /// Percent back on [topCategory] by the card's rules; null without them.
  final double? topRate;

  /// The card pays more at named shops (one supermarket, one app). Pulse does
  /// not know you would shop there, so that is not counted.
  final bool shopRatesLeftOut;

  String get reason =>
      '${formatRate(topRate ?? rateFor(card, topCategory))} on ${topCategory.label.toLowerCase()}'
      '${card.annualFee > 0 ? ', after the AED ${card.annualFee.round()} annual fee' : ', no annual fee'}';
}

/// Average monthly spend per expense category over the last 90 days, or null
/// when there are too few transactions to say anything real.
Map<SpendCategory, double>? learnedMonthlySpend(
  List<Transaction> txs,
  DateTime now,
) {
  final since = now.subtract(const Duration(days: 90));
  final byCat = <SpendCategory, double>{};
  var n = 0;
  for (final t in txs) {
    if (t.isIncome || t.excluded || t.date.isBefore(since)) continue;
    if (t.category.kind != CategoryKind.expense) continue;
    byCat[t.category] = (byCat[t.category] ?? 0) + t.amount;
    n++;
  }
  if (n < 15) return null;
  return {for (final e in byCat.entries) e.key: e.value / 3};
}

/// Cards worth adding, best first: what each unowned catalog card would earn on
/// your spend beyond what your current cards already earn, less its fee.
///
/// [entries] is the engine's view of the catalog. With it the month is worked
/// out on the real rules: shared caps, the card-wide cap and the minimum
/// monthly spend (a card the spend cannot reach is never suggested).
///
/// At most [limit] cards within reach of [salaryMinor], then at most [limit]
/// that ask for more ([CardSuggestion.overSalary]).
List<CardSuggestion> suggestCards({
  required List<CreditCard> catalog,
  required List<CreditCard> owned,
  required List<Transaction> txs,
  required DateTime now,
  List<CatalogCard> entries = const [],
  Set<String> unavailableIssuers = const {},
  int? salaryMinor,
  int limit = 3,
}) {
  final learned = learnedMonthlySpend(txs, now);
  final spend = learned ?? typicalMonthlySpend;
  final heldIds = {for (final c in owned) c.catalogId ?? c.id};
  final byId = {for (final e in entries) e.id: e};
  final blocked = {for (final i in unavailableIssuers) normName(i)};
  CatalogCard? entryOf(CreditCard c) => byId[c.catalogId ?? c.id];

  /// AED a card pays on [amount] in [cat] in a fresh month, on its own.
  double alone(
    CreditCard c,
    SpendCategory cat,
    double amount, {
    bool shopRates = false,
  }) {
    final spec = _specOf(entryOf(c), shopRates: shopRates);
    if (spec == null) return rewardFor(c, cat, amount);
    final q = quote(spec, CycleResult(), _spend(cat, amount));
    return q.valueMinor / 100;
  }

  final have = {
    for (final e in spend.entries)
      e.key: owned.fold(0.0, (best, o) {
        final r = alone(o, e.key, e.value, shopRates: true);
        return r > best ? r : best;
      }),
  };

  final out = <CardSuggestion>[];
  for (final c in catalog) {
    if (heldIds.contains(c.catalogId ?? c.id)) continue;
    if (blocked.contains(normName(c.issuer))) continue;
    final entry = entryOf(c);
    if (entry?.perks['status'] == 'closed_to_new') continue;
    final spec = _specOf(entry);

    List<SuggestionLine>? month(Iterable<SpendCategory> cats) {
      final list = cats.toList()
        ..sort((a, b) => spend[b]!.compareTo(spend[a]!));
      if (list.isEmpty) return null;
      final total = list.fold(0.0, (a, x) => a + spend[x]!);
      if (spec != null && total * 100 < spec.minMonthlySpendMinor) return null;
      final usage = <String, CapUsage>{};
      return [
        for (final x in list)
          SuggestionLine(
            category: x,
            spend: spend[x]!,
            earns: spec == null
                ? rewardFor(c, x, spend[x]!)
                : spec.valueMinor(earn(spec, _spend(x, spend[x]!), usage).$1) /
                      100,
            have: have[x]!,
          ),
      ];
    }

    double gainOf(List<SuggestionLine>? l) =>
        l == null ? 0 : l.fold(0.0, (a, x) => a + x.gain);
    // Only where it beats what is held; or all spending on it, when that is
    // what reaches its minimum.
    final picked = month([
      for (final x in spend.keys)
        if (alone(c, x, spend[x]!) > have[x]!) x,
    ]);
    final all = month(spend.keys);
    final lines = gainOf(all) > gainOf(picked) ? all : picked;
    final annual = gainOf(lines) * 12 - c.annualFee;
    if (lines == null || annual <= 0) continue;
    final top = lines.reduce((a, b) => b.gain > a.gain ? b : a).category;
    final minSalary = entry?.minSalaryMinor;
    out.add(
      CardSuggestion(
        card: c,
        annualGain: annual,
        topCategory: top,
        typical: learned == null,
        lines: lines,
        spend: spend,
        hasCards: owned.isNotEmpty,
        minSalary: minSalary == null ? null : minSalary / 100,
        overSalary:
            salaryMinor != null && minSalary != null && minSalary > salaryMinor,
        minMonthlySpend: (spec?.minMonthlySpendMinor ?? 0) / 100,
        caps: spec == null ? const [] : _caps(spec, lines),
        joiningFee:
            ((entry?.perks['joining_fee_minor'] as num?)?.toDouble() ?? 0) /
            100,
        pointValue: spec == null || spec.isCashback ? null : spec.pointValueAed,
        verified: entry?.verified ?? false,
        bankPage: entry == null ? null : bankPageOf(entry),
        topRate: spec == null
            ? null
            : (selectRule(spec, _spend(top, 1).category, null)?.rate ?? 0) *
                  spec.pointValueAed *
                  100,
        shopRatesLeftOut:
            entry != null &&
            (_specOf(entry, shopRates: true)?.rules.length ?? 0) >
                (spec?.rules.length ?? 0),
      ),
    );
  }
  out.sort((a, b) => b.annualGain.compareTo(a.annualGain));
  return [
    ...out.where((s) => !s.overSalary).take(limit),
    ...out.where((s) => s.overSalary).take(limit),
  ];
}

/// The rules as they apply to everyday spending here: rates for foreign
/// purchases are left out, and unless [shopRates], so are rates that hold only
/// at named shops, which the catalog also files under a whole category.
CardSpec? _specOf(CatalogCard? e, {bool shopRates = false}) {
  if (e == null) return null;
  try {
    final s = specForChannel(e.spec, PayChannel.wallet);
    if (shopRates) return s;
    return CardSpec(
      unit: s.unit,
      pointValueAed: s.pointValueAed,
      baseRate: s.baseRate,
      rules: [
        for (final r in s.rules)
          if (r.merchants.isEmpty) r,
      ],
      excludedCategories: s.excludedCategories,
      minMonthlySpendMinor: s.minMonthlySpendMinor,
      feeWaiverSpendMinor: s.feeWaiverSpendMinor,
      totalCapUnits: s.totalCapUnits,
      capCycle: s.capCycle,
    );
  } on Object {
    return null;
  }
}

Spend _spend(SpendCategory c, double aed) => Spend(
  (aed * 100).round(),
  // Your own categories earn as "other", as in the ledger (rewardSlug).
  c.id.startsWith('c_') ? 'other' : c.id,
);

/// The caps that bind on [lines]: the card-wide one, then per category.
List<SuggestionCap> _caps(CardSpec spec, List<SuggestionLine> lines) => [
  if (spec.totalCapUnits case final t?) (on: null, aed: t * spec.pointValueAed),
  for (final r in {
    for (final l in lines)
      ?selectRule(spec, _spend(l.category, 1).category, null),
  })
    if (r.capUnits case final u?) (on: r.name, aed: u * spec.pointValueAed),
];
