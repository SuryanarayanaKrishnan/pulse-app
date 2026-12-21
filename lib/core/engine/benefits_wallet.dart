/// Benefits wallet: every perk a held card gives, in one place.
///
/// The catalog stores benefits as a map keyed by kind
/// (`perks.benefits: {"lounge": {"text": "...", "count_per_year": 4}}`),
/// plus `perks.welcome_offer` and `perks.deals`. Older documents used a
/// list of `{name, value_aed_year}`; both shapes parse here. The user's own
/// vouchers/benefits (added or edited by hand) merge over the catalog by
/// id, so a correction always wins and can hide a wrong catalog entry.
///
/// Pure Dart, no network: the catalog itself is backend-updatable, and
/// anything the catalog does not know is labelled unknown/stale rather
/// than invented. Counts left are only claimed when a total and a used
/// count are both known.
library;

import 'catalog.dart';

enum BenefitKind {
  lounge,
  voucher,
  cinema,
  golf,
  valet,
  dining,
  insurance,
  points,
  cashback,
  welcome,
  deal,
  other,
}

enum BenefitState { ready, close, locked, expired, usedUp, unknown }

enum BenefitSource { catalog, user, derived }

class BenefitItem {
  const BenefitItem({
    required this.id,
    required this.cardKey,
    required this.cardLabel,
    required this.kind,
    required this.title,
    this.detail = '',
    this.conditions,
    this.source = BenefitSource.catalog,
    this.countTotal,
    this.countUsed,
    this.countPeriod,
    this.code,
    this.expiresOn,
    this.spendTargetMinor,
    this.spendSoFarMinor,
    this.capLimitMinor,
    this.capUsedMinor,
    this.unlockBy,
    this.unlocksNextCycle = false,
    this.valueMinor,
    this.checkedOn,
    this.lowConfidence = false,
    this.hidden = false,
  });

  /// Stable id: `<catalogId>:<kind>` for catalog perks, `user:<n>` for
  /// hand-added ones. A user item with a catalog id overrides it.
  final String id;

  /// Catalog id of the card, or the held card's id for user/derived items.
  final String cardKey;
  final String cardLabel;
  final BenefitKind kind;
  final String title;

  /// The catalog's own words, e.g. "4 visits/yr; guests USD 32".
  final String detail;
  final String? conditions;
  final BenefitSource source;

  /// Visits/tickets included per [countPeriod] (`year`/`month`), when the
  /// catalog states a number. Null = unlimited or not captured; the UI
  /// must say which only from [detail], never guess a count.
  final int? countTotal;

  /// How many the user has used this period; null = not tracked yet.
  final int? countUsed;
  final String? countPeriod;

  /// Voucher code, for user-added vouchers.
  final String? code;
  final DateTime? expiresOn;

  /// Spend-to-unlock progress (welcome bonus, voucher threshold, lounge
  /// activation), in fils. Never a cashback cap: a cap is a ceiling being
  /// used up, not a target to unlock (#393).
  final int? spendTargetMinor;
  final int? spendSoFarMinor;

  /// Last day of the card cycle the spend has to land in, for a perk the
  /// catalog ties to monthly spend ("needs AED 5,000 monthly spend").
  final DateTime? unlockBy;

  /// The catalog says the spend counts in the previous cycle ("previous
  /// statement cycle retail spend of AED 7,000"), so this cycle's spend
  /// unlocks the perk for the next one.
  final bool unlocksNextCycle;

  /// Cashback-cap ceiling and how much of it this cycle has used, in
  /// fils, for derived cap rows. Kept apart from the unlock fields so a
  /// cap can never read as close/locked or shelf under
  /// "Close to unlocking"; its progress still shows in the
  /// points-and-cap shelf.
  final int? capLimitMinor;
  final int? capUsedMinor;

  bool get isCap => capLimitMinor != null && capLimitMinor! > 0;

  /// Cap still available this cycle, in fils; null when not a cap row.
  int? get capLeftMinor {
    if (!isCap) return null;
    final left = capLimitMinor! - (capUsedMinor ?? 0);
    return left < 0 ? 0 : left;
  }

  /// Estimated worth in fils, when known.
  final int? valueMinor;

  /// When the catalog entry was last checked against the issuer.
  final DateTime? checkedOn;
  final bool lowConfidence;

  /// User hid this catalog entry (wrong for their card variant).
  final bool hidden;

  int? get countLeft {
    final total = countTotal, used = countUsed;
    if (total == null || used == null) return null;
    final left = total - used;
    return left < 0 ? 0 : left;
  }

  int? daysLeft(DateTime now) {
    final e = expiresOn;
    if (e == null) return null;
    return DateTime(
      e.year,
      e.month,
      e.day,
    ).difference(DateTime(now.year, now.month, now.day)).inDays;
  }

  /// Unlock progress, or cap usage for a cap row — the one bar the row
  /// draws. [spendLeftMinor] stays unlock-only, so no surface can call
  /// cap headroom "more to unlock".
  double? get progress {
    if (isCap) {
      return ((capUsedMinor ?? 0) / capLimitMinor!).clamp(0, 1).toDouble();
    }
    final t = spendTargetMinor, s = spendSoFarMinor;
    if (t == null || t <= 0 || s == null) return null;
    return (s / t).clamp(0, 1).toDouble();
  }

  int? get spendLeftMinor {
    final t = spendTargetMinor, s = spendSoFarMinor;
    if (t == null || s == null) return null;
    final left = t - s;
    return left < 0 ? 0 : left;
  }

  /// A perk the catalog ties to cycle spend, with the cycle's spend known.
  bool get isSpendUnlock =>
      unlockBy != null && spendTargetMinor != null && spendSoFarMinor != null;

  /// "AED 1,500 more on the card by 31 Dec" for a spend-to-unlock perk not
  /// yet reached; "unlocked this cycle" once reached. Null for anything
  /// else, so a row only claims what the catalog and the ledger show.
  String? unlockLine({bool withCard = true}) {
    if (!isSpendUnlock) return null;
    final left = spendLeftMinor!;
    if (left <= 0) {
      return unlocksNextCycle
          ? 'unlocked for next cycle'
          : 'unlocked this cycle';
    }
    final by = unlockBy!;
    return 'AED ${groupedAed(left)} more'
        '${withCard ? ' on $cardLabel' : ''} by ${by.day} ${_months[by.month - 1]}'
        '${unlocksNextCycle ? ' to unlock it next cycle' : ''}';
  }

  /// Catalog figures older than this are flagged for re-checking, matching
  /// the welcome-offer staleness bar.
  static const staleAfterDays = 45;

  bool isStale(DateTime now) {
    final c = checkedOn;
    if (source != BenefitSource.catalog) return false;
    if (c == null) return true;
    return now.difference(DateTime(c.year, c.month, c.day)).inDays >
        staleAfterDays;
  }

  BenefitState state(DateTime now) {
    final left = daysLeft(now);
    if (left != null && left < 0) return BenefitState.expired;
    if (countLeft == 0) return BenefitState.usedUp;
    // A cap row is live information (headroom left, or none), never a
    // locked benefit and never used-up-and-hidden when reached.
    if (isCap) return BenefitState.ready;
    // A spend target with no known progress, or a held card's welcome
    // offer before its spend since opening is tracked, is not "ready":
    // the user may not have met it (or used it years ago), so it waits in
    // the by-card list, in the catalog's own words.
    if (spendSoFarMinor == null &&
        ((spendTargetMinor ?? 0) > 0 || kind == BenefitKind.welcome)) {
      return BenefitState.unknown;
    }
    final p = progress;
    if (p != null && p < 1) {
      return p >= 0.5 ? BenefitState.close : BenefitState.locked;
    }
    if (detail.isEmpty && code == null && countTotal == null) {
      return BenefitState.unknown;
    }
    return BenefitState.ready;
  }

  BenefitItem copyWith({
    String? title,
    String? detail,
    String? code,
    int? countUsed,
    bool? hidden,
    DateTime? expiresOn,
  }) => BenefitItem(
    id: id,
    cardKey: cardKey,
    cardLabel: cardLabel,
    kind: kind,
    title: title ?? this.title,
    detail: detail ?? this.detail,
    conditions: conditions,
    source: source,
    countTotal: countTotal,
    countUsed: countUsed ?? this.countUsed,
    countPeriod: countPeriod,
    code: code ?? this.code,
    expiresOn: expiresOn ?? this.expiresOn,
    spendTargetMinor: spendTargetMinor,
    spendSoFarMinor: spendSoFarMinor,
    capLimitMinor: capLimitMinor,
    capUsedMinor: capUsedMinor,
    unlockBy: unlockBy,
    unlocksNextCycle: unlocksNextCycle,
    valueMinor: valueMinor,
    checkedOn: checkedOn,
    lowConfidence: lowConfidence,
    hidden: hidden ?? this.hidden,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'card_key': cardKey,
    'card_label': cardLabel,
    'kind': kind.name,
    'title': title,
    'detail': detail,
    if (conditions != null) 'conditions': conditions,
    'source': source.name,
    if (countTotal != null) 'count_total': countTotal,
    if (countUsed != null) 'count_used': countUsed,
    if (countPeriod != null) 'count_period': countPeriod,
    if (code != null) 'code': code,
    if (expiresOn != null)
      'expires_on': expiresOn!.toIso8601String().substring(0, 10),
    if (spendTargetMinor != null) 'spend_target_minor': spendTargetMinor,
    if (spendSoFarMinor != null) 'spend_so_far_minor': spendSoFarMinor,
    if (capLimitMinor != null) 'cap_limit_minor': capLimitMinor,
    if (capUsedMinor != null) 'cap_used_minor': capUsedMinor,
    if (valueMinor != null) 'value_minor': valueMinor,
    if (hidden) 'hidden': true,
  };

  static BenefitItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final m = Map<String, Object?>.from(raw);
    final id = m['id'], title = m['title'];
    if (id is! String || id.isEmpty || title is! String || title.isEmpty) {
      return null;
    }
    BenefitKind kind = BenefitKind.other;
    for (final k in BenefitKind.values) {
      if (k.name == m['kind']) kind = k;
    }
    return BenefitItem(
      id: id,
      cardKey: (m['card_key'] as String?) ?? '',
      cardLabel: (m['card_label'] as String?) ?? '',
      kind: kind,
      title: title,
      detail: (m['detail'] as String?) ?? '',
      conditions: m['conditions'] as String?,
      source: BenefitSource.user,
      countTotal: (m['count_total'] as num?)?.toInt(),
      countUsed: (m['count_used'] as num?)?.toInt(),
      countPeriod: m['count_period'] as String?,
      code: m['code'] as String?,
      expiresOn: DateTime.tryParse('${m['expires_on'] ?? ''}'),
      spendTargetMinor: (m['spend_target_minor'] as num?)?.toInt(),
      spendSoFarMinor: (m['spend_so_far_minor'] as num?)?.toInt(),
      capLimitMinor: (m['cap_limit_minor'] as num?)?.toInt(),
      capUsedMinor: (m['cap_used_minor'] as num?)?.toInt(),
      valueMinor: (m['value_minor'] as num?)?.toInt(),
      hidden: m['hidden'] == true,
    );
  }
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Whole dirhams from fils, grouped: 150000 -> "1,500".
String groupedAed(int minor) {
  final s = (minor / 100).round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

BenefitKind _kindOf(String key) => switch (key) {
  'lounge' => BenefitKind.lounge,
  'voucher' || 'vouchers' => BenefitKind.voucher,
  'cinema' => BenefitKind.cinema,
  'golf' => BenefitKind.golf,
  'valet' => BenefitKind.valet,
  'dining' => BenefitKind.dining,
  'insurance' => BenefitKind.insurance,
  'points' => BenefitKind.points,
  'cashback' => BenefitKind.cashback,
  _ => BenefitKind.other,
};

String benefitKindTitle(BenefitKind kind) => switch (kind) {
  BenefitKind.lounge => 'Airport lounge',
  BenefitKind.voucher => 'Voucher',
  BenefitKind.cinema => 'Cinema',
  BenefitKind.golf => 'Golf',
  BenefitKind.valet => 'Valet parking',
  BenefitKind.dining => 'Dining',
  BenefitKind.insurance => 'Insurance',
  BenefitKind.points => 'Points',
  BenefitKind.cashback => 'Cashback',
  BenefitKind.welcome => 'Welcome offer',
  BenefitKind.deal => 'Partner deal',
  BenefitKind.other => 'Benefit',
};

final _aedSpend = RegExp(
  r'AED\s?([\d,]+)\s+(?:(?:monthly|retail|prior-cycle|previous-cycle)\s+)*'
  r'spend\b|spend\s+of\s+AED\s?([\d,]+)',
  caseSensitive: false,
);
final _monthly = RegExp(r'month|cycle', caseSensitive: false);
final _previous = RegExp(
  r'previous|prior[- ]cycle|last cycle',
  caseSensitive: false,
);

/// The monthly spend a catalog perk asks for, read only from the
/// catalog's own words: "needs AED 8,000 monthly spend", conditions
/// "AED 5,000 spend in month", "previous-cycle spend of AED 10,000".
/// The conditions field wins (it is the rule itself); otherwise only the
/// first clause of the text counts, so a second clause about a guest or
/// a side perk ("second guest ... after AED 5,000") never becomes the
/// perk's own threshold. Null when no AED amount is tied to spend, or
/// nothing says the spend is per month/cycle: never a guessed period.
({int minor, bool previousCycle})? spendThreshold(
  String text, [
  String? conditions,
]) {
  final all = '$text ${conditions ?? ''}';
  if (!_monthly.hasMatch(all)) return null;
  RegExpMatch? m;
  final cond = conditions?.trim() ?? '';
  if (cond.isNotEmpty) m = _aedSpend.firstMatch(cond);
  m ??= _aedSpend.firstMatch(text.split(';').first);
  if (m == null) return null;
  final digits = (m.group(1) ?? m.group(2) ?? '').replaceAll(',', '');
  final aed = int.tryParse(digits);
  if (aed == null || aed <= 0) return null;
  return (minor: aed * 100, previousCycle: _previous.hasMatch(all));
}

/// Every benefit one catalog card carries: the benefits map (or legacy
/// list), partner deals, and its welcome offer as a spend-to-unlock item.
/// [spendSoFarMinor] fills welcome progress for a held card when known.
/// [cycleSpendMinor] is this cycle's spend on the held card and
/// [cycleEnd] the cycle's last day: a perk whose catalog words tie it to
/// monthly spend gets that as its unlock progress.
List<BenefitItem> catalogBenefits(
  CatalogCard card, {
  int? welcomeSpendSoFarMinor,
  int? cycleSpendMinor,
  DateTime? cycleEnd,
}) {
  final label = '${card.issuer} ${card.name}';
  final low = card.perks['confidence'] == 'low';
  final out = <BenefitItem>[];
  BenefitItem item(
    BenefitKind kind,
    String title,
    String detail, {
    String? conditions,
    int? countTotal,
    String? countPeriod,
    int? spendTargetMinor,
    int? spendSoFarMinor,
    int? valueMinor,
    DateTime? expiresOn,
    DateTime? unlockBy,
    bool unlocksNextCycle = false,
    String? idSuffix,
  }) => BenefitItem(
    id: '${card.id}:${idSuffix ?? kind.name}',
    cardKey: card.id,
    cardLabel: label,
    kind: kind,
    title: title,
    detail: detail,
    conditions: conditions,
    countTotal: countTotal,
    countPeriod: countPeriod,
    spendTargetMinor: spendTargetMinor,
    spendSoFarMinor: spendSoFarMinor,
    valueMinor: valueMinor,
    expiresOn: expiresOn,
    unlockBy: unlockBy,
    unlocksNextCycle: unlocksNextCycle,
    checkedOn: card.verifiedOn,
    lowConfidence: low,
  );

  final benefits = card.perks['benefits'];
  if (benefits is Map) {
    for (final e in benefits.entries) {
      final kind = _kindOf('${e.key}');
      final v = e.value;
      if (v is! Map) continue;
      final text = (v['text'] as String?)?.trim() ?? '';
      final perYear = (v['count_per_year'] as num?)?.toInt();
      final perMonth = (v['count_per_month'] as num?)?.toInt();
      final conditions = (v['conditions'] as String?)?.trim();
      // Progress only with real cycle spend; without it the catalog's
      // own words carry the condition and nothing is claimed.
      final threshold = cycleSpendMinor == null
          ? null
          : spendThreshold(text, conditions);
      out.add(
        item(
          kind,
          benefitKindTitle(kind),
          text,
          conditions: conditions,
          spendTargetMinor: threshold?.minor,
          spendSoFarMinor: threshold == null ? null : cycleSpendMinor,
          unlockBy: threshold == null ? null : cycleEnd,
          unlocksNextCycle: threshold?.previousCycle ?? false,
          countTotal: perYear ?? perMonth,
          countPeriod: perYear != null
              ? 'year'
              : perMonth != null
              ? 'month'
              : null,
        ),
      );
    }
  } else if (benefits is List) {
    for (final raw in benefits) {
      if (raw is! Map) continue;
      final name = raw['name'];
      if (name is! String || name.isEmpty) continue;
      final aed = (raw['value_aed_year'] as num?)?.toDouble();
      out.add(
        item(
          _kindOf(name.toLowerCase()),
          name,
          '',
          valueMinor: aed == null ? null : (aed * 100).round(),
          idSuffix: name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-'),
        ),
      );
    }
  }

  final deals = card.perks['deals'];
  if (deals is List) {
    for (var i = 0; i < deals.length; i++) {
      final d = deals[i];
      if (d is! Map) continue;
      final name = (d['name'] as String?)?.trim();
      if (name == null || name.isEmpty) continue;
      out.add(
        item(
          BenefitKind.deal,
          name,
          (d['note'] as String?)?.trim() ?? '',
          conditions: (d['conditions'] as String?)?.trim(),
          idSuffix: 'deal-$i',
        ),
      );
    }
  }

  final welcome = card.perks['welcome_offer'];
  if (welcome is Map) {
    final text = (welcome['text'] as String?)?.trim() ?? '';
    if (text.isNotEmpty) {
      final value = (welcome['value_aed_est'] as num?)?.toDouble();
      out.add(
        item(
          BenefitKind.welcome,
          'Welcome offer',
          text,
          spendTargetMinor: (welcome['min_spend_minor'] as num?)?.toInt(),
          spendSoFarMinor: welcomeSpendSoFarMinor,
          valueMinor: value == null ? null : (value * 100).round(),
          expiresOn: DateTime.tryParse('${welcome['valid_until'] ?? ''}'),
        ),
      );
    }
  }
  return out;
}

/// Catalog items with the user's own merged over them: a user item with a
/// catalog id replaces it (edit), `hidden` removes it, new ids append.
List<BenefitItem> mergeBenefits(
  List<BenefitItem> catalog,
  List<BenefitItem> user,
) {
  final byId = {for (final b in catalog) b.id: b};
  for (final u in user) {
    byId[u.id] = u;
  }
  return [
    for (final b in byId.values)
      if (!b.hidden) b,
  ];
}

/// The hub's sections. Ready and close-to-unlocking lead (what can I use,
/// what am I nearly at); lounge and vouchers get their own shelves; the
/// rest groups by card behind disclosure. Expired/used-up sink out of
/// every shelf except by-card, where they stay visible but last.
class BenefitsWallet {
  const BenefitsWallet({
    required this.ready,
    required this.close,
    required this.lounge,
    required this.vouchers,
    required this.pointsAndCashback,
    required this.byCard,
    this.expiringSoon = const [],
  });

  /// Live benefits expiring within [expiringSoonDays], soonest first:
  /// the use-it-or-lose-it shelf that leads the wallet (CardPointers /
  /// MaxRewards lead with expiring credits; a ready list alone buries
  /// the one voucher that dies this week).
  final List<BenefitItem> expiringSoon;
  final List<BenefitItem> ready;
  final List<BenefitItem> close;
  final List<BenefitItem> lounge;
  final List<BenefitItem> vouchers;
  final List<BenefitItem> pointsAndCashback;

  /// Card label -> its benefits, ready first.
  final Map<String, List<BenefitItem>> byCard;

  bool get isEmpty => byCard.isEmpty;

  /// Known worth of the expiring-soon shelf, in fils. Only items with a
  /// known value count; unknown worth is never invented, so this is a
  /// floor ("at least AED X"), not a total.
  int get valueAtRiskMinor =>
      expiringSoon.fold(0, (a, b) => a + (b.valueMinor ?? 0));
}

/// How far ahead the use-it-or-lose-it shelf looks.
const expiringSoonDays = 30;

int _rank(BenefitItem b, DateTime now) => switch (b.state(now)) {
  BenefitState.ready => 0,
  BenefitState.close => 1,
  BenefitState.locked => 2,
  BenefitState.unknown => 3,
  BenefitState.usedUp => 4,
  BenefitState.expired => 5,
};

BenefitsWallet benefitsWallet(
  List<BenefitItem> items, {
  required DateTime now,
}) {
  final sorted = [...items]
    ..sort((a, b) {
      final r = _rank(a, now).compareTo(_rank(b, now));
      if (r != 0) return r;
      // Soonest expiry first among equals; no expiry last.
      final ad = a.daysLeft(now), bd = b.daysLeft(now);
      if (ad != bd) {
        if (ad == null) return 1;
        if (bd == null) return -1;
        return ad.compareTo(bd);
      }
      final c = a.cardLabel.compareTo(b.cardLabel);
      return c != 0 ? c : a.title.compareTo(b.title);
    });
  bool live(BenefitItem b) =>
      b.state(now) != BenefitState.expired &&
      b.state(now) != BenefitState.usedUp;
  final byCard = <String, List<BenefitItem>>{};
  for (final b in sorted) {
    byCard.putIfAbsent(b.cardLabel, () => []).add(b);
  }
  final expiringSoon = [
    for (final b in sorted)
      if (live(b) &&
          b.daysLeft(now) != null &&
          b.daysLeft(now)! >= 0 &&
          b.daysLeft(now)! <= expiringSoonDays)
        b,
  ]..sort((a, b) => a.daysLeft(now)!.compareTo(b.daysLeft(now)!));
  return BenefitsWallet(
    expiringSoon: expiringSoon,
    // Cap rows shelf only under points-and-cap (and by-card): ready/close
    // are about perks to use or unlock, and showing a cap there hides it
    // from its proper shelf via the no-repeat rule (#393).
    ready: [
      for (final b in sorted)
        if (!b.isCap && b.state(now) == BenefitState.ready) b,
    ],
    // Nearest to unlocking first: the perk one more shop away leads.
    close: [
      for (final b in sorted)
        if (!b.isCap &&
            (b.state(now) == BenefitState.close ||
                b.state(now) == BenefitState.locked))
          b,
    ]..sort((a, b) => (b.progress ?? 0).compareTo(a.progress ?? 0)),
    lounge: [
      for (final b in sorted)
        if (b.kind == BenefitKind.lounge && live(b)) b,
    ],
    vouchers: [
      for (final b in sorted)
        if (b.kind == BenefitKind.voucher && live(b)) b,
    ],
    pointsAndCashback: [
      for (final b in sorted)
        if ((b.kind == BenefitKind.points || b.kind == BenefitKind.cashback) &&
            live(b))
          b,
    ],
    byCard: byCard,
  );
}

/// Expiry reminders: 09:00 a week before and the day before, future only —
/// the same cadence as welcome-offer reminders.
List<DateTime> benefitReminderTimes(BenefitItem b, DateTime now) {
  final e = b.expiresOn;
  if (e == null) return const [];
  return [
    for (final back in const [7, 1])
      if (DateTime(e.year, e.month, e.day - back, 9).isAfter(now))
        DateTime(e.year, e.month, e.day - back, 9),
  ];
}

/// One-line plain answer for Ask Pulse ("which card gives me lounge?",
/// "any vouchers expiring?"), built only from known items. Soonest
/// expiry first, so the use-it-or-lose-it item is never buried under
/// alphabetical ready perks. A count is only claimed as "left" when
/// usage is tracked; otherwise the allowance is stated as such.
String benefitAnswer(
  List<BenefitItem> items, {
  BenefitKind? kind,
  bool expiringOnly = false,
  required DateTime now,
}) {
  final live =
      [
        for (final b in items)
          if ((kind == null || b.kind == kind) &&
              b.state(now) != BenefitState.expired &&
              b.state(now) != BenefitState.usedUp &&
              (!expiringOnly ||
                  (b.daysLeft(now) != null &&
                      b.daysLeft(now)! >= 0 &&
                      b.daysLeft(now)! <= expiringSoonDays)))
            b,
      ]..sort((a, b) {
        final ad = a.daysLeft(now), bd = b.daysLeft(now);
        if (ad != bd) {
          if (ad == null) return 1;
          if (bd == null) return -1;
          return ad.compareTo(bd);
        }
        final r = _rank(a, now).compareTo(_rank(b, now));
        return r != 0 ? r : a.cardLabel.compareTo(b.cardLabel);
      });
  if (live.isEmpty) {
    if (expiringOnly) {
      return 'Nothing is expiring in the next $expiringSoonDays days '
          'on the benefits I can see.';
    }
    return kind == null
        ? 'No card benefits on file yet. Add a voucher or check a card '
              'against the catalog and I will track them here.'
        : 'No ${benefitKindTitle(kind).toLowerCase()} benefit on file '
              'for your cards yet.';
  }
  String line(BenefitItem b) {
    final parts = <String>['${b.cardLabel}: ${b.title}'];
    final left = b.countLeft;
    if (left != null) {
      parts.add('$left of ${b.countTotal} left');
    } else if (b.countTotal != null) {
      parts.add(
        '${b.countTotal} per ${b.countPeriod ?? 'period'} '
        '(used not tracked yet)',
      );
    }
    final capLeft = b.capLeftMinor;
    if (capLeft != null) {
      parts.add('AED ${(capLeft / 100).round()} cap left');
    }
    final unlock = b.unlockLine(withCard: false);
    final spendLeft = b.spendLeftMinor;
    if (unlock != null) {
      parts.add(unlock);
    } else if (spendLeft != null &&
        spendLeft > 0 &&
        b.kind != BenefitKind.cashback) {
      parts.add('AED ${(spendLeft / 100).round()} more to unlock');
    }
    final days = b.daysLeft(now);
    if (days != null) {
      parts.add(
        days == 0
            ? 'expires today'
            : days == 1
            ? 'expires tomorrow'
            : '$days days left',
      );
    }
    if (b.isStale(now)) parts.add('check with your bank');
    return parts.join(', ');
  }

  final soon = live.first.daysLeft(now);
  final head = soon != null && soon <= 7
      ? 'Use it or lose it: '
      : expiringOnly
      ? 'Expiring soon: '
      : '';
  final shown = live.take(5).map(line).join('; ');
  final more = live.length > 5 ? '; and ${live.length - 5} more in Cards' : '';
  return '$head$shown$more.';
}
