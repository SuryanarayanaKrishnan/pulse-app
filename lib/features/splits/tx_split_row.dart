import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/splits_util.dart';
import 'create_group_sheet.dart';
import 'quick_split.dart';
import 'splits_screen.dart';

/// Split a payment you already have: pick a group (making one the first
/// time), amount and merchant come filled in.
Future<void> startSplitFromTransaction(
  BuildContext context,
  WidgetRef ref,
  Transaction tx, {
  bool newPerson = false,
  SplitGroup? group,
}) async {
  var groups = ref.read(splitGroupsProvider).value ?? const <SplitGroup>[];
  if (groups.isEmpty) {
    final made = await showCreateGroupSheet(context);
    if (made == null || !context.mounted) return;
    groups = await ref.read(splitGroupsProvider.future);
  }
  if (groups.isEmpty || !context.mounted) return;
  await showPulseSheet<void>(
    context,
    full: true,
    builder: (_) => AddSplitSheet(
      groups: groups,
      initial: group,
      fromTransaction: tx,
      newPerson: newPerson,
    ),
  );
}

/// "Split with Ali" on a payment, or where its split stands once there is
/// one. One tap on a person splits it half and half; "Someone else" opens the
/// full sheet (other amounts, more people, a new friend).
class TxSplitRow extends ConsumerWidget {
  const TxSplitRow({super.key, required this.tx});
  final Transaction tx;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(splitGroupsProvider).value ?? const [];
    final link = splitForTransaction(groups, tx.id);
    final icon = Icon(
      Icons.call_split_rounded,
      size: 22,
      color: context.pc.textSecondary,
    );
    if (link != null) {
      final (g, e) = link;
      final mine = shareOf(e, 'me');
      final others = [
        for (final m in g.members)
          if (m.id != 'me' &&
              (e.participants.contains(m.id) || e.paidBy == m.id))
            m.name,
      ];
      final who = others.length == 1 ? others.single : g.title;
      final payer = g.member(e.paidBy)?.name ?? 'Someone';
      return ListRow(
        key: const Key('tx_split_linked'),
        dense: true,
        leading: icon,
        title: 'Split with $who',
        // In the group's currency (#632), which may not be the payment's.
        subtitle: e.paidBy == 'me'
            ? (others.length == 1
                  ? shareLine(e.amount, mine, who, currency: g.currency)
                  : 'Your share ${Money.fmt(mine, g.currency)} · others owe you ${Money.fmt(e.amount - mine, g.currency)}')
            : 'Your share ${Money.fmt(mine, g.currency)} · $payer paid',
        // Split with the wrong person or the wrong amount: fix it here.
        chevron: canEditSplits(ref),
        onTap: canEditSplits(ref)
            ? () => showEditSplit(context, ref, g, e)
            : null,
      );
    }
    if (tx.isIncome || tx.excluded || tx.isOwnTransfer) {
      return const SizedBox.shrink();
    }
    final people = splitPeople(groups);
    return Padding(
      key: const Key('tx_split_start'),
      padding: const EdgeInsets.symmetric(
        horizontal: Space.gutter,
        vertical: Space.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              icon,
              const SizedBox(width: Space.md),
              Expanded(
                child: Text('Split half with', style: context.tt.bodyLarge),
              ),
            ],
          ),
          const SizedBox(height: Space.sm),
          SplitWithChips(
            people: people,
            max: 3,
            newLabel: people.isEmpty ? 'Split this' : 'Someone else',
            onPick: (p) => p == null
                ? startSplitFromTransaction(
                    context,
                    ref,
                    tx,
                    // "Someone else": straight to typing their name.
                    newPerson: people.isNotEmpty,
                  )
                : quickSplitAndTell(context, ref, tx, p),
          ),
        ],
      ),
    );
  }
}
