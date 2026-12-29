import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/router/router.dart';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/splits_util.dart';
import 'edit_group_sheet.dart';
import 'share_group.dart';
import 'split_currency.dart';
import 'split_from_transaction_sheet.dart';
import 'split_widgets.dart';
import 'splits_screen.dart';

/// Add to a group, two ways: one of my own payments (already on the
/// ledger, amount and merchant filled in), or an expense typed in (someone
/// else paid, or cash).
Future<void> addToGroup(BuildContext context, WidgetRef ref, SplitGroup g) =>
    showPulseSheet<void>(
      context,
      builder: (sheet) => SheetScaffold(
        title: 'Add to ${g.name}',
        child: RowGroup(
          padding: EdgeInsets.zero,
          indent: ListRow.leadingInset,
          children: [
            ListRow(
              key: const Key('group-add-from-payments'),
              leading: IconWell(
                Icons.receipt_long_outlined,
                color: sheet.pc.accent,
              ),
              title: 'One of my payments',
              subtitle: 'Pick it from your transactions',
              chevron: true,
              onTap: () {
                Navigator.of(sheet).pop();
                showSplitFromTransaction(context, group: g);
              },
            ),
            ListRow(
              key: const Key('group-add-new'),
              leading: IconWell(Icons.edit_outlined, color: sheet.pc.accent),
              title: 'Someone else paid',
              subtitle: 'Or cash: type the amount',
              chevron: true,
              onTap: () {
                Navigator.of(sheet).pop();
                showPulseSheet<void>(
                  context,
                  full: true,
                  builder: (_) => AddSplitSheet(
                    groups: ref.read(splitGroupsProvider).value ?? [g],
                    initial: g,
                    someoneElsePaid: true,
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );

/// One group: your balance, who owes whom (with Aani status), expenses.
class GroupScreen extends ConsumerWidget {
  const GroupScreen({super.key, required this.groupId});
  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(splitGroupsProvider);
    final g = groups.value?.where((x) => x.id == groupId).firstOrNull;
    return Scaffold(
      appBar: AppBar(
        title: Text(g?.title ?? ''),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => context.popOrHome(),
        ),
        actions: [
          if (g != null && canEditSplits(ref))
            IconButton(
              key: const Key('group-edit'),
              tooltip: 'Edit group',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () async {
                final result = await showPulseSheet<String>(
                  context,
                  builder: (_) => EditGroupSheet(group: g),
                );
                if (result == groupDeleted && context.mounted) {
                  context.popOrHome();
                }
              },
            ),
          if (g != null)
            IconButton(
              tooltip: 'Add expense',
              icon: const Icon(Icons.add_rounded),
              onPressed: () => addToGroup(context, ref, g),
            ),
        ],
      ),
      body: g == null
          ? (groups.isLoading
                ? const SkeletonList(rows: 4)
                : const EmptyState(
                    icon: Icons.people_outline_rounded,
                    title: 'Group not found',
                    message: 'It may have been deleted.',
                  ))
          : _Body(g),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body(this.g);
  final SplitGroup g;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final bal = groupBalances(g);
    final mine = bal['me'] ?? 0;
    final plan = simplifyDebts(bal);
    final others = g.members.where((m) => m.id != 'me').toList();
    // Every amount here is in the group's own currency (#632).
    String m$(num v, {bool decimals = true}) =>
        Money.fmt(v, g.currency, decimals: decimals);

    Widget memberRow(Member m) {
      final iOwe = plan
          .where((s) => s.from == 'me' && s.to == m.id)
          .firstOrNull;
      final owesMe = plan
          .where((s) => s.from == m.id && s.to == 'me')
          .firstOrNull;
      String subtitle;
      Color? subColor;
      Widget? trailing;
      if (iOwe != null) {
        final pending = pendingSettlement(g, 'me', m.id);
        if (pending != null) {
          subtitle =
              'You paid ${m$(pending.amount)} via ${payVia(g.currency)} · waiting for ${m.name}';
          subColor = c.textSecondary;
        } else {
          subtitle = 'You owe ${m$(iOwe.amount)}';
          trailing = TextAction(
            'Settle',
            onTap: () =>
                showAaniSheet(context, group: g, payee: m, amount: iOwe.amount),
          );
        }
      } else if (owesMe != null) {
        final pending = pendingSettlement(g, m.id, 'me');
        if (pending != null) {
          subtitle =
              'Says they paid ${m$(pending.amount)} via ${payVia(g.currency)}';
          subColor = c.warning;
          trailing = TextAction(
            'Confirm',
            onTap: () => confirmReceived(context, ref, g, pending),
          );
        } else {
          subtitle = 'Owes you ${m$(owesMe.amount)}';
          subColor = c.positive;
          trailing = TextAction(
            'Remind',
            color: c.textSecondary,
            onTap: () => SharePlus.instance.share(
              ShareParams(
                text:
                    'Hi ${m.name}, ${m$(owesMe.amount)} for ${g.name}. '
                    '${payVia(g.currency)} works best. Thanks!',
              ),
            ),
          );
        }
      } else {
        subtitle = 'Settled with you';
      }
      return ListRow(
        key: ValueKey('group-member-${m.id}'),
        leading: MemberAvatar(m),
        title: m.name,
        subtitle: subtitle,
        subtitleColor: subColor,
        trailing: trailing,
        // Fix a name, or take someone out who is in nothing.
        onTap: canEditSplits(ref)
            ? () => showPulseSheet<void>(
                context,
                builder: (_) => EditMemberSheet(group: g, member: m),
              )
            : null,
      );
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: Space.xxxl),
      children: [
        const SizedBox(height: Space.lg),
        HeroNumber(
          label: mine.abs() < 0.01
              ? 'You are settled'
              : (mine > 0 ? 'You are owed' : 'You owe'),
          value: mine.abs(),
          currency: g.currency,
          color: mine > 0.005 ? c.positive : null,
          caption:
              '${g.expenses.length} ${g.expenses.length == 1 ? 'expense' : 'expenses'} · ${m$(g.total, decimals: false)} in total, in ${currencyWords(g.currency)}',
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.sm,
            Space.gutter,
            0,
          ),
          child: PrimaryButton(
            key: const Key('group-add-expense'),
            label: 'Add expense',
            icon: Icons.add_rounded,
            onPressed: () => addToGroup(context, ref, g),
          ),
        ),
        SyncGroupOnOpen(g.id),
        const SectionHeader('People'),
        RowGroup(
          indent: ListRow.leadingInset,
          children: [
            for (final m in others) memberRow(m),
            InviteRow(g),
            ListRow(
              leading: IconWell(Icons.person_add_alt_outlined, color: c.calm),
              title: 'Add people',
              titleStyle: context.tt.bodyLarge!.copyWith(color: c.accent),
              onTap: () => showPulseSheet<void>(
                context,
                full: true,
                builder: (_) => ContactPickerSheet(group: g),
              ),
            ),
          ],
        ),
        if (others.any((m) => m.onPulse))
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.sm,
              Space.gutter,
              0,
            ),
            child: Row(
              children: [
                Dot(c.accent),
                const SizedBox(width: Space.sm),
                Text(
                  'On Pulse: sees this group and confirms payments',
                  style: context.tt.bodySmall,
                ),
              ],
            ),
          ),
        const SectionHeader('Expenses'),
        RowGroup(
          indent: ListRow.leadingInset,
          children: [
            for (final e in g.expenses)
              ListRow(
                key: ValueKey('group-expense-${e.id}'),
                leading: MerchantMark(
                  merchant: e.title,
                  category: SpendCategory.other,
                ),
                title: e.title,
                // Paid in another currency: what was paid, beside the
                // converted amount the group counts.
                subtitle: e.converted
                    ? '${g.member(e.paidBy)?.name ?? 'Someone'} paid ${Money.fmt(e.originalAmount!, e.originalCurrency!)} · ${DateFormat('d MMM').format(e.date)}'
                    : '${g.member(e.paidBy)?.name ?? 'Someone'} paid · ${DateFormat('d MMM').format(e.date)}',
                subtitleMaxLines: 2,
                trailing: _ExpenseEffect(e, currency: g.currency),
                // Wrong amount, wrong people: one tap to fix it.
                onTap: canEditSplits(ref)
                    ? () => showEditSplit(context, ref, g, e)
                    : null,
              ),
            for (final s in g.settlements)
              ListRow(
                title:
                    '${g.member(s.from)?.name ?? '?'} paid ${g.member(s.to)?.name ?? '?'}',
                subtitle:
                    '${payVia(g.currency)} · ${s.status == SettlementStatus.confirmed ? 'confirmed' : 'awaiting confirmation'} · ${DateFormat('d MMM').format(s.date)}',
                trailing: Text(
                  m$(s.amount),
                  style: PulseTheme.amount(c.textSecondary),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// What an expense means for you: the total in the corner, and under it what
/// you lent or owe, so the list reads without opening anything.
class _ExpenseEffect extends StatelessWidget {
  const _ExpenseEffect(this.e, {required this.currency});
  final SplitExpense e;

  /// The group's currency, which [e]'s amounts are in.
  final String currency;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final mine = shareOf(e, 'me');
    final lent = e.paidBy == 'me' ? e.amount - mine : 0.0;
    final owe = e.paidBy == 'me' ? 0.0 : mine;
    final (text, color) = lent > 0.005
        ? ('you lent ${Money.fmt(lent, currency, decimals: false)}', c.positive)
        : owe > 0.005
        ? (
            'you owe ${Money.fmt(owe, currency, decimals: false)}',
            c.textSecondary,
          )
        : ('not involved', c.textTertiary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          Money.fmt(e.amount, currency),
          style: PulseTheme.amount(c.textPrimary),
        ),
        Text(text, style: context.tt.labelSmall!.copyWith(color: color)),
      ],
    );
  }
}
