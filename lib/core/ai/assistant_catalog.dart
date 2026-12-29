/// Every tool the assistant has. Each one is a thing a person can do in Pulse.
/// Changes only ever become a confirmation (see `assistant_tools.dart`).
library;

import '../utils/plural.dart';
import '../source/payment_source.dart' show SourceBook;
import '../../data/local/splits_store.dart' show NewGroupMember;
import '../../data/models.dart';
import '../../data/splits_util.dart' show inGroupCurrency, paymentRate;
import '../engine/prices.dart' show bundledPriceBook;
import '../../data/rules.dart';
import '../../features/home/dashboard/dashboard_layout.dart' show DashKind;
import '../engine/card_choice.dart';
import 'ai_memory.dart';
import 'ask_currency.dart';
import 'assistant_services.dart';
import 'assistant_tools.dart';
import 'sms_fallback.dart';

class AssistantTool {
  const AssistantTool(
    this.name,
    this.group,
    this.description,
    this.args,
    this.run, {
    this.changes = false,
  });
  final String name;

  /// For the coverage list and the docs.
  final String group;
  final String description;

  /// `name`, or `name?` when optional, with a hint after a colon.
  final List<String> args;
  final bool changes;
  final Future<ToolResult> Function(Args a, AssistantEnv env) run;
}

/// Screens the assistant may open, by name. The app maps each to a route.
const assistantScreens = <String>[
  'home',
  'budget',
  'budget_setup',
  'budget_import',
  'categories',
  'rules',
  'activity',
  'review',
  'cards',
  'best_cards',
  'which_card',
  'splits',
  'wealth',
  'goals',
  'subscriptions',
  'reports',
  'remittances',
  'statements',
  'household',
  'family',
  'vault',
  'connections',
  'backup',
  'sync',
  'privacy',
  'ai',
  'plus',
  'settings',
];

// ---- lookups ----------------------------------------------------------------

/// A proposal or look-up amount in the home currency: "45.00 AED" as
/// always for AED, "₹1,23,456.00" for INR (#584).
String _amt(AssistantEnv e, double v) => askProposalAmount(v, e.home.code);

/// Card estimates and bank balances stay in their own currency, AED: the card
/// engines and the bank accounts work in it.
String _aedFixed(double v) => '${v.toStringAsFixed(2)} AED';

/// A payment in a proposal, in the currency it was charged in: "214.50 AED"
/// as always for a dirham payment, "₹450.00" for a rupee one (#584).
String _txAmount(Transaction t) {
  final paid = askPaid(t);
  return askProposalAmount(paid.amount, paid.currency);
}

String _clip(String s, [int n = 40]) =>
    s.length <= n ? s : '${s.substring(0, n)}…';

Future<SpendCategory> _category(AssistantEnv e, String name) async {
  final n = name.toLowerCase();
  for (final c in await e.repo.categories()) {
    if (c.label.toLowerCase() == n || c.id.toLowerCase() == n) return c;
  }
  throw ToolError(
    'no category "$name"; use list_categories or create_category',
  );
}

bool _pending(AssistantEnv e, String name) =>
    e.pendingCategories.contains(name.toLowerCase());

Future<Transaction> _tx(AssistantEnv e, String id) async {
  String? cursor;
  for (var i = 0; i < 12; i++) {
    final p = await e.repo.transactionsPage(cursor: cursor, limit: 100);
    for (final t in p.items) {
      if (t.id == id) return t;
    }
    cursor = p.nextCursor;
    if (cursor == null) break;
  }
  throw ToolError('no such transaction; use search_transactions');
}

T _one<T>(List<T> found, String what, String name, String Function(T) label) {
  if (found.isEmpty) throw ToolError('no $what "$name"');
  if (found.length > 1) {
    throw ToolError(
      'more than one $what matches "$name": ${found.take(5).map(label).join('; ')}',
    );
  }
  return found.first;
}

Future<CreditCard> _myCard(AssistantEnv e, String name) async {
  final n = name.toLowerCase();
  final all = await e.repo.myCards();
  final exact = all.where((c) => c.id == name).toList();
  if (exact.length == 1) return exact.first;
  return _one<CreditCard>(
    all
        .where(
          (c) =>
              c.name.toLowerCase().contains(n) ||
              '${c.issuer} ${c.name}'.toLowerCase().contains(n) ||
              c.last4 == name,
        )
        .toList(),
    'card of yours',
    name,
    (c) => '${c.issuer} ${c.name} ${c.last4}',
  );
}

Future<SplitGroup> _group(AssistantEnv e, String name) async {
  final n = name.toLowerCase();
  final all = await e.repo.splitGroups();
  return _one<SplitGroup>(
    all.where((g) => g.id == name || g.name.toLowerCase().contains(n)).toList(),
    'group',
    name,
    (g) => g.name,
  );
}

Future<Asset> _asset(AssistantEnv e, String name) async {
  final n = name.toLowerCase();
  final all = (await e.repo.assets()).where((a) => a.editable).toList();
  return _one<Asset>(
    all.where((a) => a.id == name || a.name.toLowerCase().contains(n)).toList(),
    'editable asset',
    name,
    (a) => a.name,
  );
}

T _enum<T extends Enum>(List<T> values, String raw, String what) {
  final r = raw.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  for (final v in values) {
    if (v.name.toLowerCase() == r) return v;
  }
  throw ToolError(
    '$what must be one of ${values.map((v) => v.name).join(', ')}',
  );
}

String _minor(int v) => (v / 100).toStringAsFixed(v % 100 == 0 ? 0 : 2);

String _ruleLine(InvestRuleLine r) =>
    '${r.symbol} ${_minor(r.amountMinor)} ${r.currency} ${r.frequency} on day ${r.day}${r.active ? '' : ' (paused)'}${r.nextOn == null ? '' : ', next ${r.nextOn}'}';

T _oneOf<T>(
  List<T> all,
  String what,
  String name,
  String Function(T) label,
  bool Function(T) matches,
) {
  final found = all.where(matches).toList();
  return _one<T>(found, what, name, label);
}

Future<InvestRuleLine> _investRule(AssistantEnv e, String name) async {
  final n = name.toLowerCase();
  return _oneOf<InvestRuleLine>(
    await e.services.investRules(),
    'investing plan',
    name,
    (r) => r.symbol,
    (r) => r.id == name || r.symbol.toLowerCase() == n,
  );
}

Future<PendingBuyLine> _pendingBuy(AssistantEnv e, String name) async {
  final n = name.toLowerCase();
  return _oneOf<PendingBuyLine>(
    await e.services.pendingBuys(),
    'waiting buy',
    name,
    (b) => '${b.symbol} ${b.due}',
    (b) => b.id == name || b.symbol.toLowerCase() == n,
  );
}

Future<DashboardLine> _dashboard(AssistantEnv e, String name) async {
  final n = name.toLowerCase();
  return _oneOf<DashboardLine>(
    await e.services.dashboards(),
    'dashboard',
    name,
    (d) => d.name,
    (d) => d.id == name || d.name.toLowerCase() == n,
  );
}

DashKind _kind(String raw) {
  final r = raw.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  for (final k in DashKind.values) {
    if (k.key.replaceAll('_', '') == r ||
        k.label.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '') == r) {
      return k;
    }
  }
  throw ToolError(
    'unknown widget; choose from ${DashKind.values.map((k) => k.key).join(', ')}',
  );
}

// ---- the tools --------------------------------------------------------------

final List<AssistantTool> assistantTools = [
  // Look things up -------------------------------------------------------
  AssistantTool(
    'search_transactions',
    'transactions',
    'Find transactions by merchant or category text.',
    ['text?', 'limit?'],
    (a, e) async {
      final q = (a.optStr('text') ?? '').toLowerCase();
      final limit = (a.optInt('limit', min: 1, max: 15) ?? 8);
      final out = <Transaction>[];
      String? cursor;
      for (var i = 0; i < 6 && out.length < limit; i++) {
        final p = await e.repo.transactionsPage(cursor: cursor, limit: 100);
        for (final t in p.items) {
          if (q.isEmpty ||
              t.merchant.toLowerCase().contains(q) ||
              t.category.label.toLowerCase().contains(q)) {
            out.add(t);
            if (out.length >= limit) break;
          }
        }
        cursor = p.nextCursor;
        if (cursor == null) break;
      }
      if (out.isEmpty) return const ReadResult('no matches');
      // Paid with: the one resolver the screens use (#512).
      SourceBook? sources;
      try {
        sources = await e.services.paymentSources();
      } on Object {
        sources = null;
      }
      String paid(Transaction t) {
        final s = sources?.ofTx(t);
        return s == null || s.unknown ? '' : ', paid_with:"${_clip(s.label)}"';
      }

      return ReadResult(
        out
            .map(
              (t) =>
                  '{id:${t.id}, merchant:"${_clip(t.merchant)}", amount:${askPaid(t).amount.toStringAsFixed(2)}${askPaid(t).currency == e.home.code ? '' : ', currency:${askPaid(t).currency}'}, category:"${t.category.label}", date:${t.date.toIso8601String().substring(0, 10)}${paid(t)}}',
            )
            .join('; '),
      );
    },
  ),
  AssistantTool(
    'list_categories',
    'categories',
    'List every category.',
    [],
    (a, e) async =>
        ReadResult((await e.repo.categories()).map((c) => c.label).join(', ')),
  ),
  AssistantTool(
    'list_budgets',
    'budgets',
    'This month: planned and spent per category.',
    [],
    (a, e) async {
      final o = await e.repo.budgetOverview();
      return ReadResult(
        'spent ${_amt(e, o.spent)} of ${_amt(e, o.planned)}, ${counted(o.daysLeft, 'day')} left. ${o.lines.map((l) => '${l.category.label} ${l.spent.toStringAsFixed(0)}/${l.planned.toStringAsFixed(0)}').join(', ')}',
      );
    },
  ),
  AssistantTool(
    'safe_to_spend',
    'budgets',
    'How much is safe to spend today and until payday.',
    [],
    (a, e) async {
      final s = await e.safeToSpend();
      if (!s.known) {
        return const ReadResult(
          'not known yet: no bank balance and no budget entered',
        );
      }
      return ReadResult(
        'today ${_amt(e, s.today)}, available ${_amt(e, s.available)}, ${counted(s.daysLeft, 'day')} left',
      );
    },
  ),
  AssistantTool(
    'list_cards',
    'cards',
    'The cards in the wallet with limit and due date.',
    [],
    (a, e) async {
      final c = await e.repo.myCards();
      if (c.isEmpty) return const ReadResult('no cards yet');
      return ReadResult(
        c
            .map(
              (x) =>
                  '${x.issuer} ${x.name} ending ${x.last4}, limit ${x.limit.toStringAsFixed(0)}, owed ${x.balance.toStringAsFixed(0)}${', due ${x.dueDate.toIso8601String().substring(0, 10)}'}',
            )
            .join('; '),
      );
    },
  ),
  AssistantTool(
    'find_card_in_catalog',
    'cards',
    'Search the card catalog by issuer or name.',
    ['text'],
    (a, e) async {
      final q = a.str('text').toLowerCase();
      final hits = (await e.repo.cardCatalog())
          .where((c) => '${c.issuer} ${c.name}'.toLowerCase().contains(q))
          .take(8)
          .toList();
      return ReadResult(
        hits.isEmpty
            ? 'no catalog card matches'
            : hits.map((c) => '${c.issuer} ${c.name}').join('; '),
      );
    },
  ),
  AssistantTool(
    'best_card_for',
    'cards',
    'Which of your cards earns most on a purchase.',
    ['category', 'amount'],
    (a, e) async {
      final cat = await _category(e, a.str('category'));
      if (!isCardPurchase(category: cat.id)) {
        return const ReadResult(
          'not a purchase: no card or cashback applies to transfers, savings '
          'or fees',
        );
      }
      final picks = await e.repo.bestCard(cat, a.number('amount'));
      if (picks.isEmpty) return const ReadResult('no card to recommend');
      return ReadResult(
        picks
            .take(3)
            .map(
              (p) =>
                  '${p.name} ${p.ratePct.toStringAsFixed(1)}% (about ${_aedFixed(p.estimate)})${p.hitsCap ? ', hits its cap' : ''}'
                  '${p.earnsNow ? '' : ', ${p.minNote}'}',
            )
            .join('; '),
      );
    },
  ),
  AssistantTool(
    'list_accounts',
    'wealth',
    'Bank accounts, wallets and cash with balances.',
    [],
    (a, e) async => ReadResult(
      (await e.repo.bankAccounts())
          // In each account's own currency (#632).
          .map((b) => '${b.label} ${askMoney(b.balance, currency: b.currency)}')
          .join('; '),
    ),
  ),
  AssistantTool(
    'list_assets',
    'wealth',
    'Assets and liabilities, and net worth.',
    [],
    (a, e) async {
      final nw = await e.repo.netWorth();
      final assets = await e.repo.assets();
      return ReadResult(
        'net worth ${_amt(e, nw.total)}. ${assets.map((x) => '${x.name} (${x.kind.label}) ${x.value.toStringAsFixed(0)}${x.editable ? '' : ' [managed elsewhere]'}').join('; ')}',
      );
    },
  ),
  AssistantTool(
    'list_split_groups',
    'splits',
    'Split groups with their members.',
    [],
    (a, e) async {
      final g = await e.repo.splitGroups();
      if (g.isEmpty) return const ReadResult('no groups yet');
      return ReadResult(
        g
            .map((x) => '${x.name}: ${x.members.map((m) => m.name).join(', ')}')
            .join('; '),
      );
    },
  ),
  AssistantTool('list_rules', 'rules', 'Automation rules.', [], (a, e) async {
    final r = await e.repo.rules();
    if (r.isEmpty) return const ReadResult('no rules yet');
    return ReadResult(
      r
          .map(
            (x) =>
                '{id:${x.id}} ${x.field.label} ${x.op.label} "${x.value}" -> ${x.action.label}${x.category == null ? '' : ' ${x.category!.label}'}',
          )
          .join('; '),
    );
  }),
  AssistantTool(
    'check_sms',
    'bank texts',
    'Show how Pulse reads a bank message right now.',
    ['text'],
    (a, e) async {
      final p = e.registry.parse(a.str('text', max: 600));
      if (p == null) return const ReadResult('rules cannot read this message');
      return ReadResult(
        'read as ${p.direction.name} ${(p.amountMinor / 100).toStringAsFixed(2)} ${p.currency} merchant=${p.merchantRaw} card=${p.last4}',
      );
    },
  ),
  AssistantTool(
    'open_screen',
    'navigation',
    'Open a screen: ${assistantScreens.join(', ')}.',
    ['screen'],
    (a, e) async {
      final s = a.str('screen').toLowerCase().replaceAll(' ', '_');
      if (!assistantScreens.contains(s)) {
        throw ToolError(
          'unknown screen; choose from ${assistantScreens.join(', ')}',
        );
      }
      e.navigate(s);
      return ReadResult('opened $s');
    },
  ),

  // Transactions ---------------------------------------------------------
  AssistantTool(
    'add_transaction',
    'transactions',
    'Add a payment by hand.',
    [
      'merchant',
      'amount',
      'category',
      'note?',
      'date?',
      'account_id?',
      'card_label?',
      'currency?',
    ],
    (a, e) async {
      final merchant = a.str('merchant');
      final amount = a.number('amount');
      if (amount <= 0) throw ToolError('amount must be above zero');
      // AED or INR, when the payment was said in one (#633); absent is the
      // home currency.
      final home = e.home.code;
      final ccy = a.optStr('currency')?.trim().toUpperCase() ?? home;
      if (ccy != 'AED' && ccy != 'INR') {
        throw ToolError('currency must be AED or INR');
      }
      final catName = a.str('category');
      final cat = _pending(e, catName) ? null : await _category(e, catName);
      // Optional yyyy-mm-dd the payment was made on (e.g. "yesterday");
      // absent means today. A future date is a misread, not a payment.
      DateTime? date;
      final dateText = a.optStr('date');
      if (dateText != null) {
        date = DateTime.tryParse(dateText);
        if (date == null) throw ToolError('date must be yyyy-mm-dd');
        final today = DateTime.now();
        if (date.isAfter(DateTime(today.year, today.month, today.day + 1))) {
          throw ToolError('date is in the future');
        }
        date = DateTime(date.year, date.month, date.day, 12);
      }
      final note = a.optStr('note');
      // The card it was paid with, when one was said ("on my Mashreq
      // card"); absent saves as cash, as before.
      final accountId = a.optStr('account_id');
      final cardLabel = a.optStr('card_label');
      final when = date == null
          ? ''
          : ' on ${date.toIso8601String().substring(0, 10)}';
      // In another currency than the home one: what it counts as in the
      // totals, so both figures are seen before it is added.
      String about = '';
      if (ccy != home) {
        final rate = e.money?.book.fxTo(ccy, home);
        about = rate == null
            ? ', listed but not added into your $home totals until there is '
                  'a $ccy rate'
            : ', about ${askProposalAmount(amount * rate, home)} at '
                  'today\'s rate';
      }
      return ChangeResult(
        'Add ${askProposalAmount(amount, ccy)} at "$merchant" under '
        '$catName$when'
        '${cardLabel == null ? '' : ' on $cardLabel'}$about'
        '${note == null ? '' : ' ($note)'}',
        () async => e.repo.addManualTransaction(
          merchant: merchant,
          amount: amount,
          category: cat ?? await _category(e, catName),
          date: date,
          note: note,
          accountId: accountId,
          currency: ccy == home ? null : ccy,
        ),
      );
    },
    changes: true,
  ),
  AssistantTool(
    'move_transaction',
    'transactions',
    'Move a transaction to another category (it may be one created in this same turn).',
    ['transaction_id', 'category'],
    (a, e) async {
      final t = await _tx(e, a.str('transaction_id'));
      final target = a.str('category');
      if (!_pending(e, target)) await _category(e, target);
      return ChangeResult(
        'Move "${_clip(t.merchant)}" (${_txAmount(t)}) from ${t.category.label} to $target',
        () async => e.repo.recategorise(t.id, await _category(e, target)),
      );
    },
    changes: true,
  ),
  AssistantTool(
    'set_transaction_note',
    'transactions',
    'Set or clear the note on a transaction.',
    ['transaction_id', 'note'],
    (a, e) async {
      final t = await _tx(e, a.str('transaction_id'));
      final note = a.optStr('note');
      if ((note ?? '').length > 300) throw ToolError('note too long');
      return ChangeResult(
        note == null
            ? 'Clear the note on "${_clip(t.merchant)}"'
            : 'Set the note on "${_clip(t.merchant)}" to "$note"',
        () => e.repo.setTransactionNote(t.id, note),
      );
    },
    changes: true,
  ),
  AssistantTool(
    'delete_transaction',
    'transactions',
    'Remove a transaction from every total.',
    ['transaction_id'],
    (a, e) async {
      final t = await _tx(e, a.str('transaction_id'));
      return ChangeResult(
        'Delete "${_clip(t.merchant)}" (${_txAmount(t)}, ${t.date.toIso8601String().substring(0, 10)})',
        () => e.repo.deleteTransaction(t.id),
      );
    },
    changes: true,
  ),
  AssistantTool(
    'mark_reviewed',
    'transactions',
    'Mark a transaction reviewed (or not).',
    ['transaction_id', 'reviewed?'],
    (a, e) async {
      final t = await _tx(e, a.str('transaction_id'));
      final v = a.optBool('reviewed') ?? true;
      return ChangeResult(
        '${v ? 'Mark' : 'Unmark'} "${_clip(t.merchant)}" as reviewed',
        () => e.repo.setReviewed([t.id], v),
      );
    },
    changes: true,
  ),
  AssistantTool(
    'resolve_transfer',
    'transactions',
    'Say whether a flagged line is money moving between your own accounts.',
    ['transaction_id', 'is_transfer'],
    (a, e) async {
      final t = await _tx(e, a.str('transaction_id'));
      final v =
          a.optBool('is_transfer') ?? (throw ToolError('missing is_transfer'));
      return ChangeResult(
        v
            ? '"${_clip(t.merchant)}" is a transfer between my own accounts (not spending)'
            : '"${_clip(t.merchant)}" counts as spending',
        () => e.repo.resolveTransfer(t.id, isTransfer: v),
      );
    },
    changes: true,
  ),
  AssistantTool(
    'split_transaction',
    'splits',
    'Split a payment you made with a group, equally.',
    ['transaction_id', 'group'],
    (a, e) async {
      final t = await _tx(e, a.str('transaction_id'));
      final g = await _group(e, a.str('group'));
      // The group may be kept in another currency than the payment (#632):
      // converted at the payment's own rate, else today's.
      final rate = paymentRate(
        t,
        t.currency,
        g.currency,
        (e.money?.book ?? bundledPriceBook()).fxTo,
      );
      if (rate == null) {
        throw ToolError(
          'no rate from ${t.currency} to ${g.currency} yet for ${g.name}',
        );
      }
      return ChangeResult(
        'Split "${_clip(t.merchant)}" (${_txAmount(t)}) equally with ${g.name}: ${g.members.map((m) => m.name).join(', ')}',
        () async {
          await e.repo.addSplitExpense(
            g.id,
            inGroupCurrency(
              SplitExpense(
                id: 'new${DateTime.now().microsecondsSinceEpoch}',
                title: t.merchant,
                paidBy: 'me',
                amount: t.amount,
                participants: [for (final m in g.members) m.id],
                date: t.date,
                transactionId: t.id,
              ),
              from: t.currency,
              to: g.currency,
              rate: rate,
            ),
          );
        },
      );
    },
    changes: true,
  ),

  // Categories, budgets, rules -------------------------------------------
  AssistantTool(
    'create_category',
    'categories',
    'Add a new category.',
    ['name', 'kind?: expense or income'],
    (a, e) async {
      final name = a.str('name', max: 40);
      final cats = await e.repo.categories();
      if (cats.any((c) => c.label.toLowerCase() == name.toLowerCase()) ||
          _pending(e, name)) {
        throw ToolError('category already exists');
      }
      final kind = (a.optStr('kind') ?? 'expense').toLowerCase() == 'income'
          ? CategoryKind.income
          : CategoryKind.expense;
      e.pendingCategories.add(name.toLowerCase());
      return ChangeResult('Add a new ${kind.name} category "$name"', () async {
        await e.repo.createCategory(name: name, kind: kind);
      });
    },
    changes: true,
  ),
  AssistantTool(
    'set_budget',
    'budgets',
    'Set a monthly budget for a category.',
    ['category', 'monthly'],
    (a, e) async {
      final name = a.str('category');
      final m = a.number('monthly');
      if (m < 0) throw ToolError('monthly must not be negative');
      // A category proposed earlier in the same turn exists once applied.
      if (_pending(e, name)) {
        return ChangeResult(
          'Set the $name budget to ${askProposalWhole(m, e.home.code)} a month',
          () async => e.repo.setBudget(await _category(e, name), m),
        );
      }
      final c = await _category(e, name);
      return ChangeResult(
        'Set the ${c.label} budget to ${askProposalWhole(m, e.home.code)} a month',
        () => e.repo.setBudget(c, m),
      );
    },
    changes: true,
  ),
  AssistantTool(
    'create_rule',
    'rules',
    'Rule: when a merchant contains some text, set its category, rename it, or exclude it from the budget.',
    [
      'merchant_contains',
      'action: category | rename | exclude',
      'category?',
      'rename_to?',
    ],
    (a, e) async {
      final text = a.str('merchant_contains', max: 60);
      final act = (a.str('action')).toLowerCase();
      late final RuleAction action;
      SpendCategory? cat;
      String? rename;
      switch (act) {
        case 'category' || 'set_category':
          action = RuleAction.setCategory;
          cat = await _category(e, a.str('category'));
        case 'rename':
          action = RuleAction.rename;
          rename = a.str('rename_to', max: 60);
        case 'exclude':
          action = RuleAction.exclude;
        default:
          throw ToolError('action must be category, rename or exclude');
      }
      final rule = AutomationRule(
        id: '',
        field: RuleField.merchant,
        op: RuleOperator.contains,
        value: text,
        action: action,
        category: cat,
        renameTo: rename,
      );
      final preview = await e.repo.previewRule(rule);
      final what = switch (action) {
        RuleAction.setCategory => 'put them in ${cat!.label}',
        RuleAction.rename => 'rename them to "$rename"',
        RuleAction.exclude => 'leave them out of the budget',
      };
      return ChangeResult(
        'Rule: payments with "$text" in the merchant name: $what.${preview == null ? '' : ' Matches ${preview.matched} past payments, changes ${preview.wouldChange}.'}',
        () async {
          await e.repo.saveRule(rule);
        },
      );
    },
    changes: true,
  ),
  AssistantTool(
    'delete_rule',
    'rules',
    'Delete an automation rule.',
    ['rule_id'],
    (a, e) async {
      final id = a.str('rule_id');
      final r = (await e.repo.rules()).where((x) => x.id == id).firstOrNull;
      if (r == null) throw ToolError('no such rule; use list_rules');
      return ChangeResult(
        'Delete the rule "${r.field.label} ${r.op.label} ${r.value}"',
        () => e.repo.deleteRule(id),
      );
    },
    changes: true,
  ),

  // Cards ----------------------------------------------------------------
  AssistantTool(
    'add_card',
    'cards',
    'Add a card from the catalog to the wallet.',
    ['card: issuer and name', 'last4', 'limit?', 'statement_day?', 'due_day?'],
    (a, e) async {
      final q = a.str('card').toLowerCase();
      final catalog = await e.repo.cardCatalog();
      final c = _one(
        catalog
            .where((x) => '${x.issuer} ${x.name}'.toLowerCase().contains(q))
            .toList(),
        'catalog card',
        a.str('card'),
        (x) => '${x.issuer} ${x.name}',
      );
      final last4 = a.str('last4');
      if (!RegExp(r'^\d{4}$').hasMatch(last4))
        throw ToolError('last4 must be 4 digits');
      final limit = a.optNum('limit');
      final st = a.optInt('statement_day');
      final due = a.optInt('due_day');
      return ChangeResult(
        'Add ${c.issuer} ${c.name} ending $last4${limit == null ? '' : ', limit ${limit.toStringAsFixed(0)}'}${due == null ? '' : ', due on day $due'}',
        () async {
          await e.repo.addCard(
            catalogId: c.id,
            last4: last4,
            limit: limit,
            statementDay: st,
            dueDay: due,
          );
        },
      );
    },
    changes: true,
  ),
  AssistantTool(
    'update_card',
    'cards',
    'Change a card\'s limit, statement day, due day or last four digits.',
    ['card', 'limit?', 'statement_day?', 'due_day?', 'last4?'],
    (a, e) async {
      final c = await _myCard(e, a.str('card'));
      final limit = a.optNum('limit');
      final st = a.optInt('statement_day');
      final due = a.optInt('due_day');
      final last4 = a.optStr('last4');
      if (last4 != null && !RegExp(r'^\d{4}$').hasMatch(last4)) {
        throw ToolError('last4 must be 4 digits');
      }
      if (limit == null && st == null && due == null && last4 == null) {
        throw ToolError('nothing to change');
      }
      return ChangeResult(
        'Update ${c.issuer} ${c.name}:${limit == null ? '' : ' limit ${limit.toStringAsFixed(0)}'}${st == null ? '' : ' statement day $st'}${due == null ? '' : ' due day $due'}${last4 == null ? '' : ' digits $last4'}',
        () => e.repo.updateCardDetails(
          c.id,
          last4: last4,
          limit: limit,
          statementDay: st,
          dueDay: due,
        ),
      );
    },
    changes: true,
  ),
  AssistantTool(
    'remove_card',
    'cards',
    'Remove a card from the wallet (its payments stay).',
    ['card'],
    (a, e) async {
      final c = await _myCard(e, a.str('card'));
      return ChangeResult(
        'Remove ${c.issuer} ${c.name} ending ${c.last4} from the wallet',
        () => e.repo.removeCard(c.id),
      );
    },
    changes: true,
  ),
  AssistantTool(
    'add_custom_card',
    'cards',
    'Add a card the catalog does not list.',
    ['issuer', 'name'],
    (a, e) async {
      final issuer = a.str('issuer', max: 40);
      final name = a.str('name', max: 40);
      return ChangeResult(
        'Create the card "$issuer $name" (rewards will not be tracked)',
        () async {
          await e.repo.addCustomCatalogCard(issuer: issuer, name: name);
        },
      );
    },
    changes: true,
  ),

  // Accounts and assets --------------------------------------------------
  AssistantTool(
    'add_bank_account',
    'wealth',
    'Add a bank account, wallet or cash pot.',
    [
      'bank',
      'name',
      'kind: current, savings, wallet or cash',
      'balance?',
      'last4?',
    ],
    (a, e) async {
      final bank = a.str('bank', max: 40);
      final name = a.str('name', max: 40);
      final kind = _enum(BankAccountKind.values, a.str('kind'), 'kind');
      final bal = a.optNum('balance') ?? 0;
      return ChangeResult(
        'Add the ${kind.label.toLowerCase()} account "$bank $name" with ${_aedFixed(bal)}',
        () async {
          await e.repo.addBankAccount(
            bank: bank,
            name: name,
            kind: kind,
            last4: a.optStr('last4'),
            balance: bal,
          );
        },
      );
    },
    changes: true,
  ),
  AssistantTool(
    'add_asset',
    'wealth',
    'Add something you own or owe.',
    [
      'name',
      'kind: cash, fixedDeposit, stocks, funds, gold, realEstate, liability or other',
      'value',
    ],
    (a, e) async {
      final name = a.str('name', max: 60);
      final kind = _enum(AssetKind.values, a.str('kind'), 'kind');
      final value = a.number('value');
      if (value < 0) throw ToolError('value must not be negative');
      return ChangeResult(
        'Add ${kind.label.toLowerCase()}: "$name" worth ${_amt(e, value)}',
        () async {
          // Typed in the home currency (#584); AED as before.
          await e.repo.addAsset(
            name: name,
            kind: kind,
            value: value,
            currency: e.home.code,
          );
        },
      );
    },
    changes: true,
  ),
  AssistantTool(
    'update_asset',
    'wealth',
    'Rename an asset you typed in, or change its value.',
    ['asset', 'name?', 'value?'],
    (a, e) async {
      final x = await _asset(e, a.str('asset'));
      final name = a.optStr('name') ?? x.name;
      final typed = a.optNum('value');
      final value = typed ?? x.value;
      // A new value is in the home currency. With none, the asset keeps the
      // amount and currency it was saved in (#584), not a converted copy.
      final keep = typed == null && x.originalMinor != null;
      return ChangeResult(
        'Update "${x.name}": name "$name", value ${_amt(e, value)}',
        () => e.repo.updateAsset(
          x.id,
          name: name,
          value: keep ? x.originalMinor! / 100 : value,
          currency: keep ? (x.originalCurrency ?? e.home.code) : e.home.code,
        ),
      );
    },
    changes: true,
  ),
  AssistantTool(
    'delete_asset',
    'wealth',
    'Delete an asset you typed in.',
    ['asset'],
    (a, e) async {
      final x = await _asset(e, a.str('asset'));
      return ChangeResult(
        'Delete "${x.name}" (${_amt(e, x.value)})',
        () => e.repo.deleteAsset(x.id),
      );
    },
    changes: true,
  ),

  // Splits ---------------------------------------------------------------
  AssistantTool(
    'create_split_group',
    'splits',
    'Create a group to split costs, with member names.',
    ['name', 'members: list of names'],
    (a, e) async {
      final name = a.str('name', max: 40);
      final members = a.list('members');
      if (members.isEmpty) throw ToolError('add at least one member name');
      return ChangeResult(
        'Create the group "$name" with you and ${members.join(', ')}',
        () async {
          await e.repo.createSplitGroup(
            name: name,
            members: [for (final m in members) NewGroupMember(name: m)],
          );
        },
      );
    },
    changes: true,
  ),
  AssistantTool(
    'add_group_member',
    'splits',
    'Add a person to a split group.',
    ['group', 'name'],
    (a, e) async {
      final g = await _group(e, a.str('group'));
      final name = a.str('name', max: 40);
      return ChangeResult('Add $name to ${g.name}', () async {
        await e.repo.addMember(g.id, name: name);
      });
    },
    changes: true,
  ),
  AssistantTool(
    'add_split_expense',
    'splits',
    'Record a shared cost in a group, split equally between everyone (or the listed people). The amount is in the group\'s own currency.',
    [
      'group',
      'title',
      'amount',
      'paid_by?: member name, default you',
      'with?: list of names',
    ],
    (a, e) async {
      final g = await _group(e, a.str('group'));
      final amount = a.number('amount');
      if (amount <= 0) throw ToolError('amount must be above zero');
      Member byName(String n) => _one(
        g.members
            .where((m) => m.name.toLowerCase() == n.toLowerCase() || m.id == n)
            .toList(),
        'member',
        n,
        (m) => m.name,
      );
      final payer = a.optStr('paid_by');
      final paidBy =
          payer == null ||
              payer.toLowerCase() == 'me' ||
              payer.toLowerCase() == 'you'
          ? 'me'
          : byName(payer).id;
      final withNames = a.list('with');
      final people = withNames.isEmpty
          ? g.members
          : [for (final n in withNames) byName(n)];
      final title = a.str('title', max: 60);
      return ChangeResult(
        'In ${g.name}: "$title" ${askMoney(amount, currency: g.currency)}, paid by ${paidBy == 'me' ? 'you' : g.member(paidBy)?.name}, split equally between ${people.map((m) => m.name).join(', ')}',
        () async {
          await e.repo.addSplitExpense(
            g.id,
            SplitExpense(
              id: 'new${DateTime.now().microsecondsSinceEpoch}',
              title: title,
              paidBy: paidBy,
              amount: amount,
              participants: [for (final m in people) m.id],
              date: DateTime.now(),
            ),
          );
        },
      );
    },
    changes: true,
  ),

  // Subscriptions --------------------------------------------------------
  AssistantTool(
    'list_subscriptions',
    'subscriptions',
    'Detected subscriptions with cost, next renewal and anything to look at.',
    [],
    (a, e) async {
      final l = await e.services.subscriptions();
      if (l.isEmpty) return const ReadResult('no subscriptions detected');
      return ReadResult(
        l
            .map(
              (s) =>
                  // In the home currency, like the Subscriptions screen
                  // (#583, #634), so the reply never labels it AED.
                  '${s.merchant} ${_minor(s.amountMinor)} $askCurrency ${s.cadence}, next ${s.nextOn}${s.flags.isEmpty ? '' : ' [${s.flags.join(', ')}]'}${s.confirmed ? ' (confirmed)' : ''}',
            )
            .join('; '),
      );
    },
  ),
  AssistantTool(
    'set_subscription',
    'subscriptions',
    'Confirm a subscription, ignore it (not a subscription), or clear that choice.',
    ['name', 'status: confirmed | ignored | clear'],
    (a, e) async {
      final name = a.str('name').toLowerCase();
      final s = _oneOf<SubLine>(
        await e.services.subscriptions(),
        'subscription',
        a.str('name'),
        (x) => x.merchant,
        (x) =>
            x.key == a.str('name') || x.merchant.toLowerCase().contains(name),
      );
      final status = a.str('status').toLowerCase();
      if (!const {'confirmed', 'ignored', 'clear'}.contains(status)) {
        throw ToolError('status must be confirmed, ignored or clear');
      }
      final verb = switch (status) {
        'confirmed' => 'Confirm ${s.merchant} as a subscription',
        'ignored' => 'Stop treating ${s.merchant} as a subscription',
        _ => 'Clear your choice for ${s.merchant}',
      };
      return ChangeResult(
        verb,
        () => e.services.setSubscription(
          s.key,
          s.merchant,
          status == 'clear' ? null : status,
        ),
      );
    },
    changes: true,
  ),

  // Investing rules and planned buys --------------------------------------
  AssistantTool(
    'list_invest_rules',
    'investing',
    'Recurring investing plans (for example a monthly buy of a stock or fund).',
    [],
    (a, e) async {
      final l = await e.services.investRules();
      if (l.isEmpty) return const ReadResult('no investing plans yet');
      return ReadResult(l.map(_ruleLine).join('; '));
    },
  ),
  AssistantTool(
    'add_invest_rule',
    'investing',
    'Plan a recurring buy, like 200 USD of VOO on the 5th of every month.',
    [
      'symbol',
      'amount',
      'currency?: default USD',
      'frequency?: monthly | weekly',
      'day?: day of month, or weekday 1=Mon..7=Sun',
    ],
    (a, e) async {
      final symbol = a.str('symbol', max: 12).toUpperCase();
      final amount = a.number('amount');
      if (amount <= 0) throw ToolError('amount must be above zero');
      final ccy = (a.optStr('currency') ?? 'USD').toUpperCase();
      final freq = (a.optStr('frequency') ?? 'monthly').toLowerCase();
      if (freq != 'monthly' && freq != 'weekly') {
        throw ToolError('frequency must be monthly or weekly');
      }
      final day = a.optInt('day', max: freq == 'weekly' ? 7 : 31) ?? 1;
      return ChangeResult(
        'Plan to buy ${amount.toStringAsFixed(0)} $ccy of $symbol every ${freq == 'weekly' ? 'week' : 'month'} (day $day)',
        () => e.services.addInvestRule(
          symbol: symbol,
          amountMinor: (amount * 100).round(),
          currency: ccy,
          frequency: freq,
          day: day,
        ),
      );
    },
    changes: true,
  ),
  AssistantTool(
    'update_invest_rule',
    'investing',
    'Change an investing plan: amount, day, frequency, or pause/resume it.',
    ['plan: symbol', 'amount?', 'day?', 'frequency?', 'active?: true|false'],
    (a, e) async {
      final r = await _investRule(e, a.str('plan'));
      final amount = a.optNum('amount');
      final freq = a.optStr('frequency')?.toLowerCase();
      if (freq != null && freq != 'monthly' && freq != 'weekly') {
        throw ToolError('frequency must be monthly or weekly');
      }
      final day = a.optInt(
        'day',
        max: (freq ?? r.frequency) == 'weekly' ? 7 : 31,
      );
      final active = a.optBool('active');
      if (amount == null && freq == null && day == null && active == null) {
        throw ToolError('nothing to change');
      }
      if (amount != null && amount <= 0) {
        throw ToolError('amount must be above zero');
      }
      final parts = [
        if (amount != null) 'amount ${amount.toStringAsFixed(0)} ${r.currency}',
        if (day != null) 'day $day',
        ?freq,
        if (active != null) active ? 'resume' : 'pause',
      ];
      return ChangeResult(
        'Change the ${r.symbol} plan: ${parts.join(', ')}',
        () => e.services.updateInvestRule(
          r.id,
          amountMinor: amount == null ? null : (amount * 100).round(),
          day: day,
          frequency: freq,
          active: active,
        ),
      );
    },
    changes: true,
  ),
  AssistantTool(
    'delete_invest_rule',
    'investing',
    'Delete an investing plan (past buys stay).',
    ['plan: symbol'],
    (a, e) async {
      final r = await _investRule(e, a.str('plan'));
      return ChangeResult(
        'Delete the ${_ruleLine(r)} plan',
        () => e.services.deleteInvestRule(r.id),
      );
    },
    changes: true,
  ),
  AssistantTool(
    'list_pending_buys',
    'investing',
    'Planned buys that are due and waiting for you to confirm.',
    [],
    (a, e) async {
      final l = await e.services.pendingBuys();
      if (l.isEmpty) return const ReadResult('no buys waiting');
      return ReadResult(
        l
            .map(
              (b) =>
                  '${b.symbol} ${_minor(b.amountMinor)} ${b.currency} due ${b.due} (id ${b.id})',
            )
            .join('; '),
      );
    },
  ),
  AssistantTool(
    'confirm_buy',
    'investing',
    'Record a waiting buy as done, optionally at a price per unit.',
    ['buy: symbol or id', 'price?'],
    (a, e) async {
      final b = await _pendingBuy(e, a.str('buy'));
      final price = a.optNum('price');
      if (price != null && price <= 0)
        throw ToolError('price must be above zero');
      return ChangeResult(
        'Record the ${b.symbol} buy of ${_minor(b.amountMinor)} ${b.currency} as done${price == null ? '' : ' at $price'}',
        () async {
          final ok = await e.services.confirmBuy(b.id, price: price);
          if (!ok)
            throw ToolError('there is no price for ${b.symbol}; give one');
        },
      );
    },
    changes: true,
  ),
  AssistantTool(
    'skip_buy',
    'investing',
    'Skip a waiting buy.',
    ['buy: symbol or id'],
    (a, e) async {
      final b = await _pendingBuy(e, a.str('buy'));
      return ChangeResult(
        'Skip the ${b.symbol} buy due ${b.due}',
        () => e.services.skipBuy(b.id),
      );
    },
    changes: true,
  ),
  AssistantTool(
    'remind_buy_tomorrow',
    'reminders',
    'Remind you again tomorrow morning about a waiting buy.',
    ['buy: symbol or id'],
    (a, e) async {
      final b = await _pendingBuy(e, a.str('buy'));
      return ChangeResult(
        'Remind you tomorrow about the ${b.symbol} buy',
        () => e.services.remindBuyTomorrow(b.id),
      );
    },
    changes: true,
  ),

  // Home dashboards ------------------------------------------------------
  AssistantTool(
    'list_home_widgets',
    'home',
    'The Home dashboards, their widgets, and the widgets that can be added.',
    [],
    (a, e) async {
      final l = await e.services.dashboards();
      final active = l.where((d) => d.active).firstOrNull;
      final have = {
        for (final w in active?.widgets ?? const <String>[]) w.split(':').first,
      };
      return ReadResult(
        '${l.map((d) => '${d.name}${d.active ? ' (showing)' : ''}: ${d.widgets.join(', ')}').join(' | ')}. Can add: ${DashKind.values.where((k) => !have.contains(k.key)).map((k) => k.key).join(', ')}',
      );
    },
  ),
  AssistantTool(
    'add_home_widget',
    'home',
    'Add a widget to the dashboard showing on Home.',
    ['widget: ${DashKind.values.map((k) => k.key).join(' | ')}'],
    (a, e) async {
      final k = _kind(a.str('widget'));
      return ChangeResult(
        'Add "${k.label}" to Home',
        () => e.services.addHomeWidget(k.key),
      );
    },
    changes: true,
  ),
  AssistantTool(
    'remove_home_widget',
    'home',
    'Remove a widget from the dashboard showing on Home.',
    ['widget'],
    (a, e) async {
      final k = _kind(a.str('widget'));
      return ChangeResult(
        'Remove "${k.label}" from Home',
        () => e.services.removeHomeWidget(k.key),
      );
    },
    changes: true,
  ),
  AssistantTool(
    'resize_home_widget',
    'home',
    'Make a Home widget compact or regular size.',
    ['widget', 'size: compact | regular'],
    (a, e) async {
      final k = _kind(a.str('widget'));
      final size = a.str('size').toLowerCase();
      if (size != 'compact' && size != 'regular') {
        throw ToolError('size must be compact or regular');
      }
      return ChangeResult(
        'Make "${k.label}" $size on Home',
        () => e.services.resizeHomeWidget(k.key, compact: size == 'compact'),
      );
    },
    changes: true,
  ),
  AssistantTool(
    'move_home_widget',
    'home',
    'Move a Home widget to a position (1 = top).',
    ['widget', 'position'],
    (a, e) async {
      final k = _kind(a.str('widget'));
      final pos = a.optInt('position', max: 30);
      if (pos == null) throw ToolError('missing position');
      return ChangeResult(
        'Move "${k.label}" to position $pos on Home',
        () => e.services.moveHomeWidget(k.key, pos - 1),
      );
    },
    changes: true,
  ),
  AssistantTool(
    'create_dashboard',
    'home',
    'Create another Home dashboard.',
    ['name'],
    (a, e) async {
      final name = a.str('name', max: 20);
      return ChangeResult(
        'Create a Home dashboard called "$name"',
        () => e.services.createDashboard(name),
      );
    },
    changes: true,
  ),
  AssistantTool(
    'switch_dashboard',
    'home',
    'Show a different Home dashboard.',
    ['name'],
    (a, e) async {
      final d = await _dashboard(e, a.str('name'));
      return ChangeResult(
        'Show the "${d.name}" dashboard on Home',
        () => e.services.switchDashboard(d.id),
      );
    },
    changes: true,
  ),
  AssistantTool(
    'rename_dashboard',
    'home',
    'Rename the dashboard showing on Home.',
    ['name'],
    (a, e) async {
      final name = a.str('name', max: 20);
      return ChangeResult(
        'Rename the current Home dashboard to "$name"',
        () => e.services.renameDashboard(name),
      );
    },
    changes: true,
  ),
  AssistantTool(
    'delete_dashboard',
    'home',
    'Delete the dashboard showing on Home.',
    [],
    (a, e) async {
      final l = await e.services.dashboards();
      final d = l.where((x) => x.active).firstOrNull;
      if (d == null || l.length < 2) {
        throw ToolError('keep at least one dashboard');
      }
      return ChangeResult(
        'Delete the "${d.name}" dashboard',
        e.services.deleteDashboard,
      );
    },
    changes: true,
  ),

  // Memory ---------------------------------------------------------------
  AssistantTool(
    'list_memory',
    'memory',
    'What you remember about this person: notes, corrections, recent actions.',
    [],
    (a, e) async {
      final l = await e.memory.all();
      if (l.isEmpty) return const ReadResult('nothing remembered yet');
      return ReadResult(
        l.map((m) => '${m.kind.name}: ${m.text} (id ${m.id})').join('; '),
      );
    },
  ),
  AssistantTool(
    'remember',
    'memory',
    'Keep a short note about this person, for example "I get paid on the 25th".',
    ['note'],
    (a, e) async {
      final t = AiMemory.clean(a.str('note', max: AiMemory.maxText));
      return ChangeResult('Remember: "$t"', () async {
        await e.memory.add(MemoryKind.note, t);
      });
    },
    changes: true,
  ),
  AssistantTool(
    'forget',
    'memory',
    'Forget one remembered note.',
    ['note: its text or id'],
    (a, e) async {
      final key = a.str('note', max: AiMemory.maxText);
      final found = (await e.memory.all())
          .where(
            (m) => m.id == key || m.text.toLowerCase() == key.toLowerCase(),
          )
          .firstOrNull;
      if (found == null) throw ToolError('nothing remembered like that');
      return ChangeResult('Forget: "${found.text}"', () async {
        await e.memory.forget(found.id);
      });
    },
    changes: true,
  ),

  // Settings -------------------------------------------------------------
  AssistantTool(
    'set_salary',
    'settings',
    'Set your monthly salary and the day it lands.',
    ['amount', 'day'],
    (a, e) async {
      final amount = a.number('amount');
      final day = a.optInt('day') ?? (throw ToolError('missing day'));
      if (amount <= 0) throw ToolError('amount must be above zero');
      return ChangeResult(
        'Set your salary to ${_amt(e, amount)} on day $day of the month',
        () async {
          // Monthly, as the tool says; who pays it stays.
          final was = await e.repo.manualSalary().catchError((_) => null);
          await e.repo.setManualSalary(
            ManualSalary(
              amountMinor: (amount * 100).round(),
              day: day,
              employer: was?.employer,
            ),
          );
        },
      );
    },
    changes: true,
  ),
  AssistantTool(
    'set_pay_cycle_day',
    'settings',
    'Run budgets from payday to payday (a day 2 to 31), or back to calendar months (leave out day).',
    ['day?'],
    (a, e) async {
      final day = a.optInt('day', min: 2);
      return ChangeResult(
        day == null
            ? 'Use calendar months for budgets'
            : 'Run budgets payday to payday, starting on day $day',
        () => e.repo.setPayCycleDay(day),
      );
    },
    changes: true,
  ),

  // Bank texts -----------------------------------------------------------
  AssistantTool(
    'teach_sms_format',
    'bank texts',
    'Teach Pulse to read bank messages worded like this one.',
    [
      'text',
      'amount',
      'currency',
      'direction: debit or credit',
      'merchant?',
      'last4?',
    ],
    (a, e) async {
      final text = a.str('text', max: 600);
      final reading = ModelReading(
        isTransaction: true,
        amount: a.str('amount'),
        currency: a.str('currency').toUpperCase(),
        direction: a.str('direction').toLowerCase(),
        merchant: a.optStr('merchant'),
        last4: a.optStr('last4'),
      );
      final p = validateReading(reading, text);
      if (p == null) throw ToolError('those values are not in the message');
      final tpl = learnTemplate(text, p);
      if (tpl == null) {
        throw ToolError(
          'this wording is too generic or did not read back correctly',
        );
      }
      return ChangeResult(
        'Read messages worded like "${_clip(normaliseSmsText(text), 70)}" as ${p.direction.name == 'debit' ? 'spent' : 'received'} ${(p.amountMinor / 100).toStringAsFixed(2)} ${p.currency}${p.merchantRaw == null ? '' : ' at ${p.merchantRaw}'}',
        () => e.learned.add(tpl),
      );
    },
    changes: true,
  ),
];

/// Tool names grouped, for docs and the coverage report.
Map<String, List<String>> toolCoverage() {
  final m = <String, List<String>>{};
  for (final t in assistantTools) {
    m.putIfAbsent(t.group, () => []).add(t.name);
  }
  return m;
}
