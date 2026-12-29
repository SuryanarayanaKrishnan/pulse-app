import '../core/engine/cap_tracker.dart';
import '../core/engine/dates.dart';
import '../core/engine/pay_cycle.dart';
import '../core/utils/money.dart';
import 'card_util.dart' show cardDuesLabel;
import 'models.dart';
import 'splits_util.dart';

/// "Why this number": the exact payments behind a figure and where each one
/// came from. Pure Dart over the on-device ledger, so the sheet can show the
/// same working that produced the figure, and tests can pin it.

/// How a payment reached Pulse, one step finer than [TxSource]: a matched
/// emailed receipt is proof of its own.
enum Evidence {
  sms('SMS', 'Bank text message'),
  shortcut('Shortcut', 'Apple Pay Shortcut'),
  wallet('Wallet', 'Wallet notification'),
  statement('Statement', 'Card statement'),
  email('Email', 'Bank email or receipt'),
  manual('Manual', 'Typed in by you');

  const Evidence(this.label, this.long);
  final String label;
  final String long;

  /// Read by Pulse from a bank message or statement, not typed.
  bool get automatic => this != manual;
}

Evidence evidenceOf(Transaction t) => switch (t.source) {
  TxSource.sms => Evidence.sms,
  TxSource.applePayShortcut => Evidence.shortcut,
  TxSource.walletNotification => Evidence.wallet,
  TxSource.statement => Evidence.statement,
  TxSource.email || TxSource.emailReceipt => Evidence.email,
  TxSource.manual => t.receiptRef != null ? Evidence.email : Evidence.manual,
};

/// A payment that counts toward Spent (same rule the Budget uses): money out
/// (or a refund, which takes it back off), not hidden, not a move between
/// your own accounts, an expense category, and in the home currency or
/// convertible to it (#579).
bool countsAsSpend(Transaction t) =>
    t.inHome &&
    (!t.isIncome || t.refund) &&
    !t.excluded &&
    !t.isOwnTransfer &&
    t.category.kind == CategoryKind.expense;

/// One payment in the working, with what it adds to the figure.
class WhyLine {
  const WhyLine(this.tx, this.amount, {this.overCap = false});
  final Transaction tx;

  /// What this payment adds to the figure, in [WhyBreakdown.unit].
  final double amount;

  /// A cap working only: the cap was already full when this one came, so it
  /// earned nothing.
  final bool overCap;
}

/// How many payments, and how much, came in through one [Evidence].
class SourceShare {
  const SourceShare(this.evidence, this.count, this.amount);
  final Evidence evidence;
  final int count;
  final double amount;
}

class WhyBreakdown {
  const WhyBreakdown({
    required this.title,
    required this.total,
    required this.lines,
    this.unit = 'AED',
    this.note,
    this.estimate = false,
  });

  final String title;

  /// The figure on the screen the person tapped.
  final double total;
  final List<WhyLine> lines;
  final String unit;

  /// One honest line about how the figure was worked out.
  final String? note;

  /// The figure is a close estimate (a cap's cashback at its category rate).
  final bool estimate;

  double get itemised => lines.fold(0.0, (a, l) => a + l.amount);

  /// The part of [total] that no listed payment explains (a split's share
  /// taken off, say). Zero when the lines add up.
  double get gap {
    final g = total - itemised;
    return g.abs() < 0.5 ? 0 : g;
  }

  bool get hasGap => gap != 0;

  List<SourceShare> get bySource {
    final count = <Evidence, int>{};
    final amount = <Evidence, double>{};
    for (final l in lines) {
      final e = evidenceOf(l.tx);
      count[e] = (count[e] ?? 0) + 1;
      amount[e] = (amount[e] ?? 0) + l.amount;
    }
    return [
      for (final e in Evidence.values)
        if (count.containsKey(e)) SourceShare(e, count[e]!, amount[e]!),
    ]..sort((a, b) => b.amount.compareTo(a.amount));
  }

  /// Share of the listed amount Pulse read itself, 0 to 1.
  double get autoShare {
    final sum = lines.fold(0.0, (a, l) => a + l.amount.abs());
    if (sum == 0) return 1;
    final auto = lines
        .where((l) => evidenceOf(l.tx).automatic)
        .fold(0.0, (a, l) => a + l.amount.abs());
    return auto / sum;
  }

  /// Payments you have not looked at yet.
  int get unreviewed => lines.where((l) => !l.tx.reviewed).length;
}

List<WhyLine> _newestFirst(List<WhyLine> l) =>
    l..sort((a, b) => b.tx.date.compareTo(a.tx.date));

/// The payments behind "Spent" for the month holding [today], or for one
/// category of it. [total] is the figure that was on screen.
WhyBreakdown whySpent(
  List<Transaction> all, {
  required CalDate today,
  required double total,
  String? categoryId,
  String? categoryLabel,
  int payday = 1,
}) {
  final lines = <WhyLine>[];
  // The budget month, which with a payday is the pay cycle, not the calendar
  // month: the lines must be the payments the figure on screen counted.
  final cycle = payCycleOn(today, payday);
  for (final t in all) {
    if (!countsAsSpend(t)) continue;
    final d = toDubaiDate(t.date);
    if (!cycle.contains(d)) continue;
    if (categoryId != null && t.category.id != categoryId) continue;
    lines.add(WhyLine(t, t.spendAmount));
  }
  return WhyBreakdown(
    title: categoryLabel ?? 'Spent this month',
    total: total,
    // The home currency (#579): every line's spendAmount is in it.
    unit: all.isEmpty ? 'AED' : all.first.homeCurrency,
    lines: _newestFirst(lines),
    note:
        'Card and account payments this month, not your own transfers or '
        'anything you excluded.',
  );
}

/// The payments behind a cashback cap meter: this cycle's spend on the card
/// (and any card sharing its cap) in the meter's categories, each with the
/// cashback it earns at the meter's rate, up to the cap.
WhyBreakdown whyCap(List<Transaction> all, CardCapStatus card, CapMeter m) {
  final cards = {card.cardId, ...card.sharedWith};
  final rate = m.rate;
  final picked = <Transaction>[];
  for (final t in all) {
    // Card caps count in the card's own billing currency (AED), whatever the
    // home currency is (#581).
    if (!cards.contains(t.cardId) || t.currency != 'AED' || !countsAsSpend(t))
      continue;
    final d = toDubaiDate(t.date);
    if (d < card.cycleStart || d > card.cycleEnd) continue;
    if (!m.isTotal && !m.categories.contains(_slug(t.category.id))) continue;
    picked.add(t);
  }
  picked.sort((a, b) => a.date.compareTo(b.date));
  var left = m.capAed;
  final lines = <WhyLine>[];
  for (final t in picked) {
    final want = rate == null ? 0.0 : t.amount * rate;
    final got = want < left ? want : left;
    left -= got;
    lines.add(WhyLine(t, got, overCap: want > 0 && got < want - 0.005));
  }
  return WhyBreakdown(
    title: m.isTotal ? '${card.title} cashback' : '${card.title}, ${m.label}',
    total: m.earnedAed,
    unit: m.isCashback ? 'AED' : 'AED value',
    estimate: true,
    lines: _newestFirst(lines),
    note: rate == null
        ? 'This rule pays nothing itself.'
        : 'Each payment at ${_pct(rate)}%, '
              'stopping at the AED ${m.capAed.toStringAsFixed(0)} cap. '
              'The bank\'s own figure on your statement is final.',
  );
}

/// Reward rules see a custom category as `other`.
String _slug(String id) => id.startsWith('c_') ? 'other' : id;

String _pct(double rate) {
  final v = rate * 100;
  return (v - v.roundToDouble()).abs() < 0.005
      ? v.round().toString()
      : v.toStringAsFixed(1);
}

// ---------------------------------------------------------------------------
// Figures that are built from holdings, balances or cards rather than from
// payments: net worth, card rewards.
// ---------------------------------------------------------------------------

/// How a holding's value was arrived at.
enum ValueBasis {
  typed('Typed by you'),
  market('Priced from the market'),
  balance('Balance from your captured payments'),
  owed('Balance owed on the card'),
  estimate('Estimated by Pulse');

  const ValueBasis(this.label);
  final String label;
}

ValueBasis basisOf(Asset a) {
  final id = a.id;
  if (id.startsWith('fund:') ||
      id.startsWith('stock:') ||
      id.startsWith('jewel:')) {
    return ValueBasis.market;
  }
  if (id.startsWith('card:')) return ValueBasis.owed;
  if (id.startsWith('account:')) return ValueBasis.balance;
  return a.editable ? ValueBasis.typed : ValueBasis.estimate;
}

class WhyRow {
  const WhyRow(this.title, this.amount, {this.subtitle, this.basis});
  final String title;
  final double amount;
  final String? subtitle;
  final ValueBasis? basis;
}

class WhySection {
  const WhySection(this.title, this.rows);
  final String title;
  final List<WhyRow> rows;
  double get subtotal => rows.fold(0.0, (a, r) => a + r.amount);
}

/// A figure shown as sections of holdings. [signed] sections add, the
/// negative ones (what you owe) are subtracted from the total.
class WhyTree {
  const WhyTree({
    required this.title,
    required this.total,
    required this.sections,
    this.negative = const {},
    this.note,
    this.prices = const [],
    this.pricesLive = true,
    this.estimate = false,
    this.unit = 'AED',
  });
  final String title;
  final double total;
  final List<WhySection> sections;

  /// The currency every figure in the tree is in: the home currency for net
  /// worth and cash flow (#583), the card's or account's own (AED) for card,
  /// account and split figures.
  final String unit;

  /// Titles of sections that are taken off.
  final Set<String> negative;
  final String? note;
  final List<PriceInput> prices;

  /// False when the prices are cached or bundled values.
  final bool pricesLive;
  final bool estimate;

  double get itemised => sections.fold(
    0.0,
    (a, s) => a + (negative.contains(s.title) ? -s.subtotal : s.subtotal),
  );
  double get gap {
    final g = total - itemised;
    return g.abs() < 0.5 ? 0 : g;
  }

  bool get hasGap => gap != 0;
}

/// What makes up net worth: each holding with how it was valued, what you
/// owe, and the prices used.
WhyTree whyNetWorth(List<Asset> assets, NetWorth nw) {
  final byKind = <AssetKind, List<Asset>>{};
  for (final a in assets) {
    byKind.putIfAbsent(a.kind, () => []).add(a);
  }
  WhySection section(AssetKind k) {
    final rows = [
      for (final a in byKind[k]!)
        WhyRow(
          a.name,
          a.value,
          subtitle: a.note.isEmpty ? null : a.note,
          basis: basisOf(a),
        ),
    ]..sort((a, b) => b.amount.compareTo(a.amount));
    return WhySection(k.label, rows);
  }

  final owned = [
    for (final k in AssetKind.values)
      if (k != AssetKind.liability && byKind.containsKey(k)) section(k),
  ]..sort((a, b) => b.subtotal.compareTo(a.subtotal));
  final owe = byKind.containsKey(AssetKind.liability)
      ? [section(AssetKind.liability)]
      : <WhySection>[];
  return WhyTree(
    title: 'Total worth',
    total: nw.total,
    sections: [...owned, ...owe],
    negative: {for (final s in owe) s.title},
    note:
        'Everything you own, minus everything you owe, worked out on this '
        'phone.',
    prices: nw.prices,
    pricesLive: nw.pricesLive,
    // Holdings and the total are in the home currency (#582, #583).
    unit: nw.currency,
  );
}

/// Card rewards by card: [perCard] is (card name, reward in AED).
WhyTree whyRewards(List<(String, double)> perCard, {required double total}) {
  final rows = [
    for (final (name, v) in perCard)
      if (v > 0) WhyRow(name, v, basis: ValueBasis.estimate),
  ]..sort((a, b) => b.amount.compareTo(a.amount));
  return WhyTree(
    title: 'Card rewards, last 90 days',
    total: total,
    sections: [WhySection('By card', rows)],
    estimate: true,
    note:
        'Worked out from your spending and each card\'s published earn '
        'rates and caps. Your statement shows what the bank actually paid.',
  );
}

/// Expected cash at month end: what is in your accounts, what is already
/// promised, and the typical spending still to come.
///
/// [accounts] and [dues] are rows with positive amounts. [committed] is the
/// engine's total of bills and card dues; whatever [dues] do not explain is
/// shown as recurring bills.
WhyTree whyCashFlow({
  required List<WhyRow> accounts,
  required List<WhyRow> dues,
  required double cashNow,
  required double committed,
  required double projectedEnd,
  String unit = 'AED',
}) {
  final dueSum = dues.fold(0.0, (a, r) => a + r.amount);
  final bills = committed - dueSum;
  final goingOut = [
    ...dues,
    if (bills > 0.5)
      WhyRow(
        'Recurring bills still to come',
        bills,
        subtitle: 'Rent, subscriptions and other repeats this month',
      ),
  ];
  final typical = cashNow - committed - projectedEnd;
  return WhyTree(
    title: 'Expected at month end',
    total: projectedEnd,
    estimate: true,
    // Every row in the home currency (#583); the caller converts card dues.
    unit: unit,
    sections: [
      WhySection('Cash today', accounts),
      WhySection('Still to go out', goingOut),
      if (typical.abs() > 0.5)
        WhySection('Typical spending still to come', [
          WhyRow(
            'Based on your spending so far this month',
            typical,
            basis: ValueBasis.estimate,
          ),
        ]),
    ],
    negative: const {'Still to go out', 'Typical spending still to come'},
    note:
        'What you have now, less known bills and card dues, less what you '
        'usually spend over the rest of the month.',
  );
}

/// Who owes whom, group by group: your balance in each split group.
///
/// Groups keep their own currency (#632). With [toHome] and [unit] (the
/// home currency) each balance is converted to it, and a group kept in
/// another currency says what it is there; a group with no rate is left
/// out. Without them every balance is taken as it is, in AED.
WhyTree whySplits(
  List<SplitGroup> groups, {
  ToHome? toHome,
  String unit = 'AED',
}) {
  final owed = <WhyRow>[], owe = <WhyRow>[];
  for (final g in groups) {
    final raw = groupBalances(g)['me'] ?? 0;
    if (raw.abs() < 0.005) continue;
    final v = toHome == null ? raw : toHome(raw, g.currency);
    if (v == null) continue;
    final n = g.expenses.length;
    final own = toHome != null && g.currency != unit
        ? ' · ${Money.fmt(raw.abs(), g.currency)} in the group'
        : '';
    final row = WhyRow(
      g.name,
      v.abs(),
      subtitle: '$n expense${n == 1 ? '' : 's'}$own',
    );
    (v > 0 ? owed : owe).add(row);
  }
  for (final l in [owed, owe]) {
    l.sort((a, b) => b.amount.compareTo(a.amount));
  }
  final o = owed.fold(0.0, (a, r) => a + r.amount);
  final w = owe.fold(0.0, (a, r) => a + r.amount);
  return WhyTree(
    title: 'Splits',
    total: o - w,
    sections: [
      if (owed.isNotEmpty) WhySection('You are owed', owed),
      if (owe.isNotEmpty) WhySection('You owe', owe),
    ],
    negative: const {'You owe'},
    unit: unit,
    note:
        'Your balance in each group: what you paid for others, less your '
        'share, after confirmed settlements.',
  );
}

/// What makes up "Total due" on Cards: each card's due, and whether that is
/// the statement amount or the running balance.
WhyTree whyCardDues(List<CreditCard> cards) {
  String d(DateTime t) =>
      '${t.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][t.month - 1]}';
  final rows = [
    for (final k in cards)
      if (k.totalDue > 0)
        WhyRow(
          '${k.issuer} ${k.name}'.trim(),
          k.totalDue,
          subtitle: [
            k.statementBalance != null
                ? 'From the last statement'
                : 'Spent so far, bill not in yet',
            if (k.hasDueDate) 'due ${d(k.dueDate)}',
          ].join(' · '),
        ),
  ]..sort((a, b) => b.amount.compareTo(a.amount));
  return WhyTree(
    title: cardDuesLabel(cards),
    total: cards.fold(0.0, (a, k) => a + k.totalDue),
    sections: [WhySection('By card', rows)],
    note:
        'What you owe on each card: the statement amount when one has '
        'arrived. While a bill is not in yet, what you have spent on it so far.',
  );
}

/// What makes up "Total balance": each bank account.
///
/// Accounts keep their own currency (#632). With [toHome] and [unit] (the
/// home currency) each balance is converted to it, and an account in
/// another currency says what it holds there; one with no rate is left out.
WhyTree whyAccountBalance(
  List<BankAccount> accounts, {
  ToHome? toHome,
  String unit = 'AED',
}) {
  final rows = <WhyRow>[];
  for (final a in accounts) {
    final v = toHome == null ? a.balance : toHome(a.balance, a.currency);
    if (v == null) continue;
    rows.add(
      WhyRow(
        a.label,
        v,
        subtitle: toHome != null && a.currency != unit
            ? Money.fmt(a.balance, a.currency)
            : null,
      ),
    );
  }
  rows.sort((a, b) => b.amount.compareTo(a.amount));
  return WhyTree(
    title: 'Total balance',
    total: rows.fold(0.0, (a, r) => a + r.amount),
    sections: [WhySection('By account', rows)],
    unit: unit,
    note: 'The latest balance of each account, from bank texts and emails.',
  );
}
