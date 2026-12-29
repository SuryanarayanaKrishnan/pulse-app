/// Everyday questions and actions answered by rules, before the model.
///
/// Like bank texts (rules first, the model only for the rest), Ask Pulse now
/// reads the common asks itself: what did I spend on X, how much can I
/// spend, how is my budget, open a screen, which card, my cards, my
/// subscriptions, net worth, recent payments, add a payment, move a payment,
/// set a budget, add a category, remember something. The answer is a plain
/// sentence built from the real numbers. Changes still go through the tools,
/// so they are only proposed and the person confirms.
///
/// Why: on a phone the downloaded model is the 0.5B one. It picks a tool but
/// rarely writes the final answer, so almost every real question ended with
/// "I could not finish that" (tester report 2026-12-07, fifth try).
library;

export 'answer_builders.dart';

import '../utils/plural.dart';
import '../source/payment_source.dart' show cardLabelOf;
import '../../data/card_ranking.dart' show CardStanding, cardStandings;
import '../../data/models.dart';
import '../../data/safe_reason.dart';
import '../../data/splits_util.dart' show PersonBalance, peopleSummary;
import '../engine/benefits_wallet.dart';
import '../engine/card_choice.dart';
import '../engine/dates.dart';
import '../engine/voice_entry.dart';
import 'answer_builders.dart';
import 'ask_currency.dart';
import 'assistant_mail.dart';
import 'assistant_mail_answers.dart';
import 'assistant_catalog.dart';
import 'assistant_services.dart';
import 'assistant_tools.dart';
import 'assistant_wealth.dart';

/// A step to show while working, like "Looking at your payments".
typedef AssistantStep = void Function(String step);

/// No balance and no budget: say what is missing, never "AED 0" (#728).
const _notKnownYet = AssistantTurn(
  'I cannot work that out yet: there is no bank balance or budget to go on. '
  'Add your salary on Home, or build a budget, and I can.',
  [],
);

/// A total in the home currency of this answer (#584): "AED 1,234" or
/// "₹1,23,456".
String _money(double v) => askMoney(v);

/// A card figure (balance, limit, cashback): cards bill in AED, whatever the
/// home currency.
String _cardMoney(double v) => askMoney(v, currency: 'AED');

/// One payment in its own currency (#584): what was charged. A payment in
/// the home currency reads exactly as a total does.
String _paymentMoney(Transaction t) {
  final paid = askPaid(t);
  if (paid.currency == askCurrency) return _money(t.spendAmount);
  return askMoney(
    t.refund ? -paid.amount : paid.amount,
    currency: paid.currency,
  );
}

/// [v] in the home currency as AED, for the card engines; null when there
/// is no rate. [v] itself for AED.
double? _toAed(double v, AssistantEnv env) {
  if (env.home.code == 'AED') return v;
  final m = env.money?.book.fxTo(env.home.code, 'AED');
  return m == null ? null : v * m;
}

/// An AED card figure in the home currency, for totals that mix it with
/// home-currency rows. [v] itself for AED, and when there is no rate (the
/// figure is then still counted rather than dropped).
double _fromAed(double v, AssistantEnv env) {
  final m = env.money?.minorFrom((v * 100).round(), 'AED');
  return m == null ? v : m / 100;
}

/// Budgets are kept in the home currency. A budget said in another one is
/// not set as the same number: say so and change nothing (#584).
AssistantTurn? _otherBudgetCurrency(String userText, AssistantEnv env) {
  final named = askNamedCurrency(userText);
  final home = env.home.code;
  if (named == null || named == home) return null;
  return AssistantTurn(
    'Budgets are kept in $home, your home currency, so I have not set it. '
    'Say the amount in $home, like "set groceries budget to '
    '${home == 'INR' ? '₹20,000' : 'AED 1,500'}".',
    const [],
  );
}

/// Currencies a payment said in Ask Pulse is kept in as said (#633): the two
/// a typed payment can switch between.
const _keptCurrencies = {'AED', 'INR'};

/// A split's whole bill in a note: "AED 120.00" as always for dirhams,
/// "₹1,200.00" for rupees.
String _splitTotal(double v, String ccy) =>
    ccy == 'AED' ? 'AED ${v.toStringAsFixed(2)}' : askProposalAmount(v, ccy);

/// The amount in "800 at IKEA", "aed 1.2k", "1,500 dirhams", "₹2 lakh";
/// null if none.
double? _askedAmount(String text) {
  final m = RegExp(r'(\d+(?:\.\d+)?)\s*(k\b|lakhs?\b|lacs?\b|crores?\b|cr\b)?')
      .firstMatch(_norm(text));
  if (m == null) return null;
  return askPhraseAmount(
    m.group(2) == null ? m.group(1)! : '${m.group(1)} ${m.group(2)}',
  );
}

String _norm(String s) => s
    .toLowerCase()
    .replaceAllMapped(RegExp(r'(\d),(\d)'), (m) => '${m[1]}${m[2]}')
    .replaceAll(RegExp(r"[^a-z0-9.&' ]"), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Words people use for a category, matched against its label.
const _categoryWords = <String, List<String>>{
  'food': ['dining', 'eating', 'restaurant', 'groceries', 'food'],
  'eating': ['dining', 'eating', 'restaurant'],
  'restaurants': ['dining', 'eating', 'restaurant'],
  'delivery': ['dining', 'delivery'],
  'coffee': ['coffee', 'cafe', 'dining', 'eating'],
  'grocery': ['groceries', 'grocery', 'supermarket'],
  'groceries': ['groceries', 'grocery', 'supermarket'],
  'supermarket': ['groceries', 'supermarket'],
  'petrol': ['fuel', 'petrol', 'transport'],
  'fuel': ['fuel', 'petrol', 'transport'],
  'taxi': ['transport', 'taxi', 'ride'],
  'uber': ['transport', 'taxi', 'ride'],
  'careem': ['transport', 'taxi', 'ride'],
  'transport': ['transport'],
  'shopping': ['shopping'],
  'clothes': ['shopping', 'clothes'],
  'bills': ['bills', 'utilities'],
  'utilities': ['utilities', 'bills'],
  'rent': ['rent', 'housing'],
  'fun': ['entertainment', 'fun'],
  'movies': ['entertainment'],
  'entertainment': ['entertainment'],
  'health': ['health', 'medical', 'pharmacy'],
  'travel': ['travel'],
};

/// The categories [phrase] names, best first. Empty when none.
List<SpendCategory> matchCategories(String phrase, List<SpendCategory> all) {
  final p = _norm(phrase);
  if (p.isEmpty) return const [];
  final exact = all.where((c) => _norm(c.label) == p).toList();
  if (exact.isNotEmpty) return exact;
  final words = p.split(' ');
  final hints = <String>{
    for (final w in words) ...?_categoryWords[w],
    for (final w in words)
      if (w.length >= 3) w,
  };
  final scored = <(int, SpendCategory)>[];
  for (final c in all) {
    final label = _norm(c.label);
    var s = 0;
    for (final h in hints) {
      if (label.contains(h)) s += h.length;
    }
    if (s > 0) scored.add((s, c));
  }
  scored.sort((a, b) => b.$1 - a.$1);
  return [for (final x in scored) x.$2];
}

/// Screen words people say, mapped to the assistant's screen names.
const _screenWords = <String, String>{
  'home': 'home',
  'budget': 'budget',
  'budgets': 'budget',
  'categories': 'categories',
  'rules': 'rules',
  'activity': 'activity',
  'transactions': 'activity',
  'payments': 'activity',
  'review': 'review',
  'cards': 'cards',
  'card': 'cards',
  'best cards': 'best_cards',
  'which card': 'which_card',
  'splits': 'splits',
  'split': 'splits',
  'wealth': 'wealth',
  'assets': 'wealth',
  'net worth': 'wealth',
  'goals': 'goals',
  'subscriptions': 'subscriptions',
  'reports': 'reports',
  'report': 'reports',
  'statements': 'statements',
  'household': 'household',
  'family': 'family',
  'vault': 'vault',
  'connections': 'connections',
  'backup': 'backup',
  'privacy': 'privacy',
  'ai': 'ai',
  'plus': 'plus',
  'settings': 'settings',
};

/// The period a question is about: this pay cycle unless it says otherwise.
class _Period {
  const _Period(this.label, this.from, [this.to]);
  final String label;
  final DateTime from;

  /// Exclusive end, for a period that is over (last month); null for one
  /// that runs to now.
  final DateTime? to;

  bool contains(DateTime d) => to == null || d.isBefore(to!);
}

_Period _period(String t, DateTime now, BudgetOverview o) {
  final today = DateTime(now.year, now.month, now.day);
  if (RegExp(r'\btoday\b').hasMatch(t)) return _Period('today', today);
  if (RegExp(r'\byesterday\b').hasMatch(t)) {
    return _Period('since yesterday', today.subtract(const Duration(days: 1)));
  }
  if (RegExp(r'\b(this|last 7 days|past) week\b|\bthis week\b').hasMatch(t)) {
    return _Period(
      'in the last 7 days',
      today.subtract(const Duration(days: 6)),
    );
  }
  final into = (o.daysInMonth - o.daysLeft).clamp(0, 31);
  final start = today.subtract(Duration(days: into));
  if (RegExp(r'\b(last|previous) month\b').hasMatch(t)) {
    // The budget month before this one: same pay day, a month earlier.
    return _Period(
      'last month',
      DateTime(start.year, start.month - 1, start.day),
      start,
    );
  }
  return _Period('this month', start);
}

class _Q {
  _Q(this.env, this.step, this.now);
  final AssistantEnv env;
  final AssistantStep step;
  final DateTime now;

  Future<List<Transaction>> recent(DateTime from) async {
    final out = <Transaction>[];
    String? cursor;
    for (var i = 0; i < 10; i++) {
      final p = await env.repo.transactionsPage(cursor: cursor, limit: 100);
      var older = false;
      for (final t in p.items) {
        if (t.date.isBefore(from)) {
          older = true;
          continue;
        }
        out.add(t);
      }
      cursor = p.nextCursor;
      if (cursor == null || older) break;
    }
    return out;
  }

  MailBook? _mail;

  /// What the app keeps from mail (#502), read once per question.
  Future<MailBook> mail() async {
    final m = env.mail;
    if (m == null) return const MailBook.unknown();
    if (_mail != null) return _mail!;
    step('Checking your statements and email');
    try {
      return _mail = await m.read();
    } on Object {
      return _mail = const MailBook();
    }
  }

  bool spend(Transaction t) =>
      !t.isIncome && !t.excluded && !t.isOwnTransfer && !t.pendingHold;

  Future<AssistantTurn?> propose(String tool, Map<String, Object?> args) async {
    final spec = assistantTools.firstWhere((t) => t.name == tool);
    try {
      final r = await spec.run(Args(args), env);
      if (r is ChangeResult) {
        return AssistantTurn('Here is the change. Confirm to apply it.', [
          ProposedChange(tool, r.summary, r.apply),
        ]);
      }
      if (r is ReadResult) return AssistantTurn(r.text, const []);
    } on ToolError catch (e) {
      return AssistantTurn(
        'I could not do that: ${e.message}.',
        const [],
        useful: false,
      );
    }
    return null;
  }
}

/// Answers [userText] with rules, or returns null to let the model try.
/// Totals are written in the person's home currency ([AssistantEnv.home]).
Future<AssistantTurn?> quickAnswer(
  String userText,
  AssistantEnv env, {
  AssistantStep? onStep,
  DateTime? now,
}) => inAskCurrency(
  env.home.code,
  () => _quickAnswer(userText, env, onStep: onStep, now: now),
);

Future<AssistantTurn?> _quickAnswer(
  String userText,
  AssistantEnv env, {
  AssistantStep? onStep,
  DateTime? now,
}) async {
  final t = _norm(userText);
  if (t.isEmpty) return null;
  final q = _Q(env, onStep ?? (_) {}, now ?? DateTime.now());

  // ---- actions (proposed, confirmed by the person) -----------------------
  final remember = RegExp(r'^(please )?remember (that )?(.+)$').firstMatch(t);
  if (remember != null) {
    q.step('Getting that ready');
    return q.propose('remember', {
      'note': userText.trim().replaceFirst(
        RegExp(r'^(please )?remember (that )?', caseSensitive: false),
        '',
      ),
    });
  }

  final catAndBudget = RegExp(
    '^(add|create|make)( a| an)?( new)? (.+?) (category|column) (and|with) '
    '(set )?(its |a |the )?budget (of |to |at )?'
    '$askCurrencyWordPattern$askAmountPattern',
  ).firstMatch(t);
  final catBudget = catAndBudget == null
      ? null
      : askPhraseAmount(catAndBudget.group(10)!);
  if (catAndBudget != null && catBudget != null) {
    final wrong = _otherBudgetCurrency(userText, env);
    if (wrong != null) return wrong;
    final name = _title(catAndBudget.group(4)!);
    q.step('Getting that ready');
    final a = await q.propose('create_category', {'name': name});
    final b = await q.propose('set_budget', {
      'category': name,
      'monthly': catBudget,
    });
    final all = [...?a?.proposals, ...?b?.proposals];
    if (all.length == 2) {
      return AssistantTurn('Here are 2 changes. Confirm to apply them.', all);
    }
    return a ?? b;
  }

  final newCat =
      RegExp(r'^(add|create|make|new)( a| an)?( new)? (.+?) (category|column)$')
          .firstMatch(t) ??
      RegExp(
        r'^(add|create|make)( a| an)?( new)? (category|column) (called |named )?(.+)$',
      ).firstMatch(t);
  if (newCat != null) {
    final name = newCat.groupCount >= 6 && newCat.group(6) != null
        ? newCat.group(6)!
        : newCat.group(4)!;
    q.step('Getting that ready');
    return q.propose('create_category', {'name': _title(name)});
  }

  String? budgetName, budgetAmount;
  // "Set groceries budget to 1,500", "... to aed 1500", "... to rs. 20,000",
  // "... to ₹2 lakh", "... to 2 lakh rupees" (#584).
  final sb1 = RegExp(
    '^(set|make|change|put)( my| the)? (.+?) budget (to|at|=) '
    '$askCurrencyWordPattern$askAmountPattern',
  ).firstMatch(t);
  final sb2 = RegExp(
    '^(set )?(the |my )?budget (for )?(.+?) (to|at|=|is) '
    '$askCurrencyWordPattern$askAmountPattern',
  ).firstMatch(t);
  if (sb1 != null) {
    budgetName = sb1.group(3);
    budgetAmount = sb1.group(5);
  } else if (sb2 != null) {
    budgetName = sb2.group(4);
    budgetAmount = sb2.group(6);
  }
  final budgetValue = budgetAmount == null
      ? null
      : askPhraseAmount(budgetAmount);
  if (budgetName != null && budgetValue != null) {
    final wrong = _otherBudgetCurrency(userText, env);
    if (wrong != null) return wrong;
    final name = budgetName;
    q.step('Checking your categories');
    final cats = matchCategories(name, await env.repo.categories());
    // Unsure: let the model try (it can create the category in the same go).
    if (cats.isEmpty) return null;
    return q.propose('set_budget', {
      'category': cats.first.label,
      'monthly': budgetValue,
    });
  }

  final move = RegExp(
    r'^(move|put|change|recategori[sz]e)( my)?( the)?( last| latest)? (.+?)( payment| transaction| spend| one)? (to|into|under|as) (.+)$',
  ).firstMatch(t);
  if (move != null) {
    final what = move.group(5)!.trim();
    final target = move.group(8)!.trim();
    q.step('Looking at your payments');
    final cats = matchCategories(target, await env.repo.categories());
    if (cats.isEmpty) return null;
    final txs = await q.recent(q.now.subtract(const Duration(days: 120)));
    final hit =
        txs.where((x) => _norm(x.merchant).contains(_norm(what))).toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    if (hit.isEmpty) return null;
    return q.propose('move_transaction', {
      'transaction_id': hit.first.id,
      'category': cats.first.label,
    });
  }

  final add = RegExp(
    r'^(add|log|record|i spent|i paid|spent|paid|i bought|bought)\b',
  ).hasMatch(t);
  if (add &&
      !RegExp(r'\b(budget|category|column|rule|goal|group)\b').hasMatch(t) &&
      // "paid my card bill" is a bill payment, not a purchase on a card.
      !RegExp(r'\bcard (bill|payment|due)\b').hasMatch(t)) {
    // An offer is not a payment, however it is phrased.
    if (RegExp(r'\b(offer|win|won|pre[- ]?approved)\b').hasMatch(t)) {
      return const AssistantTurn(
        'That sounds like an offer, not a payment, so I have not added '
        'anything.',
        [],
        useful: false,
      );
    }
    q.step('Reading the amount and shop');
    final cats = await env.repo.categories();
    final cards = await env.repo.myCards().catchError((_) => <CreditCard>[]);
    final home = env.home.code;
    final d = parseVoiceEntry(
      // "₹2 lakh" reads as 200000 (#584).
      expandIndianUnits(
        userText.replaceFirst(
          RegExp(
            r'^\s*(add|log|record)\s+(a\s+)?(payment\s+(of\s+)?)?',
            caseSensitive: false,
          ),
          '',
        ),
      ),
      homeCurrency: home,
      knownCards: [
        for (final c in cards)
          VoiceCardOption(
            id: c.id,
            issuer: c.issuer,
            name: c.name,
            last4: c.last4,
          ),
      ],
    );
    final said = d.amount;
    if (said != null && said > 0 && !d.income) {
      // A payment said in AED or INR is kept in that currency (#633), like
      // one typed with the switch on Add a payment; the proposal shows what
      // it is in the home currency. Any other currency is never booked as
      // the same number in the home one: it is converted at today's rate,
      // and the proposal says so, so the person sees both figures before
      // confirming (#580, #584).
      var amount = said;
      String? converted;
      final ccy = d.currency.toUpperCase();
      final keep = ccy != home && _keptCurrencies.contains(ccy);
      if (ccy != home && !keep) {
        final m = env.money?.minorFrom((said * 100).round(), ccy);
        if (m == null || m <= 0) {
          return AssistantTurn(
            'I read ${askMoney(said, currency: ccy)}'
            '${d.merchant == null ? '' : ' at ${d.merchant}'}. I have no '
            'rate for $ccy on this phone, so I will not guess what that is '
            'in $home. Add it with Type it using the $home amount on your '
            'statement.',
            const [],
            useful: false,
          );
        }
        amount = m / 100;
        converted =
            'Paid ${askProposalAmount(said, ccy)}, about '
            '${askProposalAmount(amount, home)} at today\'s rate';
      }
      final byId = cats.where((c) => c.id == d.categoryId).firstOrNull;
      final cat =
          byId ??
          matchCategories(d.merchant ?? userText, cats).firstOrNull ??
          cats.where((c) => _norm(c.label) == 'other').firstOrNull ??
          cats.first;
      // Carry what was said: my share of a split (not the whole bill) and
      // the day it happened (not today), with the split kept in the note.
      // Card said but ambiguous: ask, never guess and never book as cash
      // silently. Not said: proposal summary shows no card, as before.
      if (d.cardCandidates.length > 1) {
        final names = [
          for (final c in cards)
            if (d.cardCandidates.contains(c.id)) cardLabelOf(c),
        ];
        return AssistantTurn(
          'Which card was that on — ${names.join(' or ')}? '
          'Say it again with the card and I will add it.',
          const [],
          useful: false,
        );
      }
      final card = cards.where((c) => c.id == d.cardId).firstOrNull;
      // My share, said in the same currency as the whole bill.
      final share = d.myShare == null
          ? amount
          : (said == 0 ? d.myShare! : d.myShare! * amount / said);
      final on = q.now.subtract(Duration(days: d.daysAgo));
      return q.propose('add_transaction', {
        'merchant': d.merchant ?? cat.label,
        'amount': share,
        'category': cat.label,
        if (d.daysAgo > 0)
          'date':
              '${on.year}-${on.month.toString().padLeft(2, '0')}-'
              '${on.day.toString().padLeft(2, '0')}',
        if (card != null) 'account_id': card.id,
        if (card != null) 'card_label': cardLabelOf(card),
        if (keep) 'currency': ccy,
        if (d.isSplit || d.note != null || converted != null)
          'note': [
            ?d.note,
            ?converted,
            if (d.isSplit)
              'Split with ${d.splitWith.join(', ')} '
                  '(total ${_splitTotal(amount, keep ? ccy : home)})',
          ].join(' · '),
      });
    }
  }

  // ---- navigation ----------------------------------------------------------
  final open = RegExp(
    r'^(open|show( me)?|go to|take me to|navigate to)( the| my)? (.+?)( screen| page| tab)?$',
  ).firstMatch(t);
  if (open != null) {
    final screen = _screenWords[open.group(4)!.trim()];
    if (screen != null) {
      env.navigate(screen);
      return AssistantTurn(
        'Opening ${_title(screen.replaceAll('_', ' '))}.',
        const [],
        useful: false,
      );
    }
  }

  // ---- questions -------------------------------------------------------------
  // Cars, deposits, bonds, PPF and insurance (#584): "when does my FD
  // mature?", "how much is my car worth?", "when is my health insurance
  // renewal?". Read only, from the same holdings the Wealth tab shows.
  final wealth = await wealthAsk(t, env, now: q.now, step: q.step);
  if (wealth != null) return wealth;

  // Mail-only asks (#502): "add my email", "what is on my statement",
  // "what did my emails show". Skipped without a mail reader.
  if (env.mail != null) {
    final m = await mailAsk(
      t,
      await q.mail(),
      recent: q.recent,
      step: q.step,
      now: q.now,
      money: env.money,
    );
    if (m != null) return m;
  }

  // "Can I afford 800 at IKEA?": yes, almost or not yet against today's
  // number and what is free until payday, and the card to pay with.
  final afford = RegExp(
    r'(can i (afford|spend|buy)|ok to spend|okay to spend|should i (buy|spend))\b(.*)$',
  ).firstMatch(t);
  final amount = afford == null ? null : _askedAmount(afford.group(4)!);
  if (afford != null && amount != null && amount > 0) {
    q.step('Checking your budget and bills');
    final s = await env.safeToSpend();
    if (!s.known) return _notKnownYet;
    final until = s.nextPayday == null ? 'month end' : 'payday';
    final days = '${s.daysLeft} ${s.daysLeft == 1 ? 'day' : 'days'} away';
    final String verdict;
    final fitsToday = s.today > 0 && amount <= s.today;
    if (fitsToday) {
      verdict = 'Yes. ${_money(amount)} fits in today\'s ${_money(s.today)}.';
    } else if (s.available > 0 && amount <= s.available) {
      final left = s.available - amount;
      final perDay = s.daysLeft <= 1 ? left : left / (s.daysLeft - 1);
      verdict =
          'Almost. ${_money(amount)} is more than today\'s '
          '${_money(s.today < 0 ? 0 : s.today)}, but it fits in the '
          '${_money(s.available)} free until $until, $days. After it you '
          'would have about ${_money(perDay)} a day.';
    } else {
      verdict =
          'Not yet. ${_money(amount)} is more than the '
          '${_money(s.available < 0 ? 0 : s.available)} free until $until, '
          '$days, after bills and card dues.';
    }
    // Which card, when the ask names a shop or a kind of spend.
    final where = RegExp(r'\b(at|on|from|in) (.+)$')
        .firstMatch(afford.group(4)!)
        ?.group(2)
        ?.trim();
    var card = '';
    BestCardPick? pick;
    double? pickBack;
    if (where != null && where.isNotEmpty) {
      final cats = await env.repo.categories();
      var cat = matchCategories(where, cats).firstOrNull;
      if (cat == null) {
        final txs = await q.recent(q.now.subtract(const Duration(days: 365)));
        cat = txs
            .where((x) => _norm(x.merchant).contains(_norm(where)))
            .map((x) => x.category)
            .firstOrNull;
      }
      // Cards earn on what they bill, in AED: a home-currency amount is
      // converted first (#584). Unchanged for AED.
      final cardAmount = _toAed(amount, env);
      if (cat != null &&
          cardAmount != null &&
          isCardPurchase(category: cat.id, merchant: where)) {
        final picks = await env.repo.bestCard(cat, cardAmount);
        final p = picks.firstOrNull;
        if (p != null && p.ratePct > 0 && p.earnsNow) {
          final back = p.estimate > 0
              ? p.estimate
              : cardAmount * p.ratePct / 100;
          card = ' Pay with ${p.name}: about ${_cardMoney(back)} back.';
          pick = p;
          pickBack = back;
        }
      }
    }
    // A spend that does not fit today is often paid for from savings: say
    // what that does to the first goal, so the choice is made knowingly.
    var goal = '';
    if (!fitsToday) {
      try {
        final g = (await env.services.savingGoals()).firstOrNull;
        if (g != null) goal = ' ${goalDelayLine(amount, g)}';
      } catch (_) {}
    }
    return AssistantTurn(
      '$verdict$card$goal',
      const [],
      card: affordCard(
        amount: amount,
        s: s,
        now: q.now,
        where: where == null || where.isEmpty ? null : _title(where),
        card: pick,
        cardBack: pickBack,
        goalLine: goal.isEmpty ? null : goal.trim(),
      ),
    );
  }

  // "How much is left in groceries?": that category's budget, not the
  // overall number.
  final leftIn = RegExp(
    r'\b(left|remaining) (in|for|on) (my |the )?(.+?)( budget)?( this month)?$',
  ).firstMatch(t);
  if (leftIn != null &&
      !RegExp(r'^(today|the month|this month|budget|my budget|it|payday)$')
          .hasMatch(leftIn.group(4)!)) {
    final cats = matchCategories(leftIn.group(4)!, await env.repo.categories());
    if (cats.isNotEmpty) {
      q.step('Checking your ${cats.first.label} budget');
      final o = await env.repo.budgetOverview();
      final line = o.lines
          .where((l) => l.category.id == cats.first.id)
          .firstOrNull;
      return AssistantTurn(
        categoryLeftAnswer(
          cats.first.label,
          planned: line?.planned ?? 0,
          spent: line?.spent ?? 0,
          daysLeft: o.daysLeft,
        ),
        const [],
      );
    }
  }

  // "What is due this week?": card payments and subscriptions, soonest first.
  if (RegExp(
        r"\b(what('?s| is| are)? (due|coming up|coming out)|bills? (coming|due)|upcoming (bills|payments|charges)|due (this|next) week|what bills|coming up this week)\b",
      ).hasMatch(t) &&
      !RegExp(r'\bcards?\b').hasMatch(t)) {
    final week = RegExp(r'\bweek\b').hasMatch(t);
    final days = week ? 7 : 14;
    q.step('Checking your cards');
    final cards = await env.repo.myCards();
    q.step('Checking your subscriptions');
    final subs = await env.services.subscriptions();
    // The statement amount when there is one: that is what is due, and
    // what the plan holds back (safe to spend's card dues).
    final owing = [
      for (final c in cards)
        if (c.hasDueDate && c.totalDue > 0) c,
    ];
    // Card dues are in AED; the total is in the home currency (#584).
    final items = <DueItem>[
      for (final c in owing)
        (
          what:
              '${c.name} ••${c.last4}'
              '${c.billKnown ? '' : ' (spent so far, bill not in yet)'}',
          amount: _fromAed(c.totalDue, env),
          on: c.dueDate,
        ),
      for (final sub in subs)
        if (DateTime.tryParse(sub.nextOn) case final on?)
          (what: sub.merchant, amount: sub.amountMinor / 100, on: on),
    ];
    // What only a statement knows (#502), and which emails the rows
    // came from, so the provenance line names them.
    final sources = ['your cards', 'subscriptions'];
    var offerMail = false;
    if (env.mail != null) {
      final book = await q.mail();
      final extra = statementDues(cards, book, q.now);
      // Statement figures are in AED, like the cards they print.
      items.addAll([
        for (final i in extra.items)
          (what: i.what, amount: _fromAed(i.amount, env), on: i.on),
      ]);
      sources.addAll(extra.sources);
      if (subs.any((s) => book.renewalFor(s.merchant, s.key) != null)) {
        sources.add('renewal emails');
      }
      offerMail = book.offerConnect;
    }
    q.step('Adding up what is due');
    final plan = await env.safeToSpend();
    final today = DateTime(q.now.year, q.now.month, q.now.day);
    return AssistantTurn(
      dueSoonAnswer(items, q.now, days: days),
      const [],
      card: dueSoonCard(
        items,
        q.now,
        days: days,
        payday: plan.nextPayday,
        reservedMinor: ((plan.bills + plan.cardDues) * 100).round(),
        reservedUntil:
            plan.nextPayday ?? today.add(Duration(days: plan.daysLeft)),
        cardsRead: owing.length,
        subsRead: subs.length,
        sources: sources,
      ),
      connectMail: offerMail,
    );
  }

  if (RegExp(
    r'(safe to spend|can i (still )?spend|how much (can i|do i have|is) (left|spend)|left to spend|can i afford|how much (money )?(do i have )?left)',
  ).hasMatch(t)) {
    q.step('Checking your budget and bills');
    final s = await env.safeToSpend();
    if (!s.known) return _notKnownYet;
    if (s.available <= 0 || s.today <= 0) {
      return AssistantTurn(
        'Nothing is free to spend right now. ${safeUsedUpLine(s) ?? ''} '
        'Open Budget to see where it goes.',
        const [],
      );
    }
    return AssistantTurn(
      'You can spend about ${_money(s.today)} today. '
      '${_money(s.available)} is free until '
      '${s.nextPayday == null ? 'month end' : 'payday'}, '
      '${counted(s.daysLeft, 'day')} away, '
      'after bills and card dues.',
      const [],
      card: safeToSpendCard(s, q.now),
    );
  }

  // Only a question about them: "netflix is not a subscription" or "cancel
  // spotify" is a change, and goes to the model with its tools.
  if (RegExp(r'\bsubscriptions?\b').hasMatch(t) &&
      !RegExp(
        r"\b(not|isn'?t|stop|cancel|ignore|pause|remove|delete|rename|mark|is a)\b",
      ).hasMatch(t)) {
    q.step('Looking at your subscriptions');
    await q.propose('list_subscriptions', const {});
    final subs = await env.services.subscriptions();
    // Each amount in the home currency with its symbol, as on the
    // Subscriptions screen and the card below (#583, #634).
    String flagWords(String f) => switch (f) {
      'priceRise' => ' (price went up)',
      'trialEnding' => ' (free trial ending)',
      'unused' => ' (not used lately)',
      _ => '',
    };
    String next(String iso) {
      final on = DateTime.tryParse(iso);
      return on == null ? '' : ', next ${_date(on)}';
    }

    final text = [
      for (final s in subs)
        '${s.merchant} ${askMinor(s.amountMinor)} '
            '${s.cadence.replaceAll('_', ' ')}${next(s.nextOn)}'
            '${s.flags.map(flagWords).join()}'
            '${s.confirmed ? ' (confirmed)' : ''}',
    ].join('\n');
    final book = await q.mail();
    final fromMail = {
      for (final s in subs)
        if (book.renewalFor(s.merchant, s.key) != null) s.key,
    };
    return AssistantTurn(
      text.isEmpty
          ? 'I have not found any subscriptions yet.'
          : 'Your subscriptions: $text',
      const [],
      card: subscriptionsCard(subs, q.now, fromMail: fromMail),
      // Renewal emails find subscriptions the card history has not shown.
      connectMail: book.known && !book.mailboxConnected,
      useful: subs.isNotEmpty,
    );
  }

  // "Who owes me money?" / "what do I owe Ali?": the Splits balances.
  if (RegExp(
    r"\bowes? (me|you)\b|\bwho do i owe\b|\bi owe (?!on\b|my\b|for\b|in\b|this\b|the\b)[a-z]+|\bsplit balances?\b|\bsettle up\b",
  ).hasMatch(t)) {
    q.step('Looking at your splits');
    // Each group keeps its own currency (#632): a balance is said in it,
    // and someone owed in two currencies gets both.
    final people = [
      for (final p in peopleSummary(await env.repo.splitGroups()))
        if (!p.settled) p,
    ];
    if (people.isEmpty) {
      return const AssistantTurn(
        'Nobody owes you anything, and you owe nobody. All settled.',
        [],
      );
    }
    String amounts(PersonBalance p, {required bool theyOwe}) {
      final parts = p.byCurrency.isEmpty ? {p.currency: p.total} : p.byCurrency;
      return [
        for (final e in parts.entries)
          if (theyOwe ? e.value > 0.005 : e.value < -0.005)
            askMoney(e.value.abs(), currency: e.key),
      ].join(' and ');
    }

    final owe = [
      for (final p in people)
        if (amounts(p, theyOwe: true).isNotEmpty)
          '${p.member.name} owes you ${amounts(p, theyOwe: true)}',
    ];
    final mine = [
      for (final p in people)
        if (amounts(p, theyOwe: false).isNotEmpty)
          'you owe ${p.member.name} ${amounts(p, theyOwe: false)}',
    ];
    final lines = [...owe, ...mine];
    final first = lines.first;
    return AssistantTurn(
      '${first[0].toUpperCase()}${first.substring(1)}'
      '${lines.length > 1 ? '; ${lines.skip(1).join('; ')}' : ''}.',
      const [],
    );
  }

  if (RegExp(r'\bnet ?worth\b|\bhow much am i worth\b|\bmy assets\b')
      .hasMatch(t)) {
    q.step('Adding up what you own and owe');
    final nw = await env.repo.netWorth();
    return AssistantTurn('Your net worth is ${_money(nw.total)}.', const []);
  }

  // "Do I have any lounge visits left?" / "any vouchers expiring?" /
  // "which card gives me lounge?": the Benefits wallet's own items,
  // answered by rules. This prompt sat on Ask home with no route behind
  // it, so it fell to the small model, which cannot see benefits at all.
  // Before cashback/my-cards: "how much cashback cap is left" and
  // "which card gives me lounge" are benefits questions, not earnings
  // or best-card ones. Changes (add/hide a voucher) go to the model.
  final benefitKind = benefitKindFor(t);
  final expiringAsk = RegExp(
    r'\b(expiring|expires?|expiry|use it or lose it|about to lose|losing)\b',
  ).hasMatch(t);
  if ((benefitKind != null || expiringAsk) &&
      !RegExp(r'\b(add|hide|delete|remove|edit|correct|cancel|book|buy)\b')
          .hasMatch(t)) {
    q.step('Checking your card benefits');
    final items = await env.services.benefits();
    return AssistantTurn(
      benefitAnswer(
        items,
        // BenefitKind.other is the route's word for "all benefits".
        kind: benefitKind == BenefitKind.other ? null : benefitKind,
        expiringOnly: expiringAsk && benefitKind == null,
        now: q.now,
      ),
      const [],
      card: benefitsCard(
        items,
        kind: benefitKind,
        expiringOnly: expiringAsk && benefitKind == null,
        now: q.now,
      ),
      useful: items.isNotEmpty,
    );
  }

  // "How much cashback did I earn this month?": the same per-card figures
  // as the Cards screen, for this budget month.
  if (RegExp(r'\b(cash ?back|rewards?)\b').hasMatch(t) &&
      RegExp(
        r'\b(earn|earned|earning|got|get|made|make|how much|so far|total)\b',
      ).hasMatch(t) &&
      !RegExp(r'\b(which|best|should)\b').hasMatch(t)) {
    q.step('Adding up cashback on your cards');
    final cards = await env.repo.myCards();
    if (cards.isEmpty) {
      return const AssistantTurn(
        'Add your cards first, then I can add up what they earn.',
        [],
        useful: false,
      );
    }
    final txs = await q.recent(q.now.subtract(const Duration(days: 62)));
    final payday = (await env.repo.payCycle()).payday;
    final standings = cardStandings(cards, txs, now: q.now, payday: payday);
    return AssistantTurn(
      cashbackAnswer(standings),
      const [],
      card: cashbackCard(standings, q.now),
    );
  }

  // "How are my goals doing?": each goal's progress and pace in a line.
  if (RegExp(r'\bgoals?\b').hasMatch(t) &&
      RegExp(r'\b(how|status|doing|going|track|progress|where|show|my goals)\b')
          .hasMatch(t) &&
      !RegExp(r'\b(add|create|new|set up|make|delete|remove)\b').hasMatch(t)) {
    q.step('Checking your goals');
    final goals = await env.services.goalStatus();
    return AssistantTurn(
      goalsAnswer(goals),
      const [],
      useful: goals.isNotEmpty,
    );
  }

  final cardAsk = RegExp(
    r'(which|what|best) card (should i use |to use |do i use )?(at|for|on) (.+)$',
  ).firstMatch(t);
  // Also the start screen's own "Which of my 3 cards is best for dining?" and
  // "Is my card best for dining, or should I use another?" (#730).
  final cardFor =
      cardAsk?.group(4) ??
      RegExp(
        r'\bcards? (?:is |are )?(?:the )?best (?:for|at) (.+?)(?: or should i use another)?$',
      ).firstMatch(t)?.group(1);
  if (cardFor != null) {
    final where = cardFor.replaceAll(RegExp(r'\b(today|now)\b'), '').trim();
    const noCard = AssistantTurn(
      'That is money moving, not a purchase, so there is no best card or '
      'cashback for it.',
      [],
    );
    if (!isCardPurchase(merchant: where)) return noCard;
    q.step('Comparing your cards');
    final cats = await env.repo.categories();
    var cat = matchCategories(where, cats).firstOrNull;
    if (cat == null) {
      // A shop: use the category of your last payment there.
      final txs = await q.recent(q.now.subtract(const Duration(days: 365)));
      cat = txs
          .where((x) => _norm(x.merchant).contains(_norm(where)))
          .map((x) => x.category)
          .firstOrNull;
    }
    if (cat == null) return null;
    if (!isCardPurchase(category: cat.id)) return noCard;
    final picks = await env.repo.bestCard(cat, 100);
    if (picks.isEmpty) {
      return const AssistantTurn(
        'Add your cards first, then I can compare them.',
        [],
        useful: false,
      );
    }
    final p = picks.first;
    return AssistantTurn(
      'Use ${p.name} for ${cat.label.toLowerCase()}: about '
      '${p.ratePct.toStringAsFixed(1)}% back${p.hitsCap ? ' (it is near its monthly cap)' : ''}'
      '${p.earnsNow ? '' : ', but it ${p.minNote}'}.'
      '${picks.length > 1 ? ' Next best: ${picks[1].name}, ${picks[1].ratePct.toStringAsFixed(1)}%${picks[1].earnsNow ? '' : ', but it ${picks[1].minNote}'}.' : ''}',
      const [],
      card: bestCardCard(picks, cat.label, q.now),
    );
  }

  // "Any unusual payments?": possible double charges, and payments much
  // bigger than usual at a shop paid often.
  if (RegExp(
    r'\b(unusual|odd|strange|suspicious|weird|double charged?|charged twice|duplicate (charge|payment)s?)\b',
  ).hasMatch(t)) {
    q.step('Looking for unusual payments');
    final txs = (await q.recent(q.now.subtract(const Duration(days: 120))))
        .where(q.spend)
        .toList();
    return AssistantTurn(
      unusualAnswer([
        for (final x in txs)
          (what: x.merchant, amount: x.spendAmount, on: x.date),
      ], q.now),
      const [],
    );
  }

  // "What is my credit utilisation?": how much of each limit is in use.
  if (RegExp(
    r'\b(utili[sz]ation|utili[sz]ed|credit limits?|of my limits?|limit (left|used)|available credit)\b',
  ).hasMatch(t)) {
    q.step('Checking your card limits');
    final cards = [
      for (final c in await env.repo.myCards())
        if (c.limit > 0)
          (what: '${c.name} ••${c.last4}', balance: c.balance, limit: c.limit),
    ];
    return AssistantTurn(
      utilisationAnswer(cards),
      const [],
      useful: cards.isNotEmpty,
    );
  }

  // With mail (#502): each card's current statement balance, minimum and
  // due date as printed, and which statement it came from.
  if (env.mail != null && cardOweAsk.hasMatch(t)) {
    q.step('Looking at your cards');
    final cards = await env.repo.myCards();
    return cardsOweAnswer(cards, await q.mail(), q.now);
  }

  if (RegExp(
    r'\b(my cards|card due|cards due|due on my|when is my .*due|due date|what do i owe|how much do i owe|card bills?|card balances?|total (card )?balance)\b',
  ).hasMatch(t)) {
    q.step('Looking at your cards');
    final cards = await env.repo.myCards();
    if (cards.isEmpty)
      return const AssistantTurn(
        'You have not added any cards yet.',
        [],
        useful: false,
      );
    final lines = [for (final c in cards) cardOweLine(c)];
    final owed = cards.fold<double>(0, (a, c) => a + c.balance);
    return AssistantTurn(
      [
        if (cards.length > 1 && cards.every((c) => c.billKnown))
          'You owe ${_cardMoney(owed)} across ${cards.length} cards.',
        ...lines,
      ].join('\n'),
      const [],
      card: balancesCard(cards, q.now),
    );
  }

  // "When is payday?": the date, how far away, and what is free until then.
  if (RegExp(
    r'\b(pay ?day|get paid|next salary|salary (day|date|come|coming))\b',
  ).hasMatch(t)) {
    q.step('Checking your pay cycle');
    final s = await env.safeToSpend();
    final used = safeUsedUpLine(s);
    final left = !s.known
        ? 'I cannot say what is free: there is no bank balance or budget yet'
        : used == null
        ? 'you have ${_money(s.available)} free after bills and card dues'
        : 'nothing is free. ${used.substring(0, used.length - 1)}';
    if (s.nextPayday == null) {
      // Budgets run on the calendar month until a payday is known.
      final when = s.daysLeft == 1 ? 'tomorrow' : 'in ${s.daysLeft} days';
      return AssistantTurn(
        'Your budget runs by calendar month, so it starts again $when. '
        'Until then $left. To count '
        'from your payday instead, set it in Settings under Budget month.',
        const [],
      );
    }
    final p = s.nextPayday!;
    final days = s.daysLeft == 1 ? 'tomorrow' : '${s.daysLeft} days away';
    return AssistantTurn(
      'Payday is ${_weekdays[p.weekday - 1]} ${_date(p)}, $days. Until then '
      '$left.',
      const [],
    );
  }

  // "When did I last pay Streamly?" / "how much was my last payment at
  // Carrefour?": one payment, found by shop name in a year of payments.
  final lookup = RegExp(
    r'^(?:when did i (?:last )?(?:pay|buy|spend|shop|order)(?: anything)?(?: at| to| for| on| from)?|(?:what|how much) was (?:my )?(?:last|latest) (?:payment|purchase|spend|charge|transaction|order)(?: at| to| for| on| from)|(?:show )?(?:my )?(?:last|latest) (?:payment|purchase|charge|transaction|order) (?:at|to|for|on|from)) (?:my |the )?(.+?)(?: last| again)?$',
  ).firstMatch(t);
  if (lookup != null) {
    final shop = lookup.group(1)!.trim();
    q.step('Searching your payments');
    final txs = (await q.recent(q.now.subtract(const Duration(days: 365))))
        .where((x) => q.spend(x) && _norm(x.merchant).contains(shop))
        .toList();
    if (txs.isEmpty) {
      return AssistantTurn(
        'I found no payment at "$shop" in the last year.',
        const [],
      );
    }
    txs.sort((a, b) => b.date.compareTo(a.date));
    final last = txs.first;
    return AssistantTurn(
      'Your last payment at ${last.merchant} was ${_paymentMoney(last)} '
      'on ${_date(last.date)}.',
      const [],
      card: transactionCard(txs, q.now),
    );
  }

  final recentAsk = RegExp(
    r'(last|latest|recent) (few )?(payments?|transactions?|spends?|purchases?)|what did i (buy|spend on)( today| recently| yesterday)?$',
  ).hasMatch(t);
  if (recentAsk) {
    q.step('Looking at your payments');
    final txs = (await q.recent(q.now.subtract(const Duration(days: 60))))
        .where(q.spend)
        .take(5)
        .toList();
    if (txs.isEmpty)
      return const AssistantTurn('No payments yet.', [], useful: false);
    return AssistantTurn(
      [
        txs.length == 1
            ? 'Your last payment:'
            : 'Your last ${txs.length} payments:',
        for (final x in txs)
          '${_date(x.date)}  ${x.merchant}  ${_paymentMoney(x)}',
      ].join('\n'),
      const [],
      card: paymentsCard(
        txs,
        q.now,
        from: txs.last.date,
        periodLabel: 'lately',
        recent: true,
      ),
    );
  }

  // "Should I lower my dining budget?": the pace this month, and a number.
  final adv = RegExp(
    r'\b(should i|can i|do i need to|is it ok to)\b.*\b(lower|reduce|cut|raise|increase|change)\b.*?\b(?:my |the )?(.+?) budget\b',
  ).firstMatch(t);
  if (adv != null) {
    q.step('Looking at your budget');
    final o = await env.repo.budgetOverview();
    final cats = matchCategories(adv.group(3)!, await env.repo.categories());
    final line = cats.isEmpty
        ? null
        : o.lines
              .where((l) => cats.any((c) => c.id == l.category.id))
              .firstOrNull;
    if (line != null && line.planned > 0) {
      final done = (o.daysInMonth - o.daysLeft).clamp(1, o.daysInMonth);
      final pace = line.spent / done * o.daysInMonth;
      final name = line.category.label;
      final round = (pace / 50).ceil() * 50.0;
      final String advice;
      if (pace > line.planned * 1.05) {
        advice =
            'At this pace you will spend about ${_money(pace)}, over the '
            '${_money(line.planned)} budget. Cut back, or raise it to about '
            '${_money(round)}.';
      } else if (pace < line.planned * 0.7) {
        advice =
            'At this pace you will spend about ${_money(pace)}, well under '
            '${_money(line.planned)}. You could lower it to about '
            '${_money(round)}.';
      } else {
        advice =
            'At this pace you will spend about ${_money(pace)} of '
            '${_money(line.planned)}. It looks about right.';
      }
      return AssistantTurn(
        '$name: ${_money(line.spent)} spent so far, ${counted(o.daysLeft, 'day')} left. '
        '$advice Say "set $name budget to …" to change it.',
        const [],
      );
    }
  }

  // "Why is my spending so high?", "where is my money going": the biggest
  // categories this month against their budgets, and the biggest payment.
  if (RegExp(
    r"\b(why|where)\b.*\b(spend|spent|spending|money|expenses?)\b|\b(biggest|largest|top) (expenses?|spends?|payments?|categories)\b|where (is|does) my money go",
  ).hasMatch(t)) {
    q.step('Looking at where your money went');
    final o = await env.repo.budgetOverview();
    final top = [
      for (final l in o.lines)
        if (l.spent > 0) l,
    ]..sort((a, b) => b.spent.compareTo(a.spent));
    final txs =
        (await q.recent(
            q.now.subtract(Duration(days: o.daysInMonth - o.daysLeft)),
          )).where(q.spend).toList()
          ..sort((a, b) => b.spendAmount.compareTo(a.spendAmount));
    if (top.isEmpty && txs.isEmpty) {
      return const AssistantTurn(
        'No payments this month yet.',
        [],
        useful: false,
      );
    }
    String cat(BudgetLine l) =>
        '${l.category.label} ${_money(l.spent)}'
        '${l.planned > 0 ? (l.spent > l.planned ? ' (over its ${_money(l.planned)} budget)' : ' of ${_money(l.planned)}') : ''}';
    return AssistantTurn(
      [
        'This month you have spent ${_money(o.spent)}'
            '${o.planned > 0 ? ' of ${_money(o.planned)}' : ''}.',
        if (top.isNotEmpty) 'Most went to ${top.take(3).map(cat).join(', ')}.',
        if (txs.isNotEmpty)
          'Biggest payment: ${txs.first.merchant} ${_paymentMoney(txs.first)} on ${_date(txs.first.date)}.',
      ].join(' '),
      const [],
      card: spendByCategoryCard(
        o.lines,
        q.now,
        from: DateTime(
          q.now.year,
          q.now.month,
          q.now.day,
        ).subtract(Duration(days: (o.daysInMonth - o.daysLeft).clamp(0, 31))),
        planned: o.planned,
        daysLeft: o.daysLeft,
      ),
    );
  }

  // "Compare this month to last month": to the same day of each month, so
  // a month that has only just started is not called low.
  if (RegExp(
        r'\b(compare|compared|vs|versus|than last month|more than last|less than last)\b',
      ).hasMatch(t) &&
      RegExp(r'\b(last|previous) month\b').hasMatch(t)) {
    q.step('Comparing this month with last month');
    final o = await env.repo.budgetOverview();
    final today = DateTime(q.now.year, q.now.month, q.now.day);
    final into = (o.daysInMonth - o.daysLeft).clamp(0, 31);
    final start = today.subtract(Duration(days: into));
    final lastStart = DateTime(start.year, start.month - 1, start.day);
    final sameDay = lastStart.add(Duration(days: into + 1));
    final txs = (await q.recent(lastStart)).where(q.spend).toList();
    double sum(DateTime from, DateTime to) => txs
        .where((x) => !x.date.isBefore(from) && x.date.isBefore(to))
        .fold<double>(0, (a, x) => a + x.spendAmount);
    final lastTo = sameDay.isAfter(start) ? start : sameDay;
    final thisMonth = sum(start, today.add(const Duration(days: 1)));
    final lastToSameDay = sum(lastStart, lastTo);
    final lastWhole = sum(lastStart, start);
    return AssistantTurn(
      monthCompareAnswer(
        thisMonth: thisMonth,
        lastToSameDay: lastToSameDay,
        lastWhole: lastWhole,
        days: into + 1,
      ),
      const [],
      card: monthCompareCard(
        thisMonth: thisMonth,
        lastToSameDay: lastToSameDay,
        lastWhole: lastWhole,
        start: start,
        today: today,
        lastStart: lastStart,
        lastSameDay: lastTo.subtract(const Duration(days: 1)),
        lastEnd: start.subtract(const Duration(days: 1)),
        now: q.now,
      ),
    );
  }

  final spendAsk =
      RegExp(r'\b(spend|spent|spending|expenses?|cost me)\b').hasMatch(t) &&
      RegExp(r'^(how much|what|whats|show|total|my)\b|\bhow much\b')
          .hasMatch(t);
  final budgetAsk =
      RegExp(r'\bbudget\b').hasMatch(t) &&
      RegExp(r'\b(how|status|doing|going|left|over|track)\b').hasMatch(t);
  if (spendAsk || budgetAsk) {
    q.step('Looking at your payments');
    final o = await env.repo.budgetOverview();
    final per = _period(t, q.now, o);
    final target = RegExp(
      r'\b(on|at|for|in) (.+?)( this| last| today| yesterday| so far| in total|\?|$)',
    ).firstMatch(t)?.group(2)?.trim();
    if (budgetAsk && (target == null || target == 'budget')) {
      final over = [
        for (final l in o.lines)
          if (l.planned > 0 && l.spent > l.planned) l,
      ]..sort((a, b) => (b.spent - b.planned).compareTo(a.spent - a.planned));
      return AssistantTurn(
        'This month you have spent ${_money(o.spent)} of ${_money(o.planned)}, '
        'with ${counted(o.daysLeft, 'day')} left.'
        '${over.isEmpty ? ' Every category is within budget.' : ' Over budget: ${over.take(3).map((l) => '${l.category.label} by ${_money(l.spent - l.planned)}').join(', ')}.'}',
        const [],
        card: spendByCategoryCard(
          o.lines,
          q.now,
          from: per.label == 'this month' ? per.from : null,
          planned: o.planned,
          daysLeft: o.daysLeft,
        ),
        useful: o.spent > 0 || o.planned > 0,
      );
    }
    final txs = (await q.recent(per.from))
        .where((x) => q.spend(x) && per.contains(x.date))
        .toList();
    final today = DateTime(q.now.year, q.now.month, q.now.day);
    final perTo = per.to?.subtract(const Duration(days: 1)) ?? today;
    if (target == null || target.isEmpty) {
      final total = txs.fold<double>(0, (s, x) => s + x.spendAmount);
      return AssistantTurn(
        'You spent ${_money(total)} ${per.label} across ${txs.length} payment${txs.length == 1 ? '' : 's'}.',
        const [],
        card: paymentsCard(
          txs,
          q.now,
          from: per.from,
          to: perTo,
          periodLabel: per.label,
        ),
        useful: txs.isNotEmpty,
      );
    }
    final cats = matchCategories(target, await env.repo.categories());
    final byShop = txs
        .where((x) => _norm(x.merchant).contains(_norm(target)))
        .toList();
    if (byShop.isNotEmpty) {
      final total = byShop.fold<double>(0, (s, x) => s + x.spendAmount);
      return AssistantTurn(
        'You spent ${_money(total)} at ${byShop.first.merchant} ${per.label} '
        '(${byShop.length} payment${byShop.length == 1 ? '' : 's'}).',
        const [],
        card: paymentsCard(
          byShop,
          q.now,
          from: per.from,
          to: perTo,
          periodLabel: per.label,
          what: 'at **${byShop.first.merchant}**',
        ),
      );
    }
    if (cats.isNotEmpty) {
      String part(SpendCategory c) {
        final sum = txs
            .where((x) => x.category.id == c.id)
            .fold<double>(0, (s, x) => s + x.spendAmount);
        final line = per.label == 'this month'
            ? o.lines.where((l) => l.category.id == c.id).firstOrNull
            : null;
        return '${_money(sum)} on ${c.label}'
            '${line != null && line.planned > 0 ? ' (budget ${_money(line.planned)})' : ''}';
      }

      final picked = cats.take(2).toList();
      final inCats = txs
          .where((x) => picked.any((c) => c.id == x.category.id))
          .toList();
      final line = picked.length == 1 && per.label == 'this month'
          ? o.lines.where((l) => l.category.id == picked.first.id).firstOrNull
          : null;
      final catCard = paymentsCard(
        inCats,
        q.now,
        from: per.from,
        to: perTo,
        periodLabel: per.label,
        what: 'on ${picked.map((c) => '**${c.label}**').join(' and ')}',
        budgetNote: line != null && line.planned > 0
            ? 'Budget ${_money(line.planned)} · '
                  '${line.spent > line.planned ? '${_money(line.spent - line.planned)} over' : '${_money(line.planned - line.spent)} left'}'
            : null,
      );
      if (picked.length == 1) {
        return AssistantTurn(
          'You spent ${part(picked.first)} ${per.label}.',
          const [],
          card: catCard,
          useful: txs.isNotEmpty,
        );
      }
      final total = inCats.fold<double>(0, (s, x) => s + x.spendAmount);
      return AssistantTurn(
        'You spent ${_money(total)} ${per.label}: ${part(picked[0])} and ${part(picked[1])}.',
        const [],
        card: catCard,
        useful: txs.isNotEmpty,
      );
    }
    return AssistantTurn(
      'I found no payments for "$target" ${per.label}.',
      const [],
      useful: false,
    );
  }
  return null;
}

String _title(String s) => s
    .split(' ')
    .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
    .join(' ');

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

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
String _date(DateTime d) => '${d.day} ${_months[d.month - 1]}';

/// What to show while a tool runs.
String stepFor(String tool) {
  if (tool.contains('transaction') || tool == 'search_transactions') {
    return 'Looking at your payments';
  }
  if (tool.contains('budget') || tool == 'safe_to_spend')
    return 'Checking your budget';
  if (tool.contains('card')) return 'Looking at your cards';
  if (tool.contains('categor')) return 'Checking your categories';
  if (tool.contains('split') || tool.contains('group'))
    return 'Looking at your splits';
  if (tool.contains('subscription')) return 'Looking at your subscriptions';
  if (tool.contains('invest') || tool.contains('buy'))
    return 'Looking at your investing plans';
  if (tool.contains('asset') || tool.contains('account'))
    return 'Looking at what you own';
  if (tool == 'open_screen') return 'Opening the screen';
  if (tool.contains('memory') || tool == 'remember' || tool == 'forget')
    return 'Checking what I remember';
  return 'Working on it';
}

/// True when [text] asks something rather than tells Pulse to change
/// something: a question must never come back as a change to confirm.
bool isQuestion(String text) {
  final t = _norm(text);
  if (RegExp(
    r'^(please |can you |could you )?(add|set|move|change|create|make|delete|remove|rename|mark|cancel|stop|ignore|pause|log|record|remember|split)\b',
  ).hasMatch(t)) {
    return false;
  }
  return t.endsWith('?') ||
      RegExp(
        r'^(why|what|whats|how|hows|which|when|where|who|is|are|am|do|does|did|was|were|should|will|tell me|explain)\b',
      ).hasMatch(t);
}

/// "Taken from your Japan trip savings instead, it would push that goal back
/// about 3 weeks." Weeks up to two months, then months.
String goalDelayLine(double amount, GoalBrief g) {
  final months = amount * 100 / g.monthlyMinor;
  final weeks = (months * 52 / 12).round();
  final String by;
  if (weeks <= 1) {
    by = 'about a week';
  } else if (weeks <= 8) {
    by = 'about $weeks weeks';
  } else {
    final m = months.ceil();
    by = 'about $m ${m == 1 ? 'month' : 'months'}';
  }
  return 'Taken from your ${g.name} savings instead, it would push that '
      'goal back $by.';
}

/// "You have earned about AED 84 back this month: FAB Cashback AED 50,
/// ADCB TouchPoints AED 34." Cards that earned nothing are left out.
String cashbackAnswer(List<CardStanding> standings) {
  final earning = [
    for (final s in standings)
      if (s.rewards >= 0.5) s,
  ]..sort((a, b) => b.rewards.compareTo(a.rewards));
  if (earning.isEmpty) {
    return 'No cashback yet this month. Paying with your cards earns it '
        'from the first payment.';
  }
  final total = earning.fold<double>(0, (a, s) => a + s.rewards);
  String aed(double v) => 'AED ${v.round()}';
  if (earning.length == 1) {
    return 'You have earned about ${aed(total)} back this month, all on '
        '${earning.first.card.name}.';
  }
  return 'You have earned about ${aed(total)} back this month: '
      '${earning.map((s) => '${s.card.name} ${aed(s.rewards)}').join(', ')}.';
}

/// One line per goal: "Japan trip: AED 3,000 of AED 10,000 (30%), on track
/// for 1 Jun 2027."
String goalsAnswer(List<GoalStatusLine> goals) {
  if (goals.isEmpty) {
    return 'You have no goals yet. Add one on the Goals screen and I can '
        'track it for you.';
  }
  String day(CalDate d) => '${d.day} ${_months[d.month - 1]} ${d.year}';
  String line(GoalStatusLine g) {
    final cur = _money(g.currentMinor / 100);
    final of = _money(g.targetMinor / 100);
    final pct = g.targetMinor <= 0
        ? 100
        : (g.currentMinor * 100 / g.targetMinor).clamp(0, 100).round();
    final head =
        '${g.name}: $cur of $of${g.paydown ? ' paid off' : ''} ($pct%)';
    final how = switch (g.pace) {
      'done' => 'done',
      'paused' => 'paused',
      'onTrack' =>
        g.targetDate == null
            ? 'on track'
            : 'on track for ${day(g.targetDate!)}',
      'behind' =>
        g.projected == null
            ? 'behind its date'
            : 'behind; at this pace it lands ${day(g.projected!)}',
      'noDeadline' =>
        g.projected == null ? '' : 'at this pace done by ${day(g.projected!)}',
      _ => 'no monthly amount yet',
    };
    return how.isEmpty ? '$head.' : '$head, $how.';
  }

  return goals.map(line).join('\n');
}

/// What comes off from today through the next [days] days, soonest first,
/// with the total on top.
String dueSoonAnswer(List<DueItem> items, DateTime now, {required int days}) {
  final today = DateTime(now.year, now.month, now.day);
  final end = today.add(Duration(days: days));
  final soon = [
    for (final i in items)
      if (!i.on.isBefore(today) && !i.on.isAfter(end)) i,
  ]..sort((a, b) => a.on.compareTo(b.on));
  final span = days == 7 ? 'this week' : 'in the next $days days';
  if (soon.isEmpty) return 'Nothing is due $span.';
  final total = soon.fold<double>(0, (a, i) => a + i.amount);
  return [
    '${_money(total)} is due $span:',
    for (final i in soon) '${_date(i.on)}: ${i.what}, ${_money(i.amount)}',
  ].join('\n');
}

/// How much is left in one category this month, and per day.
String categoryLeftAnswer(
  String label, {
  required double planned,
  required double spent,
  required int daysLeft,
}) {
  if (planned <= 0) {
    return '$label has no budget yet. You have spent ${_money(spent)} on it '
        'this month.';
  }
  final left = planned - spent;
  if (left <= 0) {
    return '$label is ${_money(-left)} over its ${_money(planned)} budget '
        'this month.';
  }
  final perDay = daysLeft > 0
      ? ', about ${_money(left / daysLeft)} a day for the ${counted(daysLeft, 'day')} left'
      : '';
  return 'You have ${_money(left)} left in $label: ${_money(spent)} of '
      '${_money(planned)} spent this month$perDay.';
}

/// This month's spending against last month's to the same day, and last
/// month's whole total.
String monthCompareAnswer({
  required double thisMonth,
  required double lastToSameDay,
  required double lastWhole,
  required int days,
}) {
  final dayWord = days == 1 ? 'first day' : 'first $days days';
  final head =
      'In the $dayWord of this month you spent ${_money(thisMonth)}, '
      'against ${_money(lastToSameDay)} by the same day last month';
  final diff = thisMonth - lastToSameDay;
  final verdict = lastToSameDay <= 0
      ? '.'
      : diff.abs() < lastToSameDay * 0.05
      ? ', about the same.'
      : diff > 0
      ? ', ${_money(diff)} more.'
      : ', ${_money(-diff)} less.';
  return '$head$verdict Last month came to ${_money(lastWhole)} in all.';
}

/// How much of the card limits is in use, overall and per card, highest
/// first, with what it would take to bring the highest under 30%.
String utilisationAnswer(
  List<({String what, double balance, double limit})> cards,
) {
  if (cards.isEmpty) {
    return 'None of your cards has a credit limit saved yet. Add it on the '
        'card in Cards and I can say how much of it you are using.';
  }
  String pct(double used, double limit) => '${(used / limit * 100).round()}%';
  final used = cards.fold<double>(0, (a, c) => a + c.balance);
  final limit = cards.fold<double>(0, (a, c) => a + c.limit);
  final sorted = [...cards]
    ..sort((a, b) => (b.balance / b.limit).compareTo(a.balance / a.limit));
  final top = sorted.first;
  final over = top.balance - top.limit * 0.3;
  final hint = over > 0
      ? ' Paying ${_cardMoney(over)} off ${top.what} would bring it under 30%, '
            'a common rule of thumb for card use.'
      : ' Every card is under 30%, a common rule of thumb for card use.';
  return [
    'You are using ${_cardMoney(used)} of ${_cardMoney(limit)} in limits '
        '(${pct(used, limit)}).$hint',
    for (final c in sorted)
      '${c.what}: ${_cardMoney(c.balance)} of ${_cardMoney(c.limit)} '
          '(${pct(c.balance, c.limit)})',
  ].join('\n');
}

/// Payments in the last 30 days worth a second look: the same amount at the
/// same shop within two days (a possible double charge), and a payment at
/// least three times the usual at a shop paid three or more times before.
String unusualAnswer(List<DueItem> payments, DateTime now) {
  final since = now.subtract(const Duration(days: 30));
  final sorted = [...payments]..sort((a, b) => a.on.compareTo(b.on));
  String key(String m) => _norm(m);
  final lines = <String>[];
  final seen = <DueItem>{};
  for (var i = 0; i < sorted.length; i++) {
    final a = sorted[i];
    if (a.on.isBefore(since)) continue;
    for (var j = i + 1; j < sorted.length; j++) {
      final b = sorted[j];
      if (b.on.difference(a.on).inHours > 48) break;
      if (key(a.what) == key(b.what) &&
          (a.amount - b.amount).abs() < 0.005 &&
          !seen.contains(a)) {
        seen
          ..add(a)
          ..add(b);
        lines.add(
          '${a.what}: ${_money(a.amount)} twice, on ${_date(a.on)} and '
          '${_date(b.on)}. Worth checking it was not charged twice.',
        );
      }
    }
  }
  for (final x in sorted) {
    if (x.on.isBefore(since) || seen.contains(x)) continue;
    final before = [
      for (final y in sorted)
        if (key(y.what) == key(x.what) && y.on.isBefore(x.on)) y.amount,
    ]..sort();
    if (before.length < 3) continue;
    final usual = before[before.length ~/ 2];
    if (usual > 0 && x.amount >= usual * 3 && x.amount - usual >= 50) {
      lines.add(
        '${x.what}: ${_money(x.amount)} on ${_date(x.on)}, against a usual '
        '${_money(usual)}.',
      );
    }
  }
  if (lines.isEmpty) {
    return 'Nothing looks unusual in the last 30 days: no repeated charges, '
        'and no payment far above what you usually pay at that shop.';
  }
  return [
    '${lines.length} payment${lines.length == 1 ? '' : 's'} in the last 30 '
        'days ${lines.length == 1 ? 'is' : 'are'} worth a look:',
    ...lines.take(5),
  ].join('\n');
}

/// The benefit kind a question names, or null. Dining/travel alone are
/// spend categories, not benefits, so they need a perk word beside them;
/// "which card should I use for dining" must stay a best-card question.
BenefitKind? benefitKindFor(String t) {
  if (RegExp(r'\b(lounge|airport lounge)\b').hasMatch(t)) {
    return BenefitKind.lounge;
  }
  if (RegExp(r'\b(vouchers?|coupons?|gift cards?)\b').hasMatch(t)) {
    return BenefitKind.voucher;
  }
  if (RegExp(r'\b(cinema|movie tickets?|bogo)\b').hasMatch(t)) {
    return BenefitKind.cinema;
  }
  if (RegExp(r'\bgolf\b').hasMatch(t)) return BenefitKind.golf;
  if (RegExp(r'\b(valet|free parking)\b').hasMatch(t)) {
    return BenefitKind.valet;
  }
  if (RegExp(r'\b(welcome (offer|bonus)|sign.?up bonus)\b').hasMatch(t)) {
    return BenefitKind.welcome;
  }
  if (RegExp(r'\b(cash ?back|rewards?) cap\b|\bcap (left|remaining)\b')
      .hasMatch(t)) {
    return BenefitKind.cashback;
  }
  if (RegExp(r'\b(points|miles) (balance|left|expiring)\b').hasMatch(t)) {
    return BenefitKind.points;
  }
  if (RegExp(r'\b(benefits?|perks?|privileges?)\b').hasMatch(t)) {
    return BenefitKind.other;
  }
  return null;
}
