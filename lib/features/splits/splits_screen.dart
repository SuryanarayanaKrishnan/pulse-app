import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/utils/plural.dart';
import '../../core/analytics/analytics.dart';
import '../../core/router/router.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/utils/text_scale.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/home_currency_providers.dart';
import '../../data/providers.dart';
import '../../data/repository.dart';
import '../../core/utils/money_format.dart' show currencyLabel;
import '../../data/api/api_exception.dart';
import '../../data/splits_util.dart';
import '../wallet/holding_currency.dart' show HoldingCurrencyPrefix;
import 'create_group_sheet.dart';
import 'split_currency.dart';
import 'split_from_transaction_sheet.dart';
import 'person_screen.dart';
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
                    final friends =
                        ref.watch(splitFriendsProvider).value ?? const [];
                    if (list.isEmpty && friends.isEmpty) {
                      return _SplitsEmpty(groups: list);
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

/// Splits before anything is split: what it does in one line, the two ways
/// to share (with a person, or in a group), and one clear first step. The
/// other ways in stay one tap away underneath, quieter.
class _SplitsEmpty extends ConsumerWidget {
  const _SplitsEmpty({required this.groups});
  final List<SplitGroup> groups;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final wash = c.tabWash(PulseTab.splits);
    Widget way({
      required Key key,
      required IconData icon,
      required String title,
      required String line,
      required String action,
      required VoidCallback onTap,
    }) => Semantics(
      button: true,
      label: '$title. $line. $action',
      excludeSemantics: true,
      child: Pressable(
        key: key,
        onTap: onTap,
        scale: 0.99,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.sm),
          child: Row(
            children: [
              IconWell(icon, color: c.tabAccent(PulseTab.splits)),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: context.tt.bodyLarge?.copyWith(
                        color: c.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(line, style: context.tt.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: Space.sm),
              Text(
                action,
                style: context.tt.labelLarge?.copyWith(color: c.accent),
              ),
            ],
          ),
        ),
      ),
    );
    return Padding(
      key: const Key('splits_empty'),
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.xl,
        Space.gutter,
        Space.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(Icons.people_outline_rounded, color: c.textTertiary, size: 40),
          const SizedBox(height: Space.md),
          Text(
            'Nothing split yet',
            style: context.tt.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: Space.xs),
          // What Splits does, in one line.
          Text(
            'Share a cost. Pulse tracks who owes whom.',
            key: const Key('splits_empty_line'),
            style: context.tt.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: Space.lg),
          // The two ways to share, each a tap to start it.
          SurfaceCard(
            key: const Key('splits_ways'),
            color: wash,
            padding: const EdgeInsets.symmetric(
              horizontal: Space.lg,
              vertical: Space.sm,
            ),
            child: Column(
              children: [
                way(
                  key: const Key('splits-empty-person'),
                  icon: Icons.person_outline_rounded,
                  title: 'With a person',
                  line: 'One bill with a friend, no group needed',
                  action: 'Add',
                  onTap: () => showAddPersonSheet(context, ref),
                ),
                way(
                  key: const Key('splits-create-group'),
                  icon: Icons.groups_outlined,
                  title: 'In a group',
                  line: 'A flat, a trip or office lunches',
                  action: 'Create',
                  onTap: () => showCreateGroupSheet(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.lg),
          Center(
            child: PrimaryButton(
              key: const Key('splits-empty-add'),
              label: 'Add expense',
              icon: Icons.add_rounded,
              expand: false,
              onPressed: () => showPulseSheet<void>(
                context,
                full: true,
                builder: (_) => AddSplitSheet(groups: groups),
              ),
            ),
          ),
          const SizedBox(height: Space.sm),
          // The other ways in, quieter and side by side.
          Wrap(
            alignment: WrapAlignment.center,
            spacing: Space.lg,
            children: [
              TextAction(
                'Split a payment',
                key: const Key('splits-from-transaction'),
                onTap: () => showSplitFromTransaction(context),
              ),
              TextAction(
                'Someone paid for me',
                key: const Key('splits-someone-paid'),
                onTap: () => showPulseSheet<void>(
                  context,
                  full: true,
                  builder: (_) =>
                      AddSplitSheet(groups: groups, someoneElsePaid: true),
                ),
              ),
              TextAction(
                "Join a friend's group",
                key: const Key('splits-join'),
                onTap: () => showJoinGroupSheet(context),
              ),
            ],
          ),
        ],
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

class _Body extends ConsumerStatefulWidget {
  const _Body(this.groups);
  final List<SplitGroup> groups;
  @override
  ConsumerState<_Body> createState() => _BodyState();
}

class _BodyState extends ConsumerState<_Body> {
  var _view = _View.people;

  @override
  Widget build(BuildContext context) {
    final groups = widget.groups;
    final c = context.pc;
    // Each group is kept in its own currency (#632); the totals across
    // everyone read in the home currency, each balance converted at the
    // cached rate. Each person's and group's own balance stays in its
    // group's currency.
    final hm = ref.watch(homeMoneyProvider);
    final toHome = toHomeWith(hm);
    final (owed, owe) = myTotals(groups, toHome: toHome);
    final net = owed - owe;
    final everyone = peopleSummary(
      groups,
      friends: ref.watch(splitFriendsProvider).value ?? const [],
      toHome: toHome,
    );
    final people = [
      for (final p in everyone)
        if (!p.settled) p,
    ];
    // Payments others say they made to you, waiting on you.
    final toConfirm = [
      for (final g in groups)
        for (final s in g.settlements)
          if (s.to == 'me' && s.status == SettlementStatus.awaitingConfirmation)
            (g, s),
    ];
    final settledAll = net.abs() < 0.01 && people.isEmpty;
    final next = people.isEmpty ? null : people.first;
    final indigo = c.tabAccent(PulseTab.splits);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // One hero number on the only tinted surface: the net, who it is
        // with next, and the one settle action that clears the largest
        // balance. Colour is meaning: indigo is the Splits identity,
        // positive is money coming back to you.
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.sm,
            Space.gutter,
            0,
          ),
          child: SurfaceCard(
            key: const Key('splits_hero'),
            color: indigo.withValues(alpha: c.isDark ? 0.16 : 0.07),
            borderColor: indigo.withValues(alpha: c.isDark ? 0.35 : 0.18),
            padding: const EdgeInsets.fromLTRB(
              Space.xl,
              Space.md,
              Space.xl,
              Space.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  settledAll
                      ? 'All settled'
                      : (net > 0 ? 'You are owed' : 'You owe'),
                  style: context.tt.titleSmall?.copyWith(
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(height: Space.xs),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: AmountText(
                    net.abs(),
                    currency: hm.code,
                    size: 42,
                    weight: FontWeight.w700,
                    color: net > 0.005 ? c.positive : c.ink,
                  ),
                ),
                const SizedBox(height: Space.sm),
                Text(
                  settledAll
                      ? 'Nobody owes anybody. Add an expense and Pulse '
                            'keeps who owes whom straight.'
                      : '${hm.fmt(owed, decimals: false)} owed to you · '
                            '${hm.fmt(owe, decimals: false)} you owe',
                  style: context.tt.bodyMedium?.copyWith(
                    color: c.textSecondary,
                  ),
                ),
                if (!settledAll && owed + owe > 0) ...[
                  const SizedBox(height: Space.md),
                  Semantics(
                    label:
                        '${hm.fmt(owed, decimals: false)} owed to you, '
                        '${hm.fmt(owe, decimals: false)} you owe',
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: SizedBox(
                        height: 6,
                        child: Row(
                          children: [
                            if (owed > 0)
                              Expanded(
                                flex: (owed * 100).round().clamp(1, 1 << 30),
                                child: ColoredBox(color: c.positive),
                              ),
                            if (owe > 0)
                              Expanded(
                                flex: (owe * 100).round().clamp(1, 1 << 30),
                                child: ColoredBox(color: indigo),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                if (next != null) ...[
                  const SizedBox(height: Space.md),
                  Divider(height: 1, color: c.border),
                  const SizedBox(height: Space.sm),
                  // The settle pill keeps its full intrinsic width: beside
                  // the words when there is room, under them at narrow
                  // widths / large text. Squeezing it into the row clipped
                  // "They paid" at the card edge and could push the hero
                  // action out of sight entirely.
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final words = Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          MemberAvatar(next.member),
                          const SizedBox(width: Space.sm),
                          Expanded(
                            child: Text(
                              next.mixed
                                  ? 'Next: ${next.member.name}. '
                                        '${owesText(next)}'
                                  : next.total > 0
                                  ? 'Next: ${next.member.name} owes you '
                                        '${Money.fmt(next.total.abs(), next.currency)}'
                                  : 'Next: you owe ${next.member.name} '
                                        '${Money.fmt(next.total.abs(), next.currency)}',
                              key: const Key('splits_next'),
                              style: context.tt.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      );
                      final settle = OutlineAction(
                        next.total > 0 ? 'They paid' : 'I paid',
                        key: const Key('splits-next-settle'),
                        semanticLabel: next.total > 0
                            ? '${next.member.name} paid me back'
                            : 'I paid ${next.member.name} back',
                        onTap: () => settleUpAndTell(
                          context,
                          ref,
                          groups,
                          next.member.name,
                          next.total,
                          key: next.key,
                        ),
                      );
                      if (constraints.maxWidth < 300 || context.largeText) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            words,
                            const SizedBox(height: Space.xs),
                            Padding(
                              // Align under the words, past the avatar.
                              padding: const EdgeInsets.only(
                                left: 32 + Space.sm,
                              ),
                              child: settle,
                            ),
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(child: words),
                          const SizedBox(width: Space.sm),
                          settle,
                        ],
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.md,
            Space.gutter,
            0,
          ),
          child: PrimaryButton(
            key: const Key('splits-add-expense'),
            label: 'Add expense',
            icon: Icons.add_rounded,
            // While money is outstanding the hero settle is the one
            // primary action; adding stays one tap, just quieter.
            secondary: !settledAll,
            onPressed: () => showPulseSheet<void>(
              context,
              full: true,
              builder: (_) => AddSplitSheet(groups: groups),
            ),
          ),
        ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: Space.lg,
          children: [
            TextAction(
              'Split a payment',
              key: const Key('splits-from-transaction'),
              onTap: () => showSplitFromTransaction(context),
            ),
            TextAction(
              'Someone paid for me',
              key: const Key('splits-someone-paid'),
              onTap: () => showPulseSheet<void>(
                context,
                full: true,
                builder: (_) =>
                    AddSplitSheet(groups: groups, someoneElsePaid: true),
              ),
            ),
          ],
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
                      '${g.member(s.from)?.name ?? 'Someone'} paid you ${Money.fmt(s.amount, g.currency)}',
                  subtitle: 'Via ${payVia(g.currency)} · ${g.name}',
                  trailing: TextAction(
                    'Confirm',
                    onTap: () => confirmReceived(context, ref, g, s),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: Space.lg),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Segmented<_View>(
            key: const Key('splits-view'),
            segments: const {_View.people: 'People', _View.groups: 'Groups'},
            segmentKey: (v) => ValueKey('splits-view-${v.name}'),
            value: _view,
            onChanged: (v) => setState(() => _view = v),
          ),
        ),
        if (_view == _View.people)
          _PeopleList(groups: groups, people: everyone)
        else
          _GroupsList(groups: groups),
      ],
    );
  }
}

enum _View { people, groups }

/// Everyone you split with, one row each however many groups they are in.
class _PeopleList extends ConsumerWidget {
  const _PeopleList({required this.groups, required this.people});
  final List<SplitGroup> groups;
  final List<PersonBalance> people;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    return RowGroup(
      indent: ListRow.leadingInset,
      children: [
        for (final p in people)
          ListRow(
            key: ValueKey('person-${p.member.name}'),
            // At large text the pill goes under the subtitle at full
            // size instead of being shrunk/clipped beside it.
            stackTrailingOnLargeText: true,
            leading: MemberAvatar(p.member),
            title: p.member.name,
            subtitle: p.settled
                ? (p.byGroup.isEmpty ? 'Nothing split yet' : 'Settled up')
                : '${owesText(p)}${_inGroups(p)}',
            subtitleColor: p.total > 0.005 ? c.positive : null,
            // One tap when the money arrives (or you paid them); a bank
            // transfer that matches does this by itself.
            trailing: p.settled
                ? null
                : OutlineAction(
                    p.total > 0 ? 'They paid' : 'I paid',
                    key: ValueKey('settle-${p.member.name}'),
                    semanticLabel: p.total > 0
                        ? '${p.member.name} paid me back'
                        : 'I paid ${p.member.name} back',
                    onTap: () => settleUpAndTell(
                      context,
                      ref,
                      groups,
                      p.member.name,
                      p.total,
                      key: p.key,
                    ),
                  ),
            chevron: p.settled,
            onTap: () => context.push(personRoute(p.key)),
          ),
        if (canAddPeople(ref))
          ListRow(
            key: const Key('splits-add-person'),
            leading: IconWell(Icons.person_add_alt_outlined, color: c.calm),
            title: 'Add a person',
            titleStyle: context.tt.bodyLarge!.copyWith(color: c.accent),
            onTap: () => showAddPersonSheet(context, ref),
          ),
      ],
    );
  }

  /// ", in 2 groups" when the balance comes from more than one place.
  static String _inGroups(PersonBalance p) {
    final n = p.byGroup.where((x) => x.$3.abs() >= 0.01).length;
    return n > 1 ? ' · across $n' : '';
  }
}

class _GroupsList extends StatelessWidget {
  const _GroupsList({required this.groups});
  final List<SplitGroup> groups;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return RowGroup(
      indent: ListRow.leadingInset,
      children: [
        for (final g in groups)
          if (!g.isDirect)
            Builder(
              builder: (context) {
                final mine = groupBalances(g)['me'] ?? 0;
                final settled = mine.abs() < 0.01;
                return ListRow(
                  key: ValueKey('group-row-${g.name}'),
                  leading: Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.tabWash(PulseTab.splits),
                      borderRadius: BorderRadius.circular(Radii.sm),
                    ),
                    child: Text(g.emoji, style: const TextStyle(fontSize: 17)),
                  ),
                  title: g.name,
                  subtitle:
                      '${counted(g.members.length, 'person', 'people')} · '
                      '${Money.fmt(g.total, g.currency, decimals: false)} shared',
                  trailing: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        settled ? 'Settled' : Money.fmt(mine.abs(), g.currency),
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
          key: const Key('splits-new-group'),
          leading: IconWell(Icons.group_add_outlined, color: c.calm),
          title: 'New group',
          titleStyle: context.tt.bodyLarge!.copyWith(color: c.accent),
          onTap: () => showCreateGroupSheet(context),
        ),
        ListRow(
          key: const Key('splits-join-row'),
          leading: IconWell(Icons.qr_code_2_rounded, color: c.calm),
          title: "Join a friend's group",
          titleStyle: context.tt.bodyLarge!.copyWith(color: c.accent),
          onTap: () => showJoinGroupSheet(context),
        ),
      ],
    );
  }
}

/// Whether People can be added here (the on-device ledger).
bool canAddPeople(WidgetRef ref) =>
    ref.read(repositoryProvider) is SplitPeopleLedger;

/// Adds someone to People with no split yet.
Future<void> showAddPersonSheet(BuildContext context, WidgetRef ref) =>
    showPulseSheet<void>(context, builder: (_) => const _AddPersonSheet());

class _AddPersonSheet extends ConsumerStatefulWidget {
  const _AddPersonSheet();
  @override
  ConsumerState<_AddPersonSheet> createState() => _AddPersonSheetState();
}

class _AddPersonSheetState extends ConsumerState<_AddPersonSheet> {
  final _name = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final n = _name.text.trim();
    if (n.isEmpty) {
      setState(() => _error = 'Type their name.');
      return;
    }
    final repo = ref.read(repositoryProvider);
    if (repo is! SplitPeopleLedger) return;
    await (repo as SplitPeopleLedger).addSplitFriend(n);
    invalidateLedger(ref);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => SheetScaffold(
    title: 'Add a person',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('add-person-name'),
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(labelText: 'Name', errorText: _error),
          onSubmitted: (_) => _add(),
        ),
        const SizedBox(height: Space.lg),
        PrimaryButton(
          key: const Key('add-person-save'),
          label: 'Add',
          onPressed: _add,
        ),
      ],
    ),
  );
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
    this.someoneElsePaid = false,
    this.withPeople = const [],
  });
  final List<SplitGroup> groups;

  /// Opened from a person: they are picked, with no group.
  final List<Member> withPeople;

  /// Opened as "Someone else paid": the payer starts as the first of the
  /// group's other people.
  final bool someoneElsePaid;

  /// Opened from a group (or the group of the split being fixed): its people
  /// are picked to start with.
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

/// Someone on the "With" list.
class _Person {
  _Person(this.name, {this.phone, this.personId});
  final String name;
  final String? phone;
  final String? personId;
  String get key => personKey(name);
}

class _AddSplitSheetState extends ConsumerState<AddSplitSheet> {
  static const _me = SplitTarget.meKey;

  late final _title = TextEditingController(
    text: widget.editing?.title ?? widget.fromTransaction?.merchant,
  );
  late final _amount = TextEditingController(
    text:
        (_editOriginal
                ? widget.editing!.originalAmount
                : (widget.editing?.amount ??
                      widget.fromTransaction?.shownAmount))
            ?.toStringAsFixed(2),
  );

  /// A saved split paid in another currency, split equally: it is fixed in
  /// what was paid, and converted again at the same rate (#632).
  bool get _editOriginal =>
      widget.editing != null &&
      widget.editing!.converted &&
      widget.editing!.shares == null;

  /// The currency the amount is typed in (#632): the group's to start with,
  /// the payment's when splitting one, what was paid when fixing a split
  /// paid in another currency. Another one is converted into the group's.
  late String _currency = _editOriginal
      ? widget.editing!.originalCurrency!
      : (widget.editing != null
            ? (widget.initial?.currency ?? 'AED')
            : (widget.fromTransaction?.shownCurrency ?? _targetCurrency));

  /// Set once the currency was picked by hand; it then stays when the group
  /// changes.
  late bool _currencyPicked =
      widget.fromTransaction != null || widget.editing != null;

  /// The currency the split will be kept in: its group's; with no group the
  /// direct split's, or the home currency for a new one.
  String get _targetCurrency =>
      _group?.currency ??
      (widget.initial?.isDirect ?? false
          ? widget.initial!.currency
          : _directCurrency());

  /// The currency of the direct split with exactly the people picked, if
  /// there is one; else the home currency (a new one is made in it).
  String _directCurrency() {
    final want = {
      for (final k in _picked)
        if (k != _me) k,
    };
    for (final g in widget.groups) {
      if (!g.isDirect) continue;
      final have = {
        for (final m in g.members)
          if (m.id != 'me') personKey(m.name),
      };
      if (have.length == want.length && have.containsAll(want)) {
        return g.currency;
      }
    }
    return ref.read(homeCurrencyProvider).code;
  }

  final _newName = TextEditingController();
  final _newNameFocus = FocusNode();

  /// Everyone you can split with: the group's people first, then everyone
  /// you have split with before, then people typed in.
  late final List<_Person> _people = _initialPeople();

  /// The group it goes in; null for no group (a split with people, shown
  /// under People). Starts as the group it was opened from.
  late SplitGroup? _group = widget.initial?.isDirect ?? true
      ? null
      : widget.initial;

  /// The groups you made (not direct splits), newest first.
  List<SplitGroup> get _realGroups => [
    for (final g in widget.groups)
      if (!g.isDirect) g,
  ];

  /// Picked [personKey]s; you are [_me].
  late final Set<String> _picked = _initialPicked();

  /// Who paid, as a [personKey] ([_me] for you).
  late String _paidBy =
      _keyOfMember(widget.editing?.paidBy) ??
      (widget.someoneElsePaid
          ? _order.where((k) => k != _me).firstOrNull ?? _me
          : _me);

  late SplitMode _mode = widget.editing?.shares != null
      ? SplitMode.amounts
      : SplitMode.equally;
  final _shareText = <String, TextEditingController>{};
  final _shareFocus = <String, FocusNode>{};

  /// Shares the person typed themselves (or that came with a saved split).
  final _typedShares = <String>{};

  /// By amount or by %: once everyone but one has a share, that one is
  /// filled in with the rest (total or 100% minus the others) and follows
  /// as the others change, until the person types their own value there.
  String? _restKey;

  late bool _typing = widget.newPerson;

  bool get _editing => widget.editing != null;

  /// Your own card payment: you paid, by definition.
  bool get _myPayment =>
      widget.fromTransaction != null ||
      (widget.editing?.transactionId != null && widget.editing?.paidBy == 'me');

  String? _keyOfMember(String? id) {
    if (id == null || id == 'me') return null;
    final m = widget.initial?.member(id);
    return m == null ? null : personKey(m.name);
  }

  List<_Person> _initialPeople() {
    final out = <_Person>[];
    final seen = <String>{};
    void add(String name, String? phone, String? personId) {
      final k = personKey(name);
      if (k.isEmpty || !seen.add(k)) return;
      out.add(_Person(name.trim(), phone: phone, personId: personId));
    }

    for (final m in widget.withPeople) {
      add(m.name, m.phone, m.personId);
    }
    for (final m in widget.initial?.members ?? const <Member>[]) {
      if (m.id != 'me') add(m.name, m.phone, m.personId);
    }
    final everyone = {
      for (final g in widget.groups)
        for (final m in g.members)
          if (m.id != 'me') personKey(m.name): m,
    };
    for (final p in splitPeople(widget.groups)) {
      final m = everyone[personKey(p.name)];
      add(p.name, m?.phone, m?.personId);
    }
    // Everyone on People, including friends with nothing split yet.
    for (final f in ref.read(splitFriendsProvider).value ?? const <Friend>[]) {
      add(f.name, f.phone, f.id);
    }
    return out;
  }

  /// Puts the split in [g] (null: no group). Its people are picked.
  void _pickGroup(SplitGroup? g) => setState(() {
    _group = g;
    if (!_currencyPicked && g != null) _currency = g.currency;
    if (g != null) {
      for (final m in g.members) {
        if (m.id == 'me') continue;
        final k = personKey(m.name);
        if (!_people.any((p) => p.key == k)) {
          _people.insert(
            0,
            _Person(m.name.trim(), phone: m.phone, personId: m.personId),
          );
        }
      }
      _picked
        ..clear()
        ..add(_me)
        ..addAll([
          for (final m in g.members)
            if (m.id != 'me') personKey(m.name),
        ]);
    }
    if (!_picked.contains(_paidBy)) _paidBy = _me;
    _fillRest();
  });

  Set<String> _initialPicked() {
    final e = widget.editing;
    if (e != null) {
      return {
        for (final id in e.participants)
          if (id == 'me') _me else ?_keyOfMember(id),
      };
    }
    if (widget.withPeople.isNotEmpty) {
      return {_me, for (final m in widget.withPeople) personKey(m.name)};
    }
    if (widget.newPerson || widget.initial == null) return {_me};
    return {
      _me,
      for (final m in widget.initial!.members)
        if (m.id != 'me') personKey(m.name),
    };
  }

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    if (e?.shares != null) {
      for (final en in e!.shares!.entries) {
        final k = en.key == 'me' ? _me : _keyOfMember(en.key);
        if (k != null) {
          _ctl(k).text = en.value.toStringAsFixed(2);
          _typedShares.add(k);
        }
      }
      // The last person's share was the rest: it stays the rest while the
      // others are changed.
      final order = _order;
      if (order.isNotEmpty) _typedShares.remove(order.last);
      _fillRest();
    }
  }

  TextEditingController _ctl(String key) =>
      _shareText.putIfAbsent(key, TextEditingController.new);

  FocusNode _focusOf(String key) => _shareFocus.putIfAbsent(
    key,
    () => FocusNode()
      ..addListener(() {
        // A share left empty counts as not given, so it can be the rest.
        if (mounted) setState(_fillRest);
      }),
  );

  /// Has the person given [key] a share? Typed and not cleared, or being
  /// typed right now (an emptied field is never filled in under the cursor).
  bool _hasShare(String key) =>
      _typedShares.contains(key) &&
      (_ctl(key).text.trim().isNotEmpty ||
          (_shareFocus[key]?.hasFocus ?? false));

  /// Fills in the one share left, if exactly one is; clears a share it
  /// filled in before that is no longer the one left.
  void _fillRest() {
    String? next;
    if (_mode == SplitMode.amounts || _mode == SplitMode.percent) {
      final order = _order;
      final open = [
        for (final k in order)
          if (!_hasShare(k)) k,
      ];
      if (order.length > 1 && open.length == 1) next = open.single;
    }
    final prev = _restKey;
    if (prev != null && prev != next && !_typedShares.contains(prev)) {
      _shareText[prev]?.text = '';
    }
    _restKey = next;
    if (next == null) return;
    _typedShares.remove(next);
    final rest = _restOf(next);
    final ctl = _ctl(next);
    if (ctl.text != rest) ctl.text = rest;
  }

  /// The total (or 100%) minus everyone else's share, as it would be typed.
  /// Empty when the others already take more than all of it.
  String _restOf(String key) {
    double v(String t) => double.tryParse(t.trim().replaceAll(',', '')) ?? 0;
    final others = [
      for (final k in _order)
        if (k != key) v(_ctl(k).text),
    ];
    if (_mode == SplitMode.amounts) {
      final total = v(_amount.text);
      final minor =
          (total * 100).round() -
          others.fold(0, (a, x) => a + (x * 100).round());
      return total <= 0 || minor < 0 ? '' : (minor / 100).toStringAsFixed(2);
    }
    final pct = 100 - others.fold(0.0, (a, x) => a + x);
    if (pct < -0.00005) return '';
    return pct
        .clamp(0, 100)
        .toStringAsFixed(4)
        .replaceFirst(RegExp(r'\.?0+$'), '');
  }

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    _newName.dispose();
    _newNameFocus.dispose();
    for (final c in _shareText.values) {
      c.dispose();
    }
    for (final f in _shareFocus.values) {
      f.dispose();
    }
    super.dispose();
  }

  String? _error;
  bool _busy = false;

  /// Picked, in list order, you first.
  List<String> get _order => [
    if (_picked.contains(_me)) _me,
    for (final p in _people)
      if (_picked.contains(p.key)) p.key,
  ];

  String _nameOf(String key) =>
      key == _me ? 'You' : _people.firstWhere((p) => p.key == key).name;

  void _toggle(String key) => setState(() {
    if (!_picked.remove(key)) {
      _picked.add(key);
      _payerFirst(key);
    }
    if (!_picked.contains(_paidBy)) _paidBy = _me;
    _fillRest();
  });

  /// "Someone paid for me": the first person picked is the payer.
  void _payerFirst(String key) {
    if (widget.someoneElsePaid && _paidBy == _me && key != _me) {
      _paidBy = key;
    }
  }

  void _addTyped() {
    final n = _newName.text.trim();
    if (n.isEmpty) return;
    setState(() {
      final k = personKey(n);
      if (!_people.any((p) => p.key == k)) _people.add(_Person(n));
      _picked.add(k);
      _payerFirst(k);
      _newName.clear();
      _fillRest();
    });
  }

  Future<void> _save() async {
    _addTyped();
    final amt = double.tryParse(_amount.text.replaceAll(',', ''));
    final others = _picked.where((k) => k != _me).toList();
    var problem = _title.text.trim().isEmpty
        ? 'Say what it was for.'
        : (amt == null || amt <= 0)
        ? 'Enter an amount above zero.'
        : others.isEmpty
        ? 'Pick someone to split with, or add a name.'
        : null;
    final order = _order;
    final typed = {for (final k in order) k: _ctl(k).text};
    final shared = problem == null
        ? sharesFrom(_mode, amt!, typed, currency: _currency)
        : (shares: null, problem: null);
    problem ??= shared.problem;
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
      final t = await resolveSplitInto(
        repo,
        groups: groups,
        group: _group,
        people: [
          for (final p in _people)
            if (_picked.contains(p.key))
              SplitPick(p.name, phone: p.phone, personId: p.personId),
        ],
      );
      final old = widget.editing;
      final paidBy = t.idOf(_paidBy);
      final typedExpense = SplitExpense(
        id: old?.id ?? 'new${DateTime.now().microsecondsSinceEpoch}',
        title: _title.text.trim(),
        paidBy: paidBy,
        amount: amt!,
        participants: [for (final k in order) t.idOf(k)],
        shares: shared.shares == null
            ? null
            : {for (final e in shared.shares!.entries) t.idOf(e.key): e.value},
        date: old?.date ?? widget.fromTransaction?.date ?? DateTime.now(),
        transactionId: paidBy == 'me'
            ? (old?.transactionId ?? widget.fromTransaction?.id)
            : null,
      );
      final expense = _inGroup(typedExpense, t.group, old);
      if (old == null) {
        await repo.addSplitExpense(t.group.id, expense);
        ref.read(analyticsProvider).track(AnalyticsEvent.splitExpenseAdded);
      } else {
        final ledger = repo as SplitLedger;
        final from = widget.initial!.id;
        if (t.group.id == from) {
          await ledger.updateSplitExpense(from, expense);
        } else {
          // Now with other people: out of the old group, into the new one.
          await ledger.deleteSplitExpense(from, old.id);
          await repo.addSplitExpense(
            t.group.id,
            SplitExpense(
              id: 'new${DateTime.now().microsecondsSinceEpoch}',
              title: expense.title,
              paidBy: expense.paidBy,
              amount: expense.amount,
              participants: expense.participants,
              shares: expense.shares,
              date: expense.date,
              transactionId: expense.transactionId,
              originalAmount: expense.originalAmount,
              originalCurrency: expense.originalCurrency,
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

  /// The rate from the typed currency to [to], or null when there is none:
  /// a fixed split keeps the rate it was converted at, a payment its own
  /// figures, anything else today's cached rate.
  double? _rateTo(String to, SplitExpense? old) {
    if (old != null &&
        old.converted &&
        old.originalCurrency == _currency &&
        widget.initial?.currency == to) {
      return expenseRate(old);
    }
    final tx = widget.fromTransaction;
    return paymentRate(
      tx,
      _currency,
      to,
      ref.read(homeMoneyProvider).book.fxTo,
    );
  }

  /// [e] (typed in [_currency]) as [g] keeps it: converted to the group's
  /// currency when it differs, with what was typed kept beside it (#632).
  SplitExpense _inGroup(SplitExpense e, SplitGroup g, SplitExpense? old) {
    if (_currency == g.currency) {
      // Fixed without touching the amount: what it was first paid in stays.
      final keep =
          old != null &&
          old.converted &&
          widget.initial?.id == g.id &&
          (e.amount - old.amount).abs() < 0.005;
      return inGroupCurrency(
        e,
        from: g.currency,
        to: g.currency,
        rate: 1,
      ).withOriginal(
        keep ? old.originalAmount : null,
        keep ? old.originalCurrency : null,
      );
    }
    final rate = _rateTo(g.currency, old);
    if (rate == null) {
      throw ApiException(
        message:
            'There is no rate from $_currency to ${g.currency} yet. Type the '
            'amount in ${currencyWords(g.currency)}, or try again once prices '
            'have loaded.',
        code: 'no_rate',
      );
    }
    return inGroupCurrency(e, from: _currency, to: g.currency, rate: rate);
  }

  /// Takes the split back: the payment counts in full again (or, if a
  /// friend paid, my share of it goes).
  Future<void> _remove() async {
    final old = widget.editing!;
    final groupId = widget.initial!.id;
    final repo = ref.read(repositoryProvider);
    setState(() => _busy = true);
    try {
      await (repo as SplitLedger).deleteSplitExpense(groupId, old.id);
      invalidateLedger(ref);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      final container = ProviderScope.containerOf(context);
      Navigator.of(context).pop();
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            persist: false,
            content: Text('Split removed: ${old.title}'),
            // Puts the same split back (same id), and my share with it.
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () async {
                await repo.addSplitExpense(groupId, old);
                invalidateLedgerIn(container);
              },
            ),
          ),
        );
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

  /// What [key]'s shares come to in the typed currency, for the line beside
  /// them.
  double _sharePreview(String key, double total) {
    if (total <= 0) return 0;
    final r = sharesFrom(SplitMode.shares, total, {
      for (final k in _order) k: _ctl(k).text,
    });
    return r.shares?[key] ?? 0;
  }

  /// How the shares stand, by amount or by %: null when split equally.
  /// [ok] once they add up to the total (or 100%); [wrong] when they
  /// cannot (more than the total, below zero), not just short of it.
  ({String text, bool ok, bool wrong})? _shareState() {
    if (_mode == SplitMode.equally || _order.length < 2) return null;
    final total = double.tryParse(_amount.text.replaceAll(',', '')) ?? 0;
    if (total <= 0) {
      return (text: 'Enter the amount first.', ok: false, wrong: false);
    }
    final p = sharesFrom(_mode, total, {
      for (final k in _order) k: _ctl(k).text,
    }, currency: _currency).problem;
    if (_mode == SplitMode.shares) {
      return (text: p ?? 'Split by shares.', ok: p == null, wrong: p != null);
    }
    return (
      text: p ?? 'Adds up.',
      ok: p == null,
      wrong: p != null && !p.endsWith('left to assign.'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final order = _order;
    final total = double.tryParse(_amount.text.replaceAll(',', '')) ?? 0;
    final each = order.isEmpty ? 0.0 : total / order.length;
    final shares = _shareState();
    final target = _targetCurrency;
    // Typed in another currency than the split is kept in: what it adds
    // there, at the rate it will be converted at.
    final rate = _currency == target ? null : _rateTo(target, widget.editing);
    return SheetScaffold(
      title: _editing ? 'Edit split' : 'Add expense',
      subtitle: _editing
          ? 'Change the amount, the people or the shares.'
          : widget.fromTransaction != null
          ? 'Your payment. Pick who shares it.'
          : 'Split equally, or give each person an exact share.',
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (shares != null) ...[
            _ShareStatus(shares.text, ok: shares.ok, wrong: shares.wrong),
            const SizedBox(height: Space.sm),
          ],
          PrimaryButton(
            key: const Key('split-save'),
            label: _editing ? 'Save changes' : 'Add expense',
            loading: _busy,
            // By amount or by %: saves once the shares add up.
            onPressed: shares == null || shares.ok ? _save : null,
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
            onChanged: (_) => setState(_fillRest),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              hintText: 'Amount',
              prefixIcon: HoldingCurrencyPrefix(
                value: _currency,
                onChanged: (c) => setState(() {
                  _currency = c;
                  _currencyPicked = true;
                  _fillRest();
                }),
              ),
              prefixIconConstraints: kCurrencyPrefixConstraints,
            ),
          ),
          if (_currency != target) ...[
            const SizedBox(height: Space.sm),
            Text(
              rate == null
                  ? 'No rate from $_currency to $target yet. It is kept in '
                        '${currencyWords(target)}.'
                  : '${total > 0 ? 'Adds ${Money.fmt(total * rate, target)}' : 'Kept in ${currencyWords(target)}'}'
                        '${_group == null ? '' : ' to ${_group!.name}'}, at '
                        '${rateText(rate, _currency, target)}.',
              key: const Key('split-converted'),
              style: context.tt.bodySmall!.copyWith(
                color: rate == null
                    ? context.pc.warning
                    : context.pc.textSecondary,
              ),
            ),
          ],
          // How it is shared, right under the amount (#497): equal to start
          // with; exact amounts, percentages or shares one tap away.
          const SizedBox(height: Space.lg),
          Segmented<SplitMode>(
            key: const Key('split-mode'),
            segments: {
              SplitMode.equally: 'Equally',
              SplitMode.amounts: 'Exact ${currencyLabel(_currency)}',
              SplitMode.percent: 'By %',
              SplitMode.shares: 'Shares',
            },
            segmentKey: (m) => ValueKey('split-mode-${m.name}'),
            value: _mode,
            onChanged: (m) => setState(() {
              final was = _mode;
              _mode = m;
              if (m == SplitMode.shares || was == SplitMode.shares) {
                // Shares start at 1 each; amounts or % start empty again.
                for (final k in _order) {
                  _ctl(k).text = m == SplitMode.shares ? '1' : '';
                  if (m == SplitMode.shares) {
                    _typedShares.add(k);
                  } else {
                    _typedShares.remove(k);
                  }
                }
              }
              _fillRest();
            }),
          ),
          const SizedBox(height: Space.sm),
          if (order.length < 2)
            Text(
              'Pick who shares it below.',
              key: const Key('split-pick-first'),
              style: context.tt.bodySmall,
            )
          else if (_mode == SplitMode.equally)
            Text(
              '${Money.fmt(each, _currency)} each',
              key: const Key('split-each'),
              style: context.tt.bodyMedium,
            )
          else ...[
            Text(switch (_mode) {
              SplitMode.amounts =>
                'Type what each person owes. The last one fills itself in.',
              SplitMode.percent =>
                'Type each person\'s %. The last one fills itself in.',
              _ => 'Give each person shares. 2 shares pays twice what 1 does.',
            }, style: context.tt.bodySmall),
            const SizedBox(height: Space.sm),
            for (final k in order)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.sm),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _nameOf(k),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.tt.bodyLarge,
                      ),
                    ),
                    if (_mode == SplitMode.shares)
                      Padding(
                        padding: const EdgeInsets.only(left: Space.sm),
                        child: Text(
                          Money.fmt(_sharePreview(k, total), _currency),
                          key: ValueKey('split-share-aed-${_nameOf(k)}'),
                          style: context.tt.bodyMedium?.copyWith(
                            color: context.pc.textSecondary,
                          ),
                        ),
                      ),
                    const SizedBox(width: Space.sm),
                    SizedBox(
                      width: _mode == SplitMode.shares ? 96 : 140,
                      child: TextField(
                        key: ValueKey('split-share-${_nameOf(k)}'),
                        controller: _ctl(k),
                        focusNode: _focusOf(k),
                        onChanged: (_) => setState(() {
                          // Their own value, even for the one left.
                          _typedShares.add(k);
                          if (_restKey == k) _restKey = null;
                          _fillRest();
                        }),
                        textAlign: TextAlign.end,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          hintText: switch (_mode) {
                            SplitMode.percent => '%',
                            SplitMode.shares => '1',
                            _ => '0.00',
                          },
                          prefixText: _mode == SplitMode.amounts
                              ? '${currencyLabel(_currency)} '
                              : null,
                          suffixText: switch (_mode) {
                            SplitMode.percent => '%',
                            SplitMode.shares => '×',
                            _ => null,
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: Space.xl),
          if (_realGroups.isNotEmpty) ...[
            Text('In a group?', style: context.tt.bodySmall),
            const SizedBox(height: Space.sm),
            SingleChildScrollView(
              key: const Key('split-group'),
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  Pill(
                    'No group',
                    key: const Key('split-group-none'),
                    selected: _group == null,
                    onTap: () => _pickGroup(null),
                  ),
                  for (final g in _realGroups) ...[
                    const SizedBox(width: Space.sm),
                    Pill(
                      '${g.emoji} ${g.name}',
                      key: ValueKey('split-group-${g.name}'),
                      selected: _group?.id == g.id,
                      onTap: () => _pickGroup(g),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: Space.md),
          ],
          Text(
            _group == null ? 'Split with' : 'Who is in it',
            style: context.tt.bodySmall,
          ),
          const SizedBox(height: Space.sm),
          Wrap(
            key: const Key('split-with'),
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              Pill(
                'You',
                key: const ValueKey('split-between-You'),
                selected: _picked.contains(_me),
                onTap: () => _toggle(_me),
              ),
              for (final p in _people)
                Pill(
                  p.name,
                  key: ValueKey('split-between-${p.name}'),
                  selected: _picked.contains(p.key),
                  onTap: () => _toggle(p.key),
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
          if (!_myPayment && order.length > 1) ...[
            const SizedBox(height: Space.xl),
            Text('Who paid?', style: context.tt.bodySmall),
            const SizedBox(height: Space.sm),
            Wrap(
              key: const Key('paid-by'),
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final k in order)
                  Pill(
                    _nameOf(k),
                    key: ValueKey('paid-by-${_nameOf(k)}'),
                    selected: _paidBy == k,
                    onTap: () => setState(() => _paidBy = k),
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
}

/// Live word on the shares, by amount or by %, just above the save button:
/// what is left to assign (amber), too much (red) or that it adds up (green).
class _ShareStatus extends StatelessWidget {
  const _ShareStatus(this.text, {required this.ok, required this.wrong});
  final String text;
  final bool ok;
  final bool wrong;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final over =
        text.startsWith('Shares are') || text.startsWith('Percentages');
    final color = ok
        ? c.positive
        : over
        ? c.negative
        : c.warning;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          ok ? Icons.check_circle_rounded : Icons.error_outline_rounded,
          size: 18,
          color: color,
        ),
        const SizedBox(width: Space.xs + 2),
        Flexible(
          child: Text(
            text,
            key: const Key('split-left'),
            style: context.tt.bodyMedium!.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
