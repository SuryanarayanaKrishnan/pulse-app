import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router/router.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart';
import '../../data/splits_util.dart';
import 'quick_split.dart';
import 'share_group.dart';
import '../../data/home_currency_providers.dart';
import 'split_currency.dart';
import 'splits_screen.dart';

/// Where [PersonScreen] lives for the person with [key] ([personKeyOf]).
String personRoute(String key) =>
    '${Routes.person}/${Uri.encodeComponent(key)}';

/// One person you split with: what is between you in all, where it comes
/// from (each group, and the splits with no group), and every expense you
/// share. One person, however many groups they are in.
class PersonScreen extends ConsumerWidget {
  const PersonScreen({super.key, required this.personKey});
  final String personKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(splitGroupsProvider);
    final friends = ref.watch(splitFriendsProvider).value ?? const <Friend>[];
    final list = groups.value;
    final p = list == null
        ? null
        : peopleSummary(
            list,
            friends: friends,
            toHome: toHomeOf(ref),
          ).where((x) => x.key == personKey).firstOrNull;
    return Scaffold(
      appBar: AppBar(
        title: Text(p?.member.name ?? ''),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => context.popOrHome(),
        ),
        actions: [
          if (p?.member.personId != null &&
              ref.read(repositoryProvider) is SplitPeopleLedger)
            IconButton(
              key: const Key('person-rename'),
              tooltip: 'Change name',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => showPulseSheet<void>(
                context,
                builder: (_) => _RenameSheet(person: p!.member),
              ),
            ),
        ],
      ),
      body: p == null || list == null
          ? (groups.isLoading
                ? const SkeletonList(rows: 4)
                : const EmptyState(
                    icon: Icons.person_outline_rounded,
                    title: 'Not found',
                    message: 'They may have been removed.',
                  ))
          : _Body(person: p, groups: list),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.person, required this.groups});
  final PersonBalance person;
  final List<SplitGroup> groups;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final p = person;
    final name = p.member.name;
    final expenses = expensesWithPerson(groups, p.key);
    final direct = [
      for (final (g, _, _) in p.byGroup)
        if (g.isDirect) g,
    ];
    final owing = [
      for (final x in p.byGroup)
        if (x.$3.abs() >= 0.01 || !x.$1.isDirect) x,
    ];
    Future<void> addWith(bool theyPaid) => showPulseSheet<void>(
      context,
      full: true,
      builder: (_) => AddSplitSheet(
        groups: groups,
        withPeople: [p.member],
        someoneElsePaid: theyPaid,
      ),
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: Space.xxxl),
      children: [
        const SizedBox(height: Space.lg),
        HeroNumber(
          key: const Key('person-hero'),
          label: p.settled
              ? 'All settled with $name'
              : (p.total > 0 ? '$name owes you' : 'You owe $name'),
          value: p.total.abs(),
          // One currency: in it. Owed in both (#632): the total in the home
          // currency, each currency spelled out under it.
          currency: p.mixed ? ref.watch(homeCurrencyProvider).code : p.currency,
          color: p.total > 0.005 ? c.positive : null,
          caption: p.mixed
              ? '${owesText(p)}. About this much in all.'
              : expenses.isEmpty
              ? 'Nothing split yet'
              : '${expenses.length} '
                    '${expenses.length == 1 ? 'expense' : 'expenses'} together'
                    '${p.byGroup.where((x) => !x.$1.isDirect).isEmpty ? '' : ' · in ${p.byGroup.where((x) => !x.$1.isDirect).length} ${p.byGroup.where((x) => !x.$1.isDirect).length == 1 ? 'group' : 'groups'}'}',
        ),
        // One main action: settle while money is open, add when it is not.
        // The other ways to add sit under it, full width so nothing is cut.
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.sm,
            Space.gutter,
            0,
          ),
          child: p.settled
              ? PrimaryButton(
                  key: const Key('person-add-expense'),
                  label: 'Add expense with $name',
                  icon: Icons.add_rounded,
                  onPressed: () => addWith(false),
                )
              : PrimaryButton(
                  key: const Key('person-settle'),
                  label: p.total > 0
                      ? '$name paid me back'
                      : 'I paid $name back',
                  icon: Icons.check_rounded,
                  onPressed: () => settleUpAndTell(
                    context,
                    ref,
                    groups,
                    name,
                    p.total,
                    key: p.key,
                  ),
                ),
        ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: Space.lg,
          children: [
            if (!p.settled)
              TextAction(
                'Add expense',
                key: const Key('person-add-expense-more'),
                onTap: () => addWith(false),
              ),
            TextAction(
              '$name paid for me',
              key: const Key('person-they-paid-for-me'),
              onTap: () => addWith(true),
            ),
          ],
        ),
        for (final g in p.byGroup.map((x) => x.$1).toSet())
          SyncGroupOnOpen(g.id),
        if (owing.isNotEmpty) ...[
          const SectionHeader('Where it comes from'),
          RowGroup(
            indent: ListRow.leadingInset,
            children: [
              for (final (g, _, v) in owing)
                ListRow(
                  key: ValueKey('person-in-${g.isDirect ? 'direct' : g.name}'),
                  leading: Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.tabWash(PulseTab.splits),
                      borderRadius: BorderRadius.circular(Radii.sm),
                    ),
                    child: g.isDirect
                        ? Icon(
                            Icons.person_outline_rounded,
                            size: 18,
                            color: c.textSecondary,
                          )
                        : Text(g.emoji, style: const TextStyle(fontSize: 17)),
                  ),
                  title: g.isDirect
                      ? (g.members.length > 2 ? 'With ${g.title}' : 'No group')
                      : g.name,
                  trailing: Text(
                    v.abs() < 0.01
                        ? 'Settled'
                        : '${v > 0 ? 'owes you' : 'you owe'} '
                              '${Money.fmt(v.abs(), g.currency)}',
                    style: context.tt.bodyMedium?.copyWith(
                      color: v > 0.005 ? c.positive : c.textSecondary,
                    ),
                  ),
                  chevron: !g.isDirect,
                  onTap: g.isDirect
                      ? null
                      : () => context.push('${Routes.group}/${g.id}'),
                ),
            ],
          ),
        ],
        for (final g in direct) InviteRow(g),
        if (expenses.isNotEmpty) ...[
          const SectionHeader('Expenses'),
          RowGroup(
            indent: ListRow.leadingInset,
            children: [
              for (final (g, e) in expenses)
                ListRow(
                  key: ValueKey('person-expense-${e.id}'),
                  leading: MerchantMark(
                    merchant: e.title,
                    category: SpendCategory.other,
                  ),
                  title: e.title,
                  subtitle:
                      '${e.paidBy == 'me' ? 'You' : g.member(e.paidBy)?.name ?? 'Someone'} paid'
                      '${g.isDirect ? '' : ' · ${g.name}'}'
                      ' · ${DateFormat('d MMM').format(e.date)}',
                  trailing: _Between(e: e, g: g, person: p),
                  onTap: canEditSplits(ref)
                      ? () => showEditSplit(context, ref, g, e)
                      : null,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// What one expense means between you and this person.
class _Between extends StatelessWidget {
  const _Between({required this.e, required this.g, required this.person});
  final SplitExpense e;
  final SplitGroup g;
  final PersonBalance person;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final them = g.members.where((m) => personKeyOf(m) == person.key);
    var v = 0.0;
    for (final m in them) {
      if (e.paidBy == 'me') v += shareOf(e, m.id);
      if (e.paidBy == m.id) v -= shareOf(e, 'me');
    }
    // In the group's currency (#632).
    final ccy = g.currency;
    final (text, color) = v > 0.005
        ? ('they owe ${Money.fmt(v, ccy)}', c.positive)
        : v < -0.005
        ? ('you owe ${Money.fmt(-v, ccy)}', c.textSecondary)
        : ('—', c.textTertiary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(Money.fmt(e.amount, ccy), style: PulseTheme.amount(c.textPrimary)),
        Text(text, style: context.tt.labelSmall!.copyWith(color: color)),
      ],
    );
  }
}

class _RenameSheet extends ConsumerStatefulWidget {
  const _RenameSheet({required this.person});
  final Member person;
  @override
  ConsumerState<_RenameSheet> createState() => _RenameSheetState();
}

class _RenameSheetState extends ConsumerState<_RenameSheet> {
  late final _name = TextEditingController(text: widget.person.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final n = _name.text.trim();
    final id = widget.person.personId;
    final repo = ref.read(repositoryProvider);
    if (n.isEmpty || id == null || repo is! SplitPeopleLedger) return;
    await (repo as SplitPeopleLedger).renameSplitFriend(id, n);
    invalidateLedger(ref);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => SheetScaffold(
    title: 'Change name',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('person-rename-field'),
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Name',
            helperText: 'Changes it in every group on this phone',
          ),
          onSubmitted: (_) => _save(),
        ),
        const SizedBox(height: Space.lg),
        PrimaryButton(
          key: const Key('person-rename-save'),
          label: 'Save',
          onPressed: _save,
        ),
      ],
    ),
  );
}
