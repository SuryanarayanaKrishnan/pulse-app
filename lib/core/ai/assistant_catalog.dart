/// Every tool the assistant has. Each one is a thing a person can do in Pulse.
/// Changes only ever become a confirmation (see `assistant_tools.dart`).
library;

import '../../data/local/splits_store.dart' show NewGroupMember;
import '../../data/models.dart';
import '../../data/rules.dart';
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

String _aed(double v) => '${v.toStringAsFixed(2)} AED';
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
      return ReadResult(
        out
            .map(
              (t) =>
                  '{id:${t.id}, merchant:"${_clip(t.merchant)}", amount:${t.amount.toStringAsFixed(2)}, category:"${t.category.label}", date:${t.date.toIso8601String().substring(0, 10)}}',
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
        'spent ${_aed(o.spent)} of ${_aed(o.planned)}, ${o.daysLeft} days left. ${o.lines.map((l) => '${l.category.label} ${l.spent.toStringAsFixed(0)}/${l.planned.toStringAsFixed(0)}').join(', ')}',
      );
    },
  ),
  AssistantTool(
    'safe_to_spend',
    'budgets',
    'How much is safe to spend today and until payday.',
    [],
    (a, e) async {
      final s = await e.repo.safeToSpend();
      return ReadResult(
        'today ${_aed(s.today)}, available ${_aed(s.available)}, ${s.daysLeft} days left',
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
      final picks = await e.repo.bestCard(cat, a.number('amount'));
      if (picks.isEmpty) return const ReadResult('no card to recommend');
      return ReadResult(
        picks
            .take(3)
            .map(
              (p) =>
                  '${p.name} ${p.ratePct.toStringAsFixed(1)}% (about ${_aed(p.estimate)})${p.hitsCap ? ', hits its cap' : ''}',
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
          .map((b) => '${b.label} ${b.balance.toStringAsFixed(2)}')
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
        'net worth ${_aed(nw.total)}. ${assets.map((x) => '${x.name} (${x.kind.label}) ${x.value.toStringAsFixed(0)}${x.editable ? '' : ' [managed elsewhere]'}').join('; ')}',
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
    ['merchant', 'amount', 'category', 'note?'],
    (a, e) async {
      final merchant = a.str('merchant');
      final amount = a.number('amount');
      if (amount <= 0) throw ToolError('amount must be above zero');
      final catName = a.str('category');
      final cat = _pending(e, catName) ? null : await _category(e, catName);
      return ChangeResult(
        'Add ${_aed(amount)} at "$merchant" under $catName',
        () async => e.repo.addManualTransaction(
          merchant: merchant,
          amount: amount,
          category: cat ?? await _category(e, catName),
          note: a.optStr('note'),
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
        'Move "${_clip(t.merchant)}" (${_aed(t.amount)}) from ${t.category.label} to $target',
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
        'Delete "${_clip(t.merchant)}" (${_aed(t.amount)}, ${t.date.toIso8601String().substring(0, 10)})',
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
      return ChangeResult(
        'Split "${_clip(t.merchant)}" (${_aed(t.amount)}) equally with ${g.name}: ${g.members.map((m) => m.name).join(', ')}',
        () async {
          await e.repo.addSplitExpense(
            g.id,
            SplitExpense(
              id: 'new${DateTime.now().microsecondsSinceEpoch}',
              title: t.merchant,
              paidBy: 'me',
              amount: t.amount,
              participants: [for (final m in g.members) m.id],
              date: t.date,
              transactionId: t.id,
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
      final c = await _category(e, a.str('category'));
      final m = a.number('monthly');
      if (m < 0) throw ToolError('monthly must not be negative');
      return ChangeResult(
        'Set the ${c.label} budget to ${m.toStringAsFixed(0)} AED a month',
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
        'Add the ${kind.label.toLowerCase()} account "$bank $name" with ${_aed(bal)}',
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
        'Add ${kind.label.toLowerCase()}: "$name" worth ${_aed(value)}',
        () async {
          await e.repo.addAsset(name: name, kind: kind, value: value);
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
      final value = a.optNum('value') ?? x.value;
      return ChangeResult(
        'Update "${x.name}": name "$name", value ${_aed(value)}',
        () => e.repo.updateAsset(x.id, name: name, value: value),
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
        'Delete "${x.name}" (${_aed(x.value)})',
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
    'Record a shared cost in a group, split equally between everyone (or the listed people).',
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
        'In ${g.name}: "$title" ${_aed(amount)}, paid by ${paidBy == 'me' ? 'you' : g.member(paidBy)?.name}, split equally between ${people.map((m) => m.name).join(', ')}',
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
        'Set your salary to ${_aed(amount)} on day $day of the month',
        () => e.repo.setManualSalary(
          ManualSalary(amountMinor: (amount * 100).round(), day: day),
        ),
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
