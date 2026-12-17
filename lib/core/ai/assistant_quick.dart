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

import '../source/payment_source.dart' show cardLabelOf;
import '../../data/card_ranking.dart' show CardStanding, cardStandings;
import '../../data/models.dart';
import '../../data/splits_util.dart' show peopleBalances;
import '../engine/benefits_wallet.dart';
import '../engine/dates.dart';
import '../engine/voice_entry.dart';
import 'answer_card.dart';
import 'assistant_mail.dart';
import 'assistant_mail_answers.dart';
import 'assistant_catalog.dart';
import 'assistant_services.dart';
import 'assistant_tools.dart';

/// A step to show while working, like "Looking at your payments".
typedef AssistantStep = void Function(String step);

String _money(double v) {
  final neg = v < 0;
  final s = v.abs().toStringAsFixed(v.abs() >= 1000 ? 0 : 2);
  final withCommas = s.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]},',
  );
  return '${neg ? '-' : ''}AED $withCommas';
}

/// The amount in "800 at IKEA", "aed 1.2k", "1,500 dirhams"; null if none.
double? _askedAmount(String text) {
  final m = RegExp(r'(\d+(?:\.\d+)?)\s*(k\b)?').firstMatch(_norm(text));
  if (m == null) return null;
  final v = double.tryParse(m.group(1)!);
  if (v == null) return null;
  return m.group(2) == null ? v : v * 1000;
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
      return AssistantTurn('I could not do that: ${e.message}.', const []);
    }
    return null;
  }
}

/// Answers [userText] with rules, or returns null to let the model try.
Future<AssistantTurn?> quickAnswer(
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
    r'^(add|create|make)( a| an)?( new)? (.+?) (category|column) (and|with) (set )?(its |a |the )?budget (of |to |at )?(aed )?(\d+(\.\d+)?)',
  ).firstMatch(t);
  if (catAndBudget != null) {
    final name = _title(catAndBudget.group(4)!);
    q.step('Getting that ready');
    final a = await q.propose('create_category', {'name': name});
    final b = await q.propose('set_budget', {
      'category': name,
      'monthly': double.parse(catAndBudget.group(11)!),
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
  final sb1 = RegExp(
    r'^(set|make|change|put)( my| the)? (.+?) budget (to|at|=) (aed )?(\d[\d,]*(\.\d+)?)',
  ).firstMatch(t);
  final sb2 = RegExp(
    r'^(set )?(the |my )?budget (for )?(.+?) (to|at|=|is) (aed )?(\d[\d,]*(\.\d+)?)',
  ).firstMatch(t);
  if (sb1 != null) {
    budgetName = sb1.group(3);
    budgetAmount = sb1.group(6);
  } else if (sb2 != null) {
    budgetName = sb2.group(4);
    budgetAmount = sb2.group(7);
  }
  if (budgetName != null && budgetAmount != null) {
    final name = budgetName;
    final amount = budgetAmount.replaceAll(',', '');
    q.step('Checking your categories');
    final cats = matchCategories(name, await env.repo.categories());
    // Unsure: let the model try (it can create the category in the same go).
    if (cats.isEmpty) return null;
    return q.propose('set_budget', {
      'category': cats.first.label,
      'monthly': double.parse(amount),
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
      );
    }
    q.step('Reading the amount and shop');
    final cats = await env.repo.categories();
    final cards = await env.repo.myCards().catchError((_) => <CreditCard>[]);
    final d = parseVoiceEntry(
      userText.replaceFirst(
        RegExp(
          r'^\s*(add|log|record)\s+(a\s+)?(payment\s+(of\s+)?)?',
          caseSensitive: false,
        ),
        '',
      ),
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
    final amount = d.amount;
    if (amount != null && amount > 0 && !d.income) {
      // Never book a foreign amount as the same number of dirhams: the
      // voice path opens the form for these, chat says so instead.
      if (d.currency != 'AED') {
        return AssistantTurn(
          'I read ${d.currency} ${amount.toStringAsFixed(2)}'
          '${d.merchant == null ? '' : ' at ${d.merchant}'}. I will not '
          'book that as dirhams — add it with Type it using the AED amount '
          'on your statement.',
          const [],
        );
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
        );
      }
      final card = cards.where((c) => c.id == d.cardId).firstOrNull;
      final share = d.myShare ?? amount;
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
        if (d.isSplit || d.note != null)
          'note': [
            ?d.note,
            if (d.isSplit)
              'Split with ${d.splitWith.join(', ')} '
                  '(total AED ${amount.toStringAsFixed(2)})',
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
      );
    }
  }

  // ---- questions -------------------------------------------------------------
  // Mail-only asks (#502): "add my email", "what is on my statement",
  // "what did my emails show". Skipped without a mail reader.
  if (env.mail != null) {
    final m = await mailAsk(
      t,
      await q.mail(),
      recent: q.recent,
      step: q.step,
      now: q.now,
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
    final s = await env.repo.safeToSpend();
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
      if (cat != null) {
        final picks = await env.repo.bestCard(cat, amount);
        final p = picks.firstOrNull;
        if (p != null && p.ratePct > 0) {
          final back = p.estimate > 0 ? p.estimate : amount * p.ratePct / 100;
          card = ' Pay with ${p.name}: about ${_money(back)} back.';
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
    return AssistantTurn('$verdict$card$goal', const []);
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
    final items = <DueItem>[
      for (final c in cards)
        if (c.hasDueDate && c.balance > 0)
          (what: '${c.name} ••${c.last4}', amount: c.balance, on: c.dueDate),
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
      items.addAll(extra.items);
      sources.addAll(extra.sources);
      if (subs.any((s) => book.renewalFor(s.merchant, s.key) != null)) {
        sources.add('renewal emails');
      }
      offerMail = book.offerConnect;
    }
    q.step('Adding up what is due');
    return AssistantTurn(
      dueSoonAnswer(items, q.now, days: days),
      const [],
      card: dueSoonCard(items, q.now, days: days, sources: sources),
      connectMail: offerMail,
    );
  }

  if (RegExp(
    r'(safe to spend|can i (still )?spend|how much (can i|do i have|is) (left|spend)|left to spend|can i afford|how much (money )?(do i have )?left)',
  ).hasMatch(t)) {
    q.step('Checking your budget and bills');
    final s = await env.repo.safeToSpend();
    if (s.available <= 0 || s.today <= 0) {
      return AssistantTurn(
        'Nothing is free to spend right now: bills and card dues coming '
        'before payday (${s.daysLeft} days away) already take what is left. '
        'Open Budget to see where it goes.',
        const [],
      );
    }
    return AssistantTurn(
      'You can spend about ${_money(s.today)} today. '
      '${_money(s.available)} is free until payday, ${s.daysLeft} days away, '
      'after bills and card dues.',
      const [],
    );
  }

  // Only a question about them: "netflix is not a subscription" or "cancel
  // spotify" is a change, and goes to the model with its tools.
  if (RegExp(r'\bsubscriptions?\b').hasMatch(t) &&
      !RegExp(
        r"\b(not|isn'?t|stop|cancel|ignore|pause|remove|delete|rename|mark|is a)\b",
      ).hasMatch(t)) {
    q.step('Looking at your subscriptions');
    final r = await q.propose('list_subscriptions', const {});
    final text = (r?.say ?? '')
        .replaceAllMapped(
          RegExp(r'(\d{4})-(\d{2})-(\d{2})'),
          (m) => _date(
            DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!)),
          ),
        )
        .replaceAll('[priceRise]', '(price went up)')
        .replaceAll('[trialEnding]', '(free trial ending)')
        .replaceAll('[unused]', '(not used lately)')
        .replaceAll(RegExp(r'\[\w+\]'), '')
        .replaceAll('; ', '\n');
    final subs = await env.services.subscriptions();
    final book = await q.mail();
    final fromMail = {
      for (final s in subs)
        if (book.renewalFor(s.merchant, s.key) != null) s.key,
    };
    return AssistantTurn(
      text.isEmpty || text.startsWith('no ')
          ? 'I have not found any subscriptions yet.'
          : 'Your subscriptions: $text',
      const [],
      card: subscriptionsCard(subs, q.now, fromMail: fromMail),
      // Renewal emails find subscriptions the card history has not shown.
      connectMail: book.known && !book.mailboxConnected,
    );
  }

  // "Who owes me money?" / "what do I owe Ali?": the Splits balances.
  if (RegExp(
    r"\bowes? (me|you)\b|\bwho do i owe\b|\bi owe (?!on\b|my\b|for\b|in\b|this\b|the\b)[a-z]+|\bsplit balances?\b|\bsettle up\b",
  ).hasMatch(t)) {
    q.step('Looking at your splits');
    final people = peopleBalances(await env.repo.splitGroups());
    if (people.isEmpty) {
      return const AssistantTurn(
        'Nobody owes you anything, and you owe nobody. All settled.',
        [],
      );
    }
    final owe = [
      for (final (m, v) in people)
        if (v > 0.005) '${m.name} owes you ${_money(v)}',
    ];
    final mine = [
      for (final (m, v) in people)
        if (v < -0.005) 'you owe ${m.name} ${_money(-v)}',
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
    return AssistantTurn(goalsAnswer(goals), const []);
  }

  final cardAsk = RegExp(
    r'(which|what|best) card (should i use |to use |do i use )?(at|for|on) (.+)$',
  ).firstMatch(t);
  if (cardAsk != null) {
    final where = cardAsk
        .group(4)!
        .replaceAll(RegExp(r'\b(today|now)\b'), '')
        .trim();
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
    final picks = await env.repo.bestCard(cat, 100);
    if (picks.isEmpty) {
      return const AssistantTurn(
        'Add your cards first, then I can compare them.',
        [],
      );
    }
    final p = picks.first;
    return AssistantTurn(
      'Use ${p.name} for ${cat.label.toLowerCase()}: about '
      '${p.ratePct.toStringAsFixed(1)}% back${p.hitsCap ? ' (it is near its monthly cap)' : ''}.'
      '${picks.length > 1 ? ' Next best: ${picks[1].name}, ${picks[1].ratePct.toStringAsFixed(1)}%.' : ''}',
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
    return AssistantTurn(utilisationAnswer(cards), const []);
  }

  // With mail (#502): each card's current statement balance, minimum and
  // due date as printed, and which statement it came from.
  if (env.mail != null && cardOweAsk.hasMatch(t)) {
    q.step('Looking at your cards');
    final cards = await env.repo.myCards();
    return cardsOweAnswer(cards, await q.mail(), q.now);
  }

  if (RegExp(
    r'\b(my cards|card due|cards due|when is my .*due|due date|what do i owe|how much do i owe|card bills?|card balances?|total (card )?balance)\b',
  ).hasMatch(t)) {
    q.step('Looking at your cards');
    final cards = await env.repo.myCards();
    if (cards.isEmpty)
      return const AssistantTurn('You have not added any cards yet.', []);
    final lines = [
      for (final c in cards)
        '${c.name} ••${c.last4}: owes ${_money(c.balance)}'
            '${c.hasDueDate ? ', due ${_date(c.dueDate)}' : ''}',
    ];
    final owed = cards.fold<double>(0, (a, c) => a + c.balance);
    return AssistantTurn(
      [
        if (cards.length > 1)
          'You owe ${_money(owed)} across ${cards.length} cards.',
        ...lines,
      ].join('\n'),
      const [],
    );
  }

  // "When is payday?": the date, how far away, and what is free until then.
  if (RegExp(
    r'\b(pay ?day|get paid|next salary|salary (day|date|come|coming))\b',
  ).hasMatch(t)) {
    q.step('Checking your pay cycle');
    final s = await env.repo.safeToSpend();
    final left = s.available > 0
        ? 'you have ${_money(s.available)} free after bills and card dues'
        : 'bills and card dues already take what is left';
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

  final recentAsk = RegExp(
    r'(last|latest|recent) (few )?(payments?|transactions?|spends?|purchases?)|what did i (buy|spend on)( today| recently| yesterday)?$',
  ).hasMatch(t);
  if (recentAsk) {
    q.step('Looking at your payments');
    final txs = (await q.recent(q.now.subtract(const Duration(days: 60))))
        .where(q.spend)
        .take(5)
        .toList();
    if (txs.isEmpty) return const AssistantTurn('No payments yet.', []);
    return AssistantTurn(
      [
        'Your last ${txs.length} payments:',
        for (final x in txs)
          '${_date(x.date)}  ${x.merchant}  ${_money(x.spendAmount)}',
      ].join('\n'),
      const [],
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
        '$name: ${_money(line.spent)} spent so far, ${o.daysLeft} days left. '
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
      return const AssistantTurn('No payments this month yet.', []);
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
          'Biggest payment: ${txs.first.merchant} ${_money(txs.first.spendAmount)} on ${_date(txs.first.date)}.',
      ].join(' '),
      const [],
      card: spendByCategoryCard(o.lines, q.now),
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
    return AssistantTurn(
      monthCompareAnswer(
        thisMonth: sum(start, today.add(const Duration(days: 1))),
        lastToSameDay: sum(lastStart, sameDay.isAfter(start) ? start : sameDay),
        lastWhole: sum(lastStart, start),
        days: into + 1,
      ),
      const [],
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
        'with ${o.daysLeft} days left.'
        '${over.isEmpty ? ' Every category is within budget.' : ' Over budget: ${over.take(3).map((l) => '${l.category.label} by ${_money(l.spent - l.planned)}').join(', ')}.'}',
        const [],
      );
    }
    final txs = (await q.recent(per.from))
        .where((x) => q.spend(x) && per.contains(x.date))
        .toList();
    if (target == null || target.isEmpty) {
      final total = txs.fold<double>(0, (s, x) => s + x.spendAmount);
      return AssistantTurn(
        'You spent ${_money(total)} ${per.label} across ${txs.length} payment${txs.length == 1 ? '' : 's'}.',
        const [],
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
      if (picked.length == 1) {
        return AssistantTurn(
          'You spent ${part(picked.first)} ${per.label}.',
          const [],
        );
      }
      final total = txs
          .where((x) => picked.any((c) => c.id == x.category.id))
          .fold<double>(0, (s, x) => s + x.spendAmount);
      return AssistantTurn(
        'You spent ${_money(total)} ${per.label}: ${part(picked[0])} and ${part(picked[1])}.',
        const [],
      );
    }
    return AssistantTurn(
      'I found no payments for "$target" ${per.label}.',
      const [],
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

/// A payment that comes off on a date: a card due or a subscription.
typedef DueItem = ({String what, double amount, DateTime on});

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
      ? ', about ${_money(left / daysLeft)} a day for the $daysLeft days left'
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
      ? ' Paying ${_money(over)} off ${top.what} would bring it under 30%, '
            'a common rule of thumb for card use.'
      : ' Every card is under 30%, a common rule of thumb for card use.';
  return [
    'You are using ${_money(used)} of ${_money(limit)} in limits '
        '(${pct(used, limit)}).$hint',
    for (final c in sorted)
      '${c.what}: ${_money(c.balance)} of ${_money(c.limit)} '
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

/// The due-soon answer as a structured card: date/logo/name/amount rows,
/// All + Due-this-week filters, summed total, provenance. Null when empty
/// (the plain sentence is clearer than an empty table).
AnswerCard? dueSoonCard(
  List<DueItem> items,
  DateTime now, {
  required int days,
  List<String> sources = const ['your cards', 'subscriptions'],
}) {
  final today = DateTime(now.year, now.month, now.day);
  final end = today.add(Duration(days: days));
  final soon = [
    for (final i in items)
      if (!i.on.isBefore(today) && !i.on.isAfter(end)) i,
  ]..sort((a, b) => a.on.compareTo(b.on));
  if (soon.isEmpty) return null;
  final sameDay = soon.every(
    (i) => i.on.day == soon.first.on.day && i.on.month == soon.first.on.month,
  );
  return AnswerCard(
    eyebrow:
        'DUE · ${today.day} ${_mon[today.month - 1].toUpperCase()} – ${end.day} ${_mon[end.month - 1].toUpperCase()}',
    headline: soon.length == 1
        ? '1 payment on ${_date(soon.first.on)}'
        : '${soon.length} payments${sameDay ? ', all on ${_date(soon.first.on)}' : ''}',
    rows: [
      for (final i in soon)
        AnswerRow(
          name: i.what,
          amountMinor: (i.amount * 100).round(),
          date: i.on,
          kind: i.what.contains('••')
              ? AnswerRowKind.bank
              : AnswerRowKind.merchant,
        ),
    ],
    provenance: provenanceLine(sources),
    asOf: now,
    filters: const [
      AnswerFilter('All', null),
      AnswerFilter('Due this week', 7),
    ],
    followUps: const [
      'Which subscriptions should I look at?',
      'What is my cashback so far?',
    ],
  );
}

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

/// Subscriptions as a structured card: merchant logo, monthly-equivalent
/// amount, next date, cadence + flags in the detail. Total is per month.
AnswerCard? subscriptionsCard(
  List<SubLine> subs,
  DateTime now, {
  Set<String> fromMail = const {},
}) {
  if (subs.isEmpty) return null;
  final sorted = [...subs]
    ..sort((a, b) => subMonthlyMinor(b).compareTo(subMonthlyMinor(a)));
  final flagged = subs.where((s) => s.flags.isNotEmpty).length;
  return AnswerCard(
    eyebrow: 'SUBSCRIPTIONS · PER MONTH',
    headline:
        '${subs.length} subscription${subs.length == 1 ? '' : 's'}'
        '${flagged > 0 ? ', $flagged to look at' : ''}',
    rows: [
      for (final s in sorted)
        AnswerRow(
          name: s.merchant,
          amountMinor: subMonthlyMinor(s),
          date: DateTime.tryParse(s.nextOn),
          detail:
              '${_money(s.amountMinor / 100)} ${s.cadence.replaceAll('_', ' ')}'
              '${s.flags.isEmpty ? '' : ' · ${s.flags.map(_flagWords).join(', ')}'}'
              '${fromMail.contains(s.key) ? ' · renewal email' : ''}',
        ),
    ],
    provenance: provenanceLine([
      'your detected subscriptions',
      if (fromMail.isNotEmpty) 'renewal emails',
    ]),
    asOf: now,
    filters: const [
      AnswerFilter('All', null),
      AnswerFilter('Due this week', 7),
      AnswerFilter('Due in 30 days', 30),
    ],
    followUps: const [
      'Which subscriptions should I look at?',
      'What is due this week?',
    ],
    totalLabel: 'Per month',
    rowNoun: 'subscription',
    confidence: 'Detected from your payments — check anything flagged',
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
  return AnswerCard(
    eyebrow: 'CASHBACK · THIS MONTH',
    headline: earning.length == 1
        ? 'All on ${earning.first.card.name}'
        : 'Across ${earning.length} cards',
    rows: [
      for (final s in earning)
        AnswerRow(
          name: '${s.card.name} ••${s.card.last4}',
          amountMinor: (s.rewards * 100).round(),
          kind: AnswerRowKind.bank,
          issuer: s.card.issuer,
          detail:
              'on ${_money(s.spend)} spent · ${s.count} payment${s.count == 1 ? '' : 's'}',
        ),
    ],
    provenance: 'From your card rates + payments · checked on this phone',
    asOf: now,
    followUps: const [
      'Which card should I use for groceries?',
      'What is due this week?',
    ],
    totalLabel: 'Earned',
    rowNoun: 'card',
    confidence: 'Estimate from your card rates and caps',
  );
}

/// Best-card picks as a card: bank rows ranked, amount = estimated back
/// per AED 100 so rows compare like for like; rate in the detail.
AnswerCard? bestCardCard(
  List<BestCardPick> picks,
  String categoryLabel,
  DateTime now,
) {
  final ranked = [
    for (final p in picks)
      if (p.ratePct > 0) p,
  ]..sort((a, b) => b.ratePct.compareTo(a.ratePct));
  if (ranked.isEmpty) return null;
  return AnswerCard(
    eyebrow: 'BEST CARD · ${categoryLabel.toUpperCase()}',
    headline: 'Use ${ranked.first.name}',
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
              '${p.verified ? ' · rate verified' : ''}',
        ),
    ],
    provenance: 'From your cards and their rates · checked on this phone',
    asOf: now,
    followUps: const ['What is my cashback so far?', 'What is due this week?'],
    totalLabel: 'Back per AED 100, best',
    rowNoun: 'card',
    sumRows: false,
    confidence: ranked.first.verified
        ? 'Rates verified against the card terms'
        : 'Estimate from saved card rates — caps can change it',
  );
}

/// Spend by category this month: biggest first, budget in the detail,
/// total summed from the rows shown.
AnswerCard? spendByCategoryCard(List<BudgetLine> lines, DateTime now) {
  final spent = [
    for (final l in lines)
      if (l.spent > 0) l,
  ]..sort((a, b) => b.spent.compareTo(a.spent));
  if (spent.isEmpty) return null;
  final shown = spent.take(6).toList();
  return AnswerCard(
    eyebrow: 'SPENDING · THIS MONTH',
    headline: 'Most went to ${shown.first.category.label}',
    rows: [
      for (final l in shown)
        AnswerRow(
          name: l.category.label,
          amountMinor: (l.spent * 100).round(),
          kind: AnswerRowKind.other,
          categoryId: l.category.id,
          detail: l.planned <= 0
              ? 'no budget set'
              : l.spent > l.planned
              ? 'over its ${_money(l.planned)} budget'
              : 'of ${_money(l.planned)} budget',
        ),
    ],
    provenance: 'From your payments this month · checked on this phone',
    asOf: now,
    followUps: const [
      'Compare this month to last month',
      'What is due this week?',
    ],
    totalLabel: shown.length < spent.length ? 'Top ${shown.length}' : 'Total',
    rowNoun: 'category',
  );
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

/// Benefits as a structured card: bank rows, soonest expiry first, the
/// trailing label carries the point ("3 left", "expires in 5d",
/// "4 per year") instead of a made-up AED figure. Null when empty (the
/// plain sentence is clearer). [BenefitKind.other] means "all benefits".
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
    if (capLeft != null) return '${_money(capLeft / 100)} cap left';
    final spendLeft = b.spendLeftMinor;
    if (spendLeft != null && spendLeft > 0 && b.kind != BenefitKind.cashback) {
      return '${_money(spendLeft / 100)} to unlock';
    }
    if (b.valueMinor != null && b.valueMinor! > 0) {
      return _money(b.valueMinor! / 100);
    }
    return 'ready';
  }

  return AnswerCard(
    eyebrow: expiringOnly
        ? 'BENEFITS · EXPIRING IN $expiringSoonDays DAYS'
        : all
        ? 'BENEFITS · YOUR CARDS'
        : 'BENEFITS · ${benefitKindTitle(kind).toUpperCase()}',
    headline: soon != null && soon <= 7
        ? 'Use it or lose it: ${live.first.title} '
              '${soon == 0
                  ? 'expires today'
                  : soon == 1
                  ? 'expires tomorrow'
                  : 'expires in $soon days'}'
              '${atRisk > 0 ? ' · at least AED ${(atRisk / 100).round()} at risk' : ''}'
        : '${live.length} ${all ? 'benefit' : benefitKindTitle(kind).toLowerCase()}'
              '${live.length == 1 ? '' : 's'} on your cards'
              '${live.length > shown.length ? ' · showing ${shown.length}' : ''}',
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
    provenance: 'From your Benefits wallet · checked on this phone',
    asOf: now,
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
    confidence: 'Catalog perks can change — stale ones say check your bank',
  );
}
