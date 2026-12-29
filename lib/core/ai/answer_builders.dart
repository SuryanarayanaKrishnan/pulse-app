/// Builds the structured Ask Pulse answers ([AnswerCard]) from real
/// records: what is due, subscriptions, spending, a month against the last,
/// "can I afford it", what is free today, card balances, one payment,
/// cashback, the best card and benefits.
///
/// Every amount here is read from the records handed in, in fils, and every
/// total is summed from those rows. Nothing is estimated unless the card
/// says so in its confidence line. A builder returns null when it has
/// nothing to show, and the plain sentence is used instead.
library;

import '../../data/card_ranking.dart' show CardStanding;
import '../../data/insights.dart' show SafeToSpend;
import '../../data/models.dart';
import '../engine/benefits_wallet.dart';
import 'answer_card.dart';
import 'ask_currency.dart';
import 'assistant_services.dart' show SubLine;

/// A payment that comes off on a date: a card due or a subscription.
typedef DueItem = ({String what, double amount, DateTime on});

const _mon = [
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

int _minor(double aed) => (aed * 100).round();

/// "AED 1,240" for whole dirhams, "AED 230.50" with fils. Exact, never
/// rounded away. Always AED: card answers (balances, cashback, best card,
/// benefits) use it, because cards bill in AED. Answers about the ledger
/// (spending, budgets, safe to spend, what is due) use [askMinor], in the
/// person's home currency (#584).
String aedMinor(int minor) {
  final neg = minor < 0;
  final abs = minor.abs();
  final whole = (abs ~/ 100).toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]},',
  );
  final fils = abs % 100;
  return '${neg ? '-' : ''}AED $whole'
      '${fils == 0 ? '' : '.${fils.toString().padLeft(2, '0')}'}';
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// "17 Dec".
String shortDate(DateTime d) => '${d.day} ${_mon[d.month - 1]}';

/// "16–30 Dec", or "28 Dec – 3 Jan" across months.
String dateRange(DateTime from, DateTime to) {
  if (from.year == to.year && from.month == to.month) {
    return from.day == to.day
        ? shortDate(from)
        : '${from.day}–${to.day} ${_mon[to.month - 1]}';
  }
  return '${shortDate(from)} – ${shortDate(to)}';
}

String _plural(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

// ---- due --------------------------------------------------------------------

/// What comes off from today through the next [days] days: date / logo /
/// name / amount rows, All + Due-this-week filters, the summed total,
/// where it came from and what was checked. Null when nothing is due (the
/// plain sentence is clearer than an empty table).
///
/// [payday] adds "Next payday 25 Dec" to the lead. [reservedMinor] is
/// what the plan already holds back for bills and card dues before
/// [reservedUntil] (the next payday or month end): "Already set aside in
/// your plan" shows only when every row falls before then and that hold
/// covers the whole total.
AnswerCard? dueSoonCard(
  List<DueItem> items,
  DateTime now, {
  required int days,
  DateTime? payday,
  int? reservedMinor,
  DateTime? reservedUntil,
  int? cardsRead,
  int? subsRead,
  List<String> sources = const ['your cards', 'subscriptions'],
}) {
  final today = _day(now);
  final end = today.add(Duration(days: days));
  final soon = [
    for (final i in items)
      if (!i.on.isBefore(today) && !i.on.isAfter(end)) i,
  ]..sort((a, b) => a.on.compareTo(b.on));
  if (soon.isEmpty) return null;
  final total = soon.fold<int>(0, (a, i) => a + _minor(i.amount));
  final sameDay = soon.every((i) => _sameDay(i.on, soon.first.on));
  final first = shortDate(soon.first.on);
  final when = soon.length == 1
      ? ', on **$first**.'
      : sameDay
      ? ', ${soon.length == 2 ? 'both' : 'all'} on **$first**.'
      : ', from **$first** to **${shortDate(soon.last.on)}**.';
  final pay = payday == null || payday.isBefore(today)
      ? ''
      : ' Next payday **${shortDate(payday)}**.';
  final cards = soon.where((i) => i.what.contains('••')).length;
  final subs = soon.length - cards;
  final set =
      reservedMinor != null &&
      reservedUntil != null &&
      reservedMinor >= total &&
      soon.every((i) => _day(i.on).isBefore(_day(reservedUntil)));
  return AnswerCard(
    currency: askCurrency,
    kind: AnswerKind.due,
    eyebrow: 'DUE · ${dateRange(today, end).toUpperCase()}',
    headline: soon.length == 1
        ? '1 payment on $first'
        : '${soon.length} payments${sameDay ? ', all on $first' : ''}',
    lead: leadOf('**${_plural(soon.length, 'payment')}**$when$pay'),
    heroContext: set ? 'Already set aside in your plan' : null,
    listTitle: 'Coming up',
    rows: [
      for (final i in soon)
        AnswerRow(
          name: i.what,
          amountMinor: _minor(i.amount),
          date: i.on,
          kind: i.what.contains('••')
              ? AnswerRowKind.bank
              : AnswerRowKind.merchant,
        ),
    ],
    // Statement and renewal-email sources (#502) join the line when used.
    provenance: () {
      final extra = sources.skip(2).toList();
      final base = cards > 0 && subs > 0
          ? 'From your card bills + subscriptions'
          : cards > 0
          ? 'From your card bills'
          : 'From your subscriptions';
      return extra.isEmpty ? base : '$base + ${extra.join(' + ')}';
    }(),
    from: today,
    to: end,
    asOf: now,
    workings: [
      if (cardsRead != null)
        'Read ${_plural(cardsRead, 'card')} with a balance and a due date',
      if (subsRead != null) 'Read ${_plural(subsRead, 'subscription')}',
      'Kept the ${_plural(soon.length, 'payment')} due ${dateRange(today, end)}',
      'Added them up: ${askMinor(total)}',
      if (set)
        'Checked your plan holds ${askMinor(reservedMinor)} for bills and '
            'card dues before ${shortDate(reservedUntil)}',
    ],
    filters: days > 7
        ? const [AnswerFilter('All', null), AnswerFilter('Due this week', 7)]
        : const [],
    followUps: const [
      'Which subscriptions should I look at?',
      'How much can I spend today?',
      'When is payday?',
    ],
  );
}

// ---- subscriptions ----------------------------------------------------------

/// Monthly equivalent of a subscription charge, so mixed cadences add up
/// honestly. Unknown/custom cadence counts as monthly (its next date and
/// per-charge price still show in the row detail).
int subMonthlyMinor(SubLine s) {
  final f = switch (s.cadence) {
    'weekly' => 52 / 12,
    'fortnightly' => 26 / 12,
    'quarterly' => 1 / 3,
    'half_yearly' => 1 / 6,
    'yearly' => 1 / 12,
    _ => 1.0,
  };
  return (s.amountMinor * f).round();
}

String _flagWords(String f) => switch (f) {
  'priceRise' => 'price went up',
  'trialEnding' => 'free trial ending',
  'unused' => 'not used lately',
  _ => f,
};

/// Subscriptions: merchant logo, monthly-equivalent amount, next date,
/// cadence + flags in the detail. The hero is the monthly total.
AnswerCard? subscriptionsCard(
  List<SubLine> subs,
  DateTime now, {
  Set<String> fromMail = const {},
}) {
  if (subs.isEmpty) return null;
  final sorted = [...subs]
    ..sort((a, b) => subMonthlyMinor(b).compareTo(subMonthlyMinor(a)));
  final flagged = subs.where((s) => s.flags.isNotEmpty).length;
  final mixed = subs.any((s) => s.cadence != 'monthly');
  final total = subs.fold<int>(0, (a, s) => a + subMonthlyMinor(s));
  return AnswerCard(
    currency: askCurrency,
    kind: AnswerKind.subscriptions,
    eyebrow: 'SUBSCRIPTIONS · PER MONTH',
    headline:
        '${_plural(subs.length, 'subscription')}'
        '${flagged > 0 ? ', $flagged to look at' : ''}',
    lead: leadOf(
      '**${_plural(subs.length, 'subscription')}**, '
      '${mixed ? 'about ' : ''}**${askMinor(total)} a month**.'
      '${flagged > 0 ? ' **$flagged to look at**.' : ''}',
    ),
    listTitle: 'Your subscriptions',
    rows: [
      for (final s in sorted)
        AnswerRow(
          name: s.merchant,
          amountMinor: subMonthlyMinor(s),
          date: DateTime.tryParse(s.nextOn),
          flagged: s.flags.isNotEmpty,
          detail:
              '${askMinor(s.amountMinor)} ${s.cadence.replaceAll('_', ' ')}'
              '${s.flags.isEmpty ? '' : ' · ${s.flags.map(_flagWords).join(', ')}'}'
              '${fromMail.contains(s.key) ? ' · renewal email' : ''}',
        ),
    ],
    provenance: fromMail.isEmpty
        ? 'From your subscriptions, found in your payments'
        : 'From your subscriptions, found in your payments + renewal emails',
    asOf: now,
    workings: [
      'Read ${_plural(subs.length, 'subscription')} found in your payments',
      if (mixed) 'Turned weekly, quarterly and yearly prices into a month',
      'Added them up: ${askMinor(total)} a month',
      if (flagged > 0)
        'Flagged $flagged for a price rise, a trial ending or no use lately',
    ],
    filters: [
      const AnswerFilter('All', null),
      const AnswerFilter('Due this week', 7),
      if (flagged > 0) const AnswerFilter.flagged('To look at'),
    ],
    followUps: const ['What is due this week?', 'What did I spend this month?'],
    totalLabel: 'Per month',
    rowNoun: 'subscription',
    confidence: 'Found in your payments, so check anything flagged',
  );
}

// ---- spending ---------------------------------------------------------------

/// Spend by category for the budget month: biggest first, budget in the
/// detail. More than [maxRows] categories fold into one "more" row so the
/// total stays the whole month's.
AnswerCard? spendByCategoryCard(
  List<BudgetLine> lines,
  DateTime now, {
  DateTime? from,
  double? planned,
  int? daysLeft,
  int maxRows = 6,
}) {
  final spent = [
    for (final l in lines)
      if (l.spent > 0) l,
  ]..sort((a, b) => b.spent.compareTo(a.spent));
  if (spent.isEmpty) return null;
  final shown = spent.take(maxRows).toList();
  final rest = spent.skip(maxRows).toList();
  final total = spent.fold<int>(0, (a, l) => a + _minor(l.spent));
  final over = spent.where((l) => l.planned > 0 && l.spent > l.planned).length;
  final plannedMinor = planned == null ? 0 : _minor(planned);
  final today = _day(now);
  return AnswerCard(
    currency: askCurrency,
    kind: AnswerKind.spend,
    eyebrow: from == null
        ? 'SPENT · THIS MONTH'
        : 'SPENT · ${dateRange(from, today).toUpperCase()}',
    headline: 'Most went to ${shown.first.category.label}',
    lead: leadOf(
      'You spent **${askMinor(total)}** this month. Most went to '
      '**${shown.first.category.label}**.'
      '${over > 0 ? ' **${_plural(over, 'category')}** over budget.' : ''}',
    ),
    heroContext: plannedMinor > 0
        ? '${askMinor(total)} of ${askMinor(plannedMinor)} planned'
              '${daysLeft == null ? '' : ' · ${_plural(daysLeft, 'day')} left'}'
        : null,
    listTitle: 'By category',
    rows: [
      for (final l in shown)
        AnswerRow(
          name: l.category.label,
          amountMinor: _minor(l.spent),
          kind: AnswerRowKind.other,
          categoryId: l.category.id,
          flagged: l.planned > 0 && l.spent > l.planned,
          detail: l.planned <= 0
              ? 'no budget set'
              : l.spent > l.planned
              ? 'over its ${askMinor(_minor(l.planned))} budget'
              : 'of ${askMinor(_minor(l.planned))} budget',
        ),
      if (rest.isNotEmpty)
        AnswerRow(
          name: rest.length == 1
              ? '1 more category'
              : '${rest.length} more categories',
          amountMinor: rest.fold<int>(0, (a, l) => a + _minor(l.spent)),
          kind: AnswerRowKind.more,
          flagged: rest.any((l) => l.planned > 0 && l.spent > l.planned),
          detail: rest.map((l) => l.category.label).join(', '),
        ),
    ],
    provenance: 'From your payments and budgets',
    from: from,
    to: from == null ? null : today,
    asOf: now,
    workings: [
      'Read this month’s budget: ${_plural(lines.length, 'category')}',
      'Kept the ${_plural(spent.length, 'category')} with spending',
      'Added them up: ${askMinor(total)}',
      if (over > 0) 'Compared each with its budget: $over over',
    ],
    filters: over > 0
        ? const [AnswerFilter('All', null), AnswerFilter.flagged('Over budget')]
        : const [],
    followUps: const [
      'Compare this month to last month',
      'How much can I spend today?',
    ],
    totalLabel: 'Total',
    rowNoun: 'category',
  );
}

/// Payments for a period, a shop or a category: date / logo / name /
/// amount rows, newest first. Past [maxRows] the rest fold into one
/// "N more payments" row, so the total is every payment's.
///
/// [what] names the subject for the lead ("at **Carrefour**", "on
/// **Groceries**"); null means all spending. [periodLabel] is "this month",
/// "in the last 7 days" and the like.
AnswerCard? paymentsCard(
  List<Transaction> txs,
  DateTime now, {
  required DateTime from,
  DateTime? to,
  required String periodLabel,
  String? what,
  String? budgetNote,
  bool recent = false,
  int maxRows = 6,
}) {
  if (txs.isEmpty) return null;
  final sorted = [...txs]..sort((a, b) => b.date.compareTo(a.date));
  final shown = sorted.take(maxRows).toList();
  final rest = sorted.skip(maxRows).toList();
  final total = sorted.fold<int>(0, (a, t) => a + _minor(t.spendAmount));
  final end = to ?? _day(now);
  final n = _plural(sorted.length, 'payment');
  return AnswerCard(
    currency: askCurrency,
    kind: AnswerKind.payments,
    eyebrow: recent
        ? 'LATEST PAYMENTS'
        : 'SPENT · ${dateRange(from, end).toUpperCase()}',
    headline: recent ? 'Your last $n' : '$n $periodLabel',
    lead: recent
        ? leadOf(
            'Your last **$n**, newest first. The latest was '
            '**${sorted.first.merchant}** on **${shortDate(sorted.first.date)}**.',
          )
        : leadOf(
            'You spent **${askMinor(total)}**'
            '${what == null ? '' : ' $what'} $periodLabel, '
            '${sorted.length == 1 ? 'in' : 'over'} **$n**.',
          ),
    heroContext: budgetNote,
    showHero: !recent,
    listTitle: recent ? null : 'Payments',
    rows: [
      for (final t in shown)
        AnswerRow(
          name: t.merchant,
          amountMinor: _minor(t.spendAmount),
          date: t.date,
          categoryId: t.category.id,
          detail: t.category.label,
        ),
      if (rest.isNotEmpty)
        AnswerRow(
          name: '${rest.length} more payment${rest.length == 1 ? '' : 's'}',
          amountMinor: rest.fold<int>(0, (a, t) => a + _minor(t.spendAmount)),
          kind: AnswerRowKind.more,
          detail: dateRange(_day(rest.last.date), _day(rest.first.date)),
        ),
    ],
    provenance: 'From your payments',
    from: recent ? _day(sorted.last.date) : from,
    to: recent ? _day(sorted.first.date) : end,
    asOf: now,
    workings: [
      recent
          ? 'Read your payments, newest first'
          : 'Read your payments ${dateRange(from, end)}',
      'Left out income, your own transfers, card holds and anything you '
          'excluded',
      if (what != null) 'Kept the ${_plural(sorted.length, 'payment')} $what',
      if (!recent) 'Added them up: ${askMinor(total)}',
    ],
    filters: !recent && now.difference(from).inDays > 7
        ? const [AnswerFilter('All', null), AnswerFilter.past('Last 7 days', 7)]
        : const [],
    followUps: [
      if (what != null) 'What did I spend this month?',
      'Where is my money going?',
      'Compare this month to last month',
    ].take(2).toList(),
    showTotal: !recent,
  );
}

/// One payment, found by shop: the latest as the hero, the ones before it
/// listed.
AnswerCard? transactionCard(List<Transaction> atShop, DateTime now) {
  if (atShop.isEmpty) return null;
  final sorted = [...atShop]..sort((a, b) => b.date.compareTo(a.date));
  final last = sorted.first;
  final shown = sorted.take(5).toList();
  final shop = last.merchant;
  return AnswerCard(
    currency: askCurrency,
    kind: AnswerKind.transaction,
    eyebrow: 'LAST PAYMENT · ${shortDate(last.date).toUpperCase()}',
    headline: 'Last paid ${shortDate(last.date)}',
    lead: leadOf(
      'Your last payment at **$shop** was **${askMinor(_minor(last.spendAmount))}** '
      'on **${shortDate(last.date)}**.'
      '${sorted.length > 1 ? ' You paid there **${_plural(sorted.length, 'time')}** in the last year.' : ''}',
    ),
    heroAmountMinor: _minor(last.spendAmount),
    heroContext: last.accountLabel.trim().isEmpty
        ? last.category.label
        : '${last.category.label} · ${last.accountLabel}',
    listTitle: sorted.length > 1 ? 'Recent at $shop' : null,
    rows: [
      if (sorted.length > 1)
        for (final t in shown)
          AnswerRow(
            name: t.merchant,
            amountMinor: _minor(t.spendAmount),
            date: t.date,
            categoryId: t.category.id,
          ),
    ],
    provenance: 'From your payments',
    from: _day(shown.last.date),
    to: _day(last.date),
    asOf: now,
    workings: [
      'Searched a year of your payments for “$shop”',
      'Found ${_plural(sorted.length, 'payment')} there',
      'Took the newest: ${shortDate(last.date)}',
    ],
    followUps: [
      'How much did I spend at $shop this month?',
      'What did I spend this month?',
    ],
    showTotal: false,
  );
}

/// This month against last month to the same day, as three bars.
AnswerCard monthCompareCard({
  required double thisMonth,
  required double lastToSameDay,
  required double lastWhole,
  required DateTime start,
  required DateTime today,
  required DateTime lastStart,
  required DateTime lastSameDay,
  required DateTime lastEnd,
  required DateTime now,
}) {
  final a = _minor(thisMonth);
  final b = _minor(lastToSameDay);
  final whole = _minor(lastWhole);
  final diff = a - b;
  final same = b > 0 && diff.abs() < b * 0.05;
  final String head;
  if (b <= 0) {
    head = 'Nothing was spent by this day last month.';
  } else if (same) {
    head = '**About the same** as by this day last month.';
  } else {
    head =
        '**${askMinor(diff.abs())} ${diff > 0 ? 'more' : 'less'}** than by '
        'this day last month.';
  }
  return AnswerCard(
    currency: askCurrency,
    kind: AnswerKind.compare,
    eyebrow: 'SPENT · ${dateRange(start, today).toUpperCase()}',
    headline: 'This month against last',
    lead: leadOf(head),
    heroAmountMinor: a,
    heroContext: 'Last month came to ${askMinor(whole)} in all',
    listTitle: 'Month against month',
    rows: const [],
    facts: [
      AnswerFact(
        'This month, ${dateRange(start, today)}',
        amountMinor: a,
        strong: true,
        bar: true,
      ),
      AnswerFact(
        'Last month, ${dateRange(lastStart, lastSameDay)}',
        amountMinor: b,
        bar: true,
      ),
      AnswerFact(
        'All of last month, ${dateRange(lastStart, lastEnd)}',
        amountMinor: whole,
        bar: true,
      ),
    ],
    provenance: 'From your payments',
    from: lastStart,
    to: today,
    asOf: now,
    workings: [
      'Added up your payments ${dateRange(start, today)}: ${askMinor(a)}',
      'Added up ${dateRange(lastStart, lastSameDay)}, the same days last '
          'month: ${askMinor(b)}',
      'Added up all of last month: ${askMinor(whole)}',
      'Compared to the same day, so a month just started is not called low',
    ],
    followUps: const [
      'Where is my money going?',
      'How much can I spend today?',
    ],
    showTotal: false,
  );
}

// ---- afford / free to spend -------------------------------------------------

/// "Can I afford AED 800?": a verdict and the numbers behind it.
/// [card] is the card to pay with, when the ask named a shop or a kind of
/// spend and one earns something there.
AnswerCard affordCard({
  required double amount,
  required SafeToSpend s,
  required DateTime now,
  String? where,
  BestCardPick? card,
  double? cardBack,
  String? goalLine,
}) {
  final ask = _minor(amount);
  final today = _minor(s.today < 0 ? 0 : s.today);
  final free = _minor(s.available < 0 ? 0 : s.available);
  final until = s.nextPayday == null ? 'month end' : 'payday';
  final AnswerVerdict v;
  final String head;
  if (s.today > 0 && ask <= _minor(s.today)) {
    v = AnswerVerdict.yes;
    head = 'It fits in today’s **${askMinor(today)}**.';
  } else if (s.available > 0 && ask <= _minor(s.available)) {
    v = AnswerVerdict.almost;
    head =
        'It is more than today’s **${askMinor(today)}**, but '
        'fits in the **${askMinor(free)}** free until $until.';
  } else {
    v = AnswerVerdict.notYet;
    head =
        'It is more than the **${askMinor(free)}** free until '
        '$until, after bills and card dues.';
  }
  final after = free - ask;
  final endDay = s.nextPayday ?? _day(now).add(Duration(days: s.daysLeft));
  return AnswerCard(
    currency: askCurrency,
    kind: AnswerKind.afford,
    eyebrow: where == null
        ? 'YOU ASKED ABOUT'
        : 'YOU ASKED ABOUT · $where'.toUpperCase(),
    headline: switch (v) {
      AnswerVerdict.yes => 'Yes',
      AnswerVerdict.almost => 'Almost',
      AnswerVerdict.notYet => 'Not yet',
    },
    lead: leadOf(head),
    verdict: v,
    heroAmountMinor: ask,
    heroContext: goalLine,
    listTitle: 'The numbers behind it',
    rows: [
      if (card != null)
        AnswerRow(
          name: card.name,
          amountMinor: cardBack == null ? 0 : _minor(cardBack),
          kind: AnswerRowKind.bank,
          issuer: card.name,
          detail: 'Pay with this card',
          trailingLabel: cardBack == null
              ? '${card.ratePct.toStringAsFixed(1)}% back'
              : 'about ${askMinor(_minor(cardBack), currency: 'AED')} back',
        ),
    ],
    facts: [
      AnswerFact('Free today', amountMinor: today),
      AnswerFact(
        'Free until $until · ${_plural(s.daysLeft, 'day')}',
        amountMinor: free,
      ),
      if (s.bills > 0)
        AnswerFact('Bills before $until', amountMinor: _minor(s.bills)),
      if (s.cardDues > 0)
        AnswerFact('Card dues before $until', amountMinor: _minor(s.cardDues)),
      if (s.goals > 0)
        AnswerFact('Set aside for goals', amountMinor: _minor(s.goals)),
      AnswerFact(
        after >= 0 ? 'Left until $until after it' : 'Short by',
        amountMinor: after.abs(),
        strong: true,
      ),
    ],
    provenance: 'From your budget, bills and card dues',
    from: _day(now),
    to: endDay,
    asOf: now,
    workings: [
      'Read what is free today: ${askMinor(today)}',
      'Read what is free until $until, after bills, card dues and goals: '
          '${askMinor(free)}',
      'Compared it with ${askMinor(ask)}',
      if (card != null) 'Compared your cards for this spend',
    ],
    followUps: const ['When is payday?', 'What is due this week?'],
    showTotal: false,
  );
}

/// "How much can I spend today?": today's figure and what makes it.
AnswerCard? safeToSpendCard(SafeToSpend s, DateTime now) {
  if (s.available <= 0 || s.today <= 0) return null;
  final until = s.nextPayday == null ? 'month end' : 'payday';
  final today = _minor(s.today);
  final free = _minor(s.available);
  final endDay = s.nextPayday ?? _day(now).add(Duration(days: s.daysLeft));
  return AnswerCard(
    currency: askCurrency,
    kind: AnswerKind.safeToSpend,
    eyebrow: 'FREE TODAY · ${shortDate(now).toUpperCase()}',
    headline: 'About ${askMinor(today)} today',
    lead: leadOf(
      'You can spend about **${askMinor(today)}** today. '
      '**${askMinor(free)}** is free until $until, '
      '**${_plural(s.daysLeft, 'day')}** away.',
    ),
    heroAmountMinor: today,
    heroContext: 'After bills, card dues and goals',
    listTitle: 'How it adds up',
    rows: const [],
    facts: [
      AnswerFact('Free until $until', amountMinor: free, strong: true),
      if (s.bills > 0)
        AnswerFact('Bills before $until', amountMinor: _minor(s.bills)),
      if (s.cardDues > 0)
        AnswerFact('Card dues before $until', amountMinor: _minor(s.cardDues)),
      if (s.goals > 0)
        AnswerFact('Set aside for goals', amountMinor: _minor(s.goals)),
      AnswerFact('Days to share it over', text: '${s.daysLeft}'),
    ],
    provenance: 'From your budget, bills and card dues',
    from: _day(now),
    to: endDay,
    asOf: now,
    workings: [
      'Read what your budget and cash have left',
      'Took off bills, card dues and goals before $until',
      'Shared ${askMinor(free)} over ${_plural(s.daysLeft, 'day')}',
    ],
    followUps: const ['What is due this week?', 'When is payday?'],
    showTotal: false,
  );
}

// ---- cards ------------------------------------------------------------------

/// "What do I owe on my cards?": each card's balance, due date and use of
/// its limit, soonest due first. The hero is the total owed.
AnswerCard? balancesCard(List<CreditCard> cards, DateTime now) {
  if (cards.isEmpty) return null;
  final sorted = [...cards]
    ..sort((a, b) {
      if (a.hasDueDate != b.hasDueDate) return a.hasDueDate ? -1 : 1;
      return a.dueDate.compareTo(b.dueDate);
    });
  final total = cards.fold<int>(0, (a, c) => a + _minor(c.balance));
  final today = _day(now);
  // Bills not in yet: what is on those cards is spending, not a bill, so
  // nothing says "you owe" for them (#727).
  final waiting = cards.where((c) => !c.billKnown).length;
  final waitingText = '${_plural(waiting, 'bill')} not in yet';
  final next = sorted
      .where(
        (c) =>
            c.hasDueDate &&
            (c.balance > 0 || !c.billKnown) &&
            !_day(c.dueDate).isBefore(today),
      )
      .firstOrNull;
  return AnswerCard(
    kind: AnswerKind.balances,
    eyebrow:
        '${waiting == 0 ? 'YOU OWE' : 'YOUR CARDS'} · ${_plural(cards.length, 'card').toUpperCase()}',
    headline: waiting == 0
        ? 'You owe ${aedMinor(total)}'
        : waitingText[0].toUpperCase() + waitingText.substring(1),
    lead: leadOf(
      '${waiting == 0 ? 'You owe **${aedMinor(total)}** across **${_plural(cards.length, 'card')}**.' : '**$waitingText**, so the amount due is not known.${total > 0 ? ' **${aedMinor(total)}** on your cards so far.' : ''}'}'
      '${next == null ? '' : ' Next due: **${next.name}** on **${shortDate(next.dueDate)}**.'}',
    ),
    listTitle: 'Your cards',
    rows: [
      for (final c in sorted)
        AnswerRow(
          name: '${c.name} ••${c.last4}',
          amountMinor: _minor(c.balance),
          date: c.hasDueDate ? c.dueDate : null,
          kind: AnswerRowKind.bank,
          issuer: c.issuer,
          detail: [
            if (!c.billKnown) 'bill not in yet',
            if (c.hasDueDate) 'due ${shortDate(c.dueDate)}',
            if (c.limit > 0) '${(c.balance / c.limit * 100).round()}% of limit',
          ].join(' · '),
        ),
    ],
    provenance: 'From your cards',
    asOf: now,
    workings: [
      'Read ${_plural(cards.length, 'card')} you added',
      'Added up their balances: ${aedMinor(total)}',
      'Sorted by due date',
    ],
    filters: const [
      AnswerFilter('All', null),
      AnswerFilter('Due this week', 7),
    ],
    followUps: const [
      'What is my credit utilisation?',
      "What's due in the next 14 days?",
    ],
    totalLabel: waiting == 0 ? 'Owed' : 'So far',
    rowNoun: 'card',
  );
}

/// Cashback earned this month per card, bank logo rows, biggest first.
/// Cards that earned nothing are left out, same as the plain answer.
AnswerCard? cashbackCard(List<CardStanding> standings, DateTime now) {
  final earning = [
    for (final s in standings)
      if (s.rewards >= 0.5) s,
  ]..sort((a, b) => b.rewards.compareTo(a.rewards));
  if (earning.isEmpty) return null;
  final total = earning.fold<int>(0, (a, s) => a + _minor(s.rewards));
  return AnswerCard(
    kind: AnswerKind.cashback,
    eyebrow: 'CASHBACK · THIS MONTH',
    headline: earning.length == 1
        ? 'All on ${earning.first.card.name}'
        : 'Across ${earning.length} cards',
    lead: leadOf(
      'About **${aedMinor(total)}** back this month'
      '${earning.length == 1 ? ', all on **${earning.first.card.name}**.' : ', most on **${earning.first.card.name}**.'}',
    ),
    listTitle: 'By card',
    rows: [
      for (final s in earning)
        AnswerRow(
          name: '${s.card.name} ••${s.card.last4}',
          amountMinor: _minor(s.rewards),
          kind: AnswerRowKind.bank,
          issuer: s.card.issuer,
          detail:
              'on ${aedMinor(_minor(s.spend))} spent · ${_plural(s.count, 'payment')}',
        ),
    ],
    provenance: 'From your card rates + payments',
    asOf: now,
    workings: [
      'Read ${_plural(standings.length, 'card')} and this month’s payments',
      'Applied each card’s rates and monthly caps',
      'Kept the ${_plural(earning.length, 'card')} that earned something',
    ],
    followUps: const [
      'Which card should I use for groceries?',
      'What is due this week?',
    ],
    totalLabel: 'Earned',
    rowNoun: 'card',
    confidence: 'Estimate from your card rates and caps',
  );
}

/// Best-card picks: bank rows ranked, amount = estimated back per AED 100
/// so rows compare like for like; rate in the detail.
AnswerCard? bestCardCard(
  List<BestCardPick> picks,
  String categoryLabel,
  DateTime now,
) {
  final ranked =
      [
        for (final p in picks)
          if (p.ratePct > 0) p,
      ]..sort((a, b) {
        // A card short of its minimum spend earns nothing, so it goes last.
        if (a.earnsNow != b.earnsNow) return a.earnsNow ? -1 : 1;
        return b.ratePct.compareTo(a.ratePct);
      });
  if (ranked.isEmpty) return null;
  final top = ranked.first;
  return AnswerCard(
    kind: AnswerKind.bestCard,
    eyebrow: 'BACK PER AED 100 · ${categoryLabel.toUpperCase()}',
    headline: 'Use ${top.name}',
    lead: leadOf(
      'Use **${top.name}** for ${categoryLabel.toLowerCase()}: about '
      '**${top.ratePct.toStringAsFixed(1)}% back**'
      '${top.earnsNow ? '' : ', but it ${top.minNote}'}.'
      '${ranked.length > 1 ? ' Next best: **${ranked[1].name}**.' : ''}',
    ),
    heroContext: top.hitsCap ? 'It is near its monthly cap' : null,
    listTitle: 'Your cards, best first',
    rows: [
      for (final p in ranked.take(4))
        AnswerRow(
          name: p.name,
          // Estimated back per AED 100 at this rate.
          amountMinor: (p.ratePct * 100).round(),
          kind: AnswerRowKind.bank,
          issuer: p.name,
          detail:
              '${p.ratePct.toStringAsFixed(1)}% back'
              '${p.hitsCap ? ' · near its monthly cap' : ''}'
              '${p.earnsNow ? '' : ' · ${p.minNote}'}'
              '${p.verified ? ' · rate verified' : ''}',
        ),
    ],
    provenance: 'From your cards and their rates',
    asOf: now,
    workings: [
      'Read ${_plural(picks.length, 'card')} and their $categoryLabel rates',
      'Checked how much of each monthly cap is left',
      'Ranked them by back per AED 100',
    ],
    followUps: const ['What is my cashback so far?', 'What is due this week?'],
    totalLabel: 'Back per AED 100, best',
    rowNoun: 'card',
    sumRows: false,
    confidence: top.verified
        ? 'Rates verified against the card terms'
        : 'Estimate from saved card rates; caps can change it',
  );
}

/// Benefits: bank rows, soonest expiry first, the trailing label carries
/// the point ("3 left", "expires in 5d", "4 per year") instead of a
/// made-up AED figure. Null when empty (the plain sentence is clearer).
/// [BenefitKind.other] means "all benefits".
AnswerCard? benefitsCard(
  List<BenefitItem> items, {
  BenefitKind? kind,
  bool expiringOnly = false,
  required DateTime now,
}) {
  final all = kind == null || kind == BenefitKind.other;
  final live =
      [
        for (final b in items)
          if ((all || b.kind == kind) &&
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
        return a.cardLabel.compareTo(b.cardLabel);
      });
  if (live.isEmpty) return null;
  final shown = live.take(6).toList();
  final soon = live.first.daysLeft(now);
  final atRisk = live
      .where(
        (b) => b.daysLeft(now) != null && b.daysLeft(now)! <= expiringSoonDays,
      )
      .fold<int>(0, (a, b) => a + (b.valueMinor ?? 0));
  String trailing(BenefitItem b) {
    final days = b.daysLeft(now);
    if (days != null && days <= expiringSoonDays) {
      return days == 0
          ? 'expires today'
          : days == 1
          ? 'expires tomorrow'
          : 'expires in ${days}d';
    }
    final left = b.countLeft;
    if (left != null) return '$left left';
    if (b.countTotal != null) {
      return '${b.countTotal} per ${b.countPeriod ?? 'period'}';
    }
    final capLeft = b.capLeftMinor;
    if (capLeft != null) return '${aedMinor(capLeft)} cap left';
    final spendLeft = b.spendLeftMinor;
    if (spendLeft != null && spendLeft > 0 && b.kind != BenefitKind.cashback) {
      return '${aedMinor(spendLeft)} to unlock';
    }
    if (b.valueMinor != null && b.valueMinor! > 0) {
      return aedMinor(b.valueMinor!);
    }
    return 'ready';
  }

  final noun = all ? 'benefit' : benefitKindTitle(kind).toLowerCase();
  final soonWords = soon == null
      ? ''
      : soon == 0
      ? 'expires today'
      : soon == 1
      ? 'expires tomorrow'
      : 'expires in $soon days';
  final headline = soon != null && soon <= 7
      ? 'Use it or lose it: ${live.first.title} $soonWords'
            '${atRisk > 0 ? ' · at least AED ${(atRisk / 100).round()} at risk' : ''}'
      : '${live.length} $noun${live.length == 1 ? '' : 's'} on your cards'
            '${live.length > shown.length ? ' · showing ${shown.length}' : ''}';
  return AnswerCard(
    kind: AnswerKind.benefits,
    eyebrow: expiringOnly
        ? 'BENEFITS · EXPIRING IN $expiringSoonDays DAYS'
        : all
        ? 'BENEFITS · YOUR CARDS'
        : 'BENEFITS · ${benefitKindTitle(kind).toUpperCase()}',
    headline: headline,
    lead: soon != null && soon <= 7
        ? leadOf(
            'Use it or lose it: **${live.first.title}** **$soonWords**.'
            '${atRisk > 0 ? ' At least **${aedMinor(atRisk - atRisk % 100)}** at risk.' : ''}',
          )
        : leadOf(
            '**${live.length} $noun${live.length == 1 ? '' : 's'}** on your cards'
            '${soon != null && soon <= expiringSoonDays ? ', the first $soonWords' : ''}.',
          ),
    listTitle: live.length > shown.length
        ? 'Soonest first · ${shown.length} of ${live.length}'
        : 'Soonest first',
    rows: [
      for (final b in shown)
        AnswerRow(
          name: b.title,
          amountMinor: b.valueMinor ?? 0,
          date: b.expiresOn,
          kind: AnswerRowKind.bank,
          issuer: b.cardLabel,
          detail: [
            b.cardLabel,
            if (b.countLeft != null)
              '${b.countLeft} of ${b.countTotal} left'
            else if (b.countTotal != null)
              '${b.countTotal} per ${b.countPeriod ?? 'period'}, '
                  'used not tracked yet'
            else if (b.detail.isNotEmpty)
              b.detail,
            if (b.isStale(now)) 'check with your bank',
          ].join(' · '),
          trailingLabel: trailing(b),
          trailingUrgent: b.daysLeft(now) != null && b.daysLeft(now)! <= 7,
        ),
    ],
    provenance: 'From your Benefits wallet',
    asOf: now,
    workings: [
      'Read ${_plural(items.length, 'benefit')} in your Benefits wallet',
      'Left out expired and used-up ones',
      'Sorted by expiry, soonest first',
    ],
    filters: const [
      AnswerFilter('All', null),
      AnswerFilter('Expiring in 30 days', expiringSoonDays),
    ],
    followUps: const [
      'Any vouchers expiring?',
      'Do I have any lounge visits left?',
    ],
    totalLabel: 'Benefits',
    rowNoun: 'benefit',
    showTotal: false,
    showHero: false,
    confidence: 'Catalog perks can change; stale ones say check your bank',
  );
}
