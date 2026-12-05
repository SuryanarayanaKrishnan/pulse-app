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

class AddSplitSheet extends ConsumerStatefulWidget {
  const AddSplitSheet({
    super.key,
    required this.groups,
    this.initial,
    this.fromTransaction,
  });
  final List<SplitGroup> groups;
  final SplitGroup? initial;

  /// Split a payment you already have: its merchant and amount are filled in
  /// and you are the payer. Typing both by hand stays possible.
  final Transaction? fromTransaction;
  @override
  ConsumerState<AddSplitSheet> createState() => _AddSplitSheetState();
}

class _AddSplitSheetState extends ConsumerState<AddSplitSheet> {
  late final _title = TextEditingController(
    text: widget.fromTransaction?.merchant,
  );
  late final _amount = TextEditingController(
    text: widget.fromTransaction?.amount.toStringAsFixed(2),
  );

  /// Who paid: 'me', or a member id when you are logging a bill a friend paid.
  String _paidBy = 'me';
  late SplitGroup _group = widget.initial ?? widget.groups.first;
  late Set<String> _with = _group.members.map((m) => m.id).toSet();

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    super.dispose();
  }

  String? _error;
  bool _busy = false;

  Future<void> _save() async {
    final amt = double.tryParse(_amount.text.replaceAll(',', ''));
    final problem = _title.text.trim().isEmpty
        ? 'Say what it was for.'
        : (amt == null || amt <= 0)
        ? 'Enter an amount above zero.'
        : _with.isEmpty
        ? 'Pick at least one person to split with.'
        : null;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(repositoryProvider)
          .addSplitExpense(
            _group.id,
            SplitExpense(
              id: 'new${DateTime.now().microsecondsSinceEpoch}',
              title: _title.text.trim(),
              paidBy: _paidBy,
              amount: amt!,
              participants: _with.toList(),
              date: widget.fromTransaction?.date ?? DateTime.now(),
              transactionId: _paidBy == 'me'
                  ? widget.fromTransaction?.id
                  : null,
            ),
          );
      ref.read(analyticsProvider).track(AnalyticsEvent.splitExpenseAdded);
      invalidateLedger(ref);
      if (mounted) Navigator.of(context).pop();
    } catch (e, st) {
      final msg = reportSplitsError(
        ref,
        mounted ? context : null,
        SplitsAction.addExpense,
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
    title: 'Add expense',
    subtitle: widget.fromTransaction != null
        ? 'Your payment, split equally. Change the amount if needed.'
        : _paidBy == 'me'
        ? 'You paid. Split equally.'
        : 'Someone else paid. Your share lands in your transactions.',
    footer: PrimaryButton(
      label: 'Add expense',
      loading: _busy,
      onPressed: _save,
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
                  selected: g.id == _group.id,
                  onTap: () => setState(() {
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
          controller: _title,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'What was it for?'),
        ),
        const SizedBox(height: Space.md),
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            hintText: 'Amount',
            prefixIcon: CurrencyPrefix('AED'),
            prefixIconConstraints: kCurrencyPrefixConstraints,
          ),
        ),
        if (widget.fromTransaction == null && _group.members.length > 1) ...[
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
                selected: _with.contains(m.id),
                onTap: () => setState(
                  () => _with.contains(m.id)
                      ? _with.remove(m.id)
                      : _with.add(m.id),
                ),
              ),
          ],
        ),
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
