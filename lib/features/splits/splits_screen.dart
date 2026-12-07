import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../core/router/router.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart';
import '../../data/splits_util.dart';
import 'create_group_sheet.dart';
import 'split_from_transaction_sheet.dart';
import 'quick_split.dart';
import 'share_group.dart';
import 'split_widgets.dart';
import 'splits_errors.dart';
import '../tour/tab_tip.dart';
import '../tour/tour_progress.dart';
import '../coach/coach.dart';
import '../discover/feature_shortcuts.dart';

class SplitsScreen extends ConsumerWidget {
  const SplitsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(splitGroupsProvider);
    return CoachHost(
      screen: CoachScreen.splits,
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 120),
            children: [
              ScreenHeader(
                showSettings: true,
                'Splits',
                subtitle: 'Share a cost with anyone',
                trailing: [
                  CoachTarget(
                    id: 'add',
                    child: TabTip(
                      tab: TipTab.splits,
                      child: RoundIconButton(
                        icon: Icons.add_rounded,
                        label: 'Add',
                        onTap: () => _onAdd(context, ref, groups),
                      ),
                    ),
                  ),
                ],
              ),
              const FeatureShortcuts(ids: ['household']),
              CoachTarget(
                id: 'groups',
                child: AsyncView<List<SplitGroup>>(
                  value: groups,
                  onRetry: () => ref.invalidate(splitGroupsProvider),
                  loading: const SkeletonList(rows: 3, height: 64),
                  builder: (list) {
                    if (list.isEmpty) {
                      return EmptyState(
                        icon: Icons.people_outline_rounded,
                        title: 'No groups yet',
                        message: 'Create a group to split bills with friends.',
                        action: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            PrimaryButton(
                              label: 'Create group',
                              icon: Icons.group_add_rounded,
                              expand: false,
                              onPressed: () => showCreateGroupSheet(context),
                            ),
                            const SizedBox(height: Space.sm),
                            TextAction(
                              'Split from a transaction',
                              key: const Key('splits-from-transaction'),
                              onTap: () => showSplitFromTransaction(context),
                            ),
                            const SizedBox(height: Space.sm),
                            TextAction(
                              "Join a friend's group",
                              key: const Key('splits-join'),
                              onTap: () => showJoinGroupSheet(context),
                            ),
                          ],
                        ),
                      );
                    }
                    return _Body(list);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The header +. No groups yet: create one. Otherwise offer an expense or a
/// new group. If groups are still loading or failed, say so rather than
/// doing nothing.
Future<void> _onAdd(
  BuildContext context,
  WidgetRef ref,
  AsyncValue<List<SplitGroup>> groups,
) async {
  final list = groups.value;
  if (list == null) {
    if (groups.hasError) {
      reportSplitsError(
        ref,
        context,
        SplitsAction.createGroup,
        groups.error!,
        groups.stackTrace,
      );
      invalidateLedger(ref);
    } else {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Still loading your groups.')),
        );
    }
    return;
  }
  if (list.isEmpty) {
    await showCreateGroupSheet(context);
    return;
  }
  await showPulseSheet<void>(
    context,
    builder: (sheetContext) => SheetScaffold(
      title: 'Add',
      child: RowGroup(
        padding: EdgeInsets.zero,
        indent: ListRow.leadingInset,
        children: [
          ListRow(
            leading: IconWell(
              Icons.receipt_long_outlined,
              color: sheetContext.pc.accent,
            ),
            title: 'Add expense',
            chevron: true,
            onTap: () {
              Navigator.of(sheetContext).pop();
              showPulseSheet<void>(
                context,
                full: true,
                builder: (_) => AddSplitSheet(groups: list),
              );
            },
          ),
          ListRow(
            leading: IconWell(
              Icons.group_add_outlined,
              color: sheetContext.pc.accent,
            ),
            title: 'New group',
            chevron: true,
            onTap: () {
              Navigator.of(sheetContext).pop();
              showCreateGroupSheet(context);
            },
          ),
        ],
      ),
    ),
  );
}

class _Body extends ConsumerWidget {
  const _Body(this.groups);
  final List<SplitGroup> groups;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final (owed, owe) = myTotals(groups);
    final net = owed - owe;
    final people = peopleBalances(groups);
    // Payments others say they made to you, waiting on you.
    final toConfirm = [
      for (final g in groups)
        for (final s in g.settlements)
          if (s.to == 'me' && s.status == SettlementStatus.awaitingConfirmation)
            (g, s),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HeroNumber(
          label: net.abs() < 0.01
              ? 'All settled'
              : (net > 0 ? 'You are owed' : 'You owe'),
          value: net.abs(),
          color: net > 0.005 ? c.positive : null,
          caption:
              '${Money.aed(owed, decimals: false)} owed to you · ${Money.aed(owe, decimals: false)} you owe',
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.sm,
            Space.gutter,
            0,
          ),
          child: PrimaryButton(
            key: const Key('splits-add-expense'),
            label: 'Add expense',
            icon: Icons.add_rounded,
            onPressed: () => showPulseSheet<void>(
              context,
              full: true,
              builder: (_) => AddSplitSheet(groups: groups),
            ),
          ),
        ),
        Center(
          child: TextAction(
            'Split from a transaction',
            key: const Key('splits-from-transaction'),
            onTap: () => showSplitFromTransaction(context),
          ),
        ),
        if (toConfirm.isNotEmpty) ...[
          const SectionHeader('Needs you'),
          RowGroup(
            indent: ListRow.leadingInset,
            children: [
              for (final (g, s) in toConfirm)
                ListRow(
                  leading: MemberAvatar(g.member(s.from)),
                  title:
                      '${g.member(s.from)?.name ?? 'Someone'} paid you ${Money.aed(s.amount)}',
                  subtitle: 'Via Aani · ${g.name}',
                  trailing: TextAction(
                    'Confirm',
                    onTap: () => confirmReceived(context, ref, g, s),
                  ),
                ),
            ],
          ),
        ],
        if (people.isNotEmpty) ...[
          const SectionHeader('People'),
          RowGroup(
            indent: ListRow.leadingInset,
            children: [
              for (final (m, v) in people)
                ListRow(
                  key: ValueKey('person-${m.name}'),
                  leading: MemberAvatar(m),
                  title: m.name,
                  subtitle:
                      '${v > 0 ? 'Owes you' : 'You owe'} ${Money.aed(v.abs())}',
                  subtitleColor: v > 0 ? c.positive : null,
                  // One tap when the money arrives (or you paid them); a bank
                  // transfer that matches does this by itself.
                  trailing: TextAction(
                    v > 0 ? 'Paid back' : 'I paid',
                    key: ValueKey('settle-${m.name}'),
                    onTap: () =>
                        settleUpAndTell(context, ref, groups, m.name, v),
                  ),
                ),
            ],
          ),
        ],
        const SectionHeader('Groups'),
        RowGroup(
          indent: ListRow.leadingInset,
          children: [
            for (final g in groups)
              Builder(
                builder: (context) {
                  final mine = groupBalances(g)['me'] ?? 0;
                  final settled = mine.abs() < 0.01;
                  return ListRow(
                    leading: Container(
                      width: 32,
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.surfaceElevated,
                        borderRadius: BorderRadius.circular(Radii.sm),
                      ),
                      child: Text(
                        g.emoji,
                        style: const TextStyle(fontSize: 17),
                      ),
                    ),
                    title: g.name,
                    subtitle:
                        '${g.members.length} people · ${Money.aed(g.total, decimals: false)}',
                    trailing: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          settled ? 'Settled' : Money.aed(mine.abs()),
                          style: PulseTheme.amount(
                            settled
                                ? c.textSecondary
                                : (mine > 0 ? c.positive : c.textPrimary),
                          ),
                        ),
                        if (!settled)
                          Text(
                            mine > 0 ? 'owed to you' : 'you owe',
                            style: context.tt.bodySmall,
                          ),
                      ],
                    ),
                    chevron: true,
                    onTap: () => context.push('${Routes.group}/${g.id}'),
                  );
                },
              ),
            ListRow(
              key: const Key('splits-join-row'),
              leading: IconWell(Icons.group_add_outlined, color: c.calm),
              title: "Join a friend's group",
              titleStyle: context.tt.bodyLarge!.copyWith(color: c.accent),
              onTap: () => showJoinGroupSheet(context),
            ),
          ],
        ),
      ],
    );
  }
}

/// Opens a split to fix it: amount, who paid, who is in it (people can be
/// added), or take it back.
Future<void> showEditSplit(
  BuildContext context,
  WidgetRef ref,
  SplitGroup group,
  SplitExpense expense,
) {
  final groups = ref.read(splitGroupsProvider).value ?? [group];
  return showPulseSheet<void>(
    context,
    full: true,
    builder: (_) =>
        AddSplitSheet(groups: groups, initial: group, editing: expense),
  );
}

/// Whether splits on this build can be changed after saving (the on-device
/// ledger; not the sample data).
bool canEditSplits(WidgetRef ref) =>
    ref.read(repositoryProvider) is SplitLedger;

class AddSplitSheet extends ConsumerStatefulWidget {
  const AddSplitSheet({
    super.key,
    required this.groups,
    this.initial,
    this.fromTransaction,
    this.editing,
    this.newPerson = false,
  });
  final List<SplitGroup> groups;
  final SplitGroup? initial;

  /// Split a payment you already have: its merchant and amount are filled in
  /// and you are the payer. Typing both by hand stays possible.
  final Transaction? fromTransaction;

  /// A saved split being fixed (it lives in [initial]).
  final SplitExpense? editing;

  /// Opened from "Someone else": start with the name field, only you picked.
  final bool newPerson;
  @override
  ConsumerState<AddSplitSheet> createState() => _AddSplitSheetState();
}

class _AddSplitSheetState extends ConsumerState<AddSplitSheet> {
  late final _title = TextEditingController(
    text: widget.editing?.title ?? widget.fromTransaction?.merchant,
  );
  late final _amount = TextEditingController(
    text: (widget.editing?.amount ?? widget.fromTransaction?.amount)
        ?.toStringAsFixed(2),
  );
  final _newName = TextEditingController();
  final _newNameFocus = FocusNode();

  /// Who paid: 'me', or a member id when you are logging a bill a friend paid.
  late String _paidBy = widget.editing?.paidBy ?? 'me';
  late SplitGroup _group = widget.initial ?? widget.groups.first;
  late Set<String> _with = widget.editing != null
      ? {...widget.editing!.participants}
      : widget.newPerson
      ? {'me'}
      : _group.members.map((m) => m.id).toSet();

  /// People typed in who are not in the group yet.
  final _newNames = <String>[];
  late bool _typing = widget.newPerson;

  bool get _editing => widget.editing != null;

  /// Your own card payment: you paid, by definition.
  bool get _myPayment =>
      widget.fromTransaction != null ||
      (widget.editing?.transactionId != null && widget.editing?.paidBy == 'me');

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    _newName.dispose();
    _newNameFocus.dispose();
    super.dispose();
  }

  String? _error;
  bool _busy = false;

  void _addTyped() {
    final n = _newName.text.trim();
    if (n.isEmpty) return;
    setState(() {
      if (!_newNames.any((x) => x.toLowerCase() == n.toLowerCase())) {
        _newNames.add(n);
      }
      _newName.clear();
    });
  }

  Future<void> _save() async {
    _addTyped();
    final amt = double.tryParse(_amount.text.replaceAll(',', ''));
    final others = _with.where((id) => id != 'me').length + _newNames.length;
    final problem = _title.text.trim().isEmpty
        ? 'Say what it was for.'
        : (amt == null || amt <= 0)
        ? 'Enter an amount above zero.'
        : others == 0
        ? 'Pick someone to split with, or add a name.'
        : null;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final repo = ref.read(repositoryProvider);
    try {
      final groups = ref.read(splitGroupsProvider).value ?? widget.groups;
      final t = await resolveSplitTarget(
        repo,
        groups: groups,
        group: _group,
        picked: _with,
        paidBy: _paidBy,
        newNames: _newNames,
      );
      final old = widget.editing;
      final expense = SplitExpense(
        id: old?.id ?? 'new${DateTime.now().microsecondsSinceEpoch}',
        title: _title.text.trim(),
        paidBy: t.paidBy,
        amount: amt!,
        participants: t.participants,
        date: old?.date ?? widget.fromTransaction?.date ?? DateTime.now(),
        transactionId: t.paidBy == 'me'
            ? (old?.transactionId ?? widget.fromTransaction?.id)
            : null,
      );
      if (old == null) {
        await repo.addSplitExpense(t.group.id, expense);
        ref.read(analyticsProvider).track(AnalyticsEvent.splitExpenseAdded);
      } else {
        final ledger = repo as SplitLedger;
        final from = widget.initial!.id;
        if (t.group.id == from) {
          await ledger.updateSplitExpense(from, expense);
        } else {
          // Moved to other people: out of the old group, into the new one.
          await ledger.deleteSplitExpense(from, old.id);
          await repo.addSplitExpense(
            t.group.id,
            SplitExpense(
              id: 'new${DateTime.now().microsecondsSinceEpoch}',
              title: expense.title,
              paidBy: expense.paidBy,
              amount: expense.amount,
              participants: expense.participants,
              date: expense.date,
              transactionId: expense.transactionId,
            ),
          );
        }
      }
      invalidateLedger(ref);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      if (old != null) {
        messenger
          ?..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('Split updated')));
      }
    } catch (e, st) {
      final msg = reportSplitsError(
        ref,
        mounted ? context : null,
        _editing ? SplitsAction.editExpense : SplitsAction.addExpense,
        e,
        st,
      );
      if (mounted) setState(() => _error = msg);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Takes the split back: the payment counts in full again (or, if a
  /// friend paid, my share of it goes).
  Future<void> _remove() async {
    final old = widget.editing!;
    setState(() => _busy = true);
    try {
      await (ref.read(repositoryProvider) as SplitLedger).deleteSplitExpense(
        widget.initial!.id,
        old.id,
      );
      invalidateLedger(ref);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Split removed: ${old.title}')));
    } catch (e, st) {
      final msg = reportSplitsError(
        ref,
        mounted ? context : null,
        SplitsAction.editExpense,
        e,
        st,
      );
      if (mounted) setState(() => _error = msg);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SheetScaffold(
    title: _editing ? 'Edit split' : 'Add expense',
    subtitle: _editing
        ? 'Change the amount or the people. Saved for everyone in it.'
        : widget.fromTransaction != null
        ? 'Your payment, split equally. Change the amount if needed.'
        : _paidBy == 'me'
        ? 'You paid. Split equally.'
        : 'Someone else paid. Your share lands in your transactions.',
    footer: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PrimaryButton(
          key: const Key('split-save'),
          label: _editing ? 'Save changes' : 'Add expense',
          loading: _busy,
          onPressed: _save,
        ),
        if (_editing) ...[
          const SizedBox(height: Space.sm),
          Center(
            child: TextAction(
              'Remove split',
              key: const Key('split-remove'),
              color: context.pc.negative,
              onTap: _busy ? null : _remove,
            ),
          ),
        ],
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.groups.length > 1) ...[
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final g in widget.groups)
                Pill(
                  g.name,
                  key: ValueKey('split-group-${g.name}'),
                  selected: g.id == _group.id,
                  onTap: () => setState(() {
                    if (g.id == _group.id) return;
                    _group = g;
                    _paidBy = 'me';
                    _with = g.members.map((m) => m.id).toSet();
                  }),
                ),
            ],
          ),
          const SizedBox(height: Space.lg),
        ],
        TextField(
          key: const Key('split-title'),
          controller: _title,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'What was it for?'),
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const Key('split-amount'),
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            hintText: 'Amount',
            prefixIcon: CurrencyPrefix('AED'),
            prefixIconConstraints: kCurrencyPrefixConstraints,
          ),
        ),
        if (!_myPayment && _group.members.length > 1) ...[
          const SizedBox(height: Space.xl),
          Text('Paid by', style: context.tt.bodySmall),
          const SizedBox(height: Space.sm),
          Wrap(
            key: const Key('paid-by'),
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final m in _group.members)
                Pill(
                  m.id == 'me' ? 'You' : m.name,
                  key: ValueKey('paid-by-${m.id == 'me' ? 'You' : m.name}'),
                  selected: _paidBy == m.id,
                  onTap: () => setState(() => _paidBy = m.id),
                ),
            ],
          ),
        ],
        const SizedBox(height: Space.xl),
        Text('Split between', style: context.tt.bodySmall),
        const SizedBox(height: Space.sm),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            for (final m in _group.members)
              Pill(
                m.name,
                key: ValueKey('split-between-${m.name}'),
                selected: _with.contains(m.id),
                onTap: () => setState(
                  () => _with.contains(m.id)
                      ? _with.remove(m.id)
                      : _with.add(m.id),
                ),
              ),
            for (final n in _newNames)
              Pill(
                n,
                key: ValueKey('split-between-$n'),
                selected: true,
                icon: Icons.close_rounded,
                onTap: () => setState(() => _newNames.remove(n)),
              ),
            if (!_typing)
              Pill(
                'Someone new',
                key: const Key('split-add-person'),
                icon: Icons.add_rounded,
                selected: false,
                onTap: () {
                  setState(() => _typing = true);
                  _newNameFocus.requestFocus();
                },
              ),
          ],
        ),
        if (_typing) ...[
          const SizedBox(height: Space.sm),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('split-new-name'),
                  controller: _newName,
                  focusNode: _newNameFocus,
                  autofocus: widget.newPerson,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _addTyped(),
                  decoration: const InputDecoration(hintText: 'Their name'),
                ),
              ),
              const SizedBox(width: Space.sm),
              IconButton(
                key: const Key('split-new-name-add'),
                tooltip: 'Add',
                icon: const Icon(Icons.add_circle_outline_rounded),
                onPressed: _addTyped,
              ),
            ],
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: Space.md),
          Text(
            _error!,
            key: const Key('expense-error'),
            style: context.tt.bodySmall!.copyWith(color: context.pc.negative),
          ),
        ],
      ],
    ),
  );
}
