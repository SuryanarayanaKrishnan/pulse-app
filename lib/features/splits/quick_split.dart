import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/analytics/analytics.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/local/splits_store.dart' show NewGroupMember;
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart';
import '../../data/splits_util.dart';

/// One tap: split your payment [tx] half and half with [person]. Only your
/// half then counts in your budget; the other half shows as owed to you.
Future<SplitExpense> splitHalfWith(
  PulseRepository repo,
  Transaction tx,
  SplitPerson person,
) => repo.addSplitExpense(person.groupId, halfWith(tx, person));

/// Someone you have not split with before: a two-person group, you and
/// them, kept on this phone.
Future<SplitPerson> addSplitPerson(PulseRepository repo, String name) async {
  final clean = name.trim();
  final g = await repo.createSplitGroup(
    name: clean,
    emoji: '🙂',
    members: [NewGroupMember(name: clean)],
  );
  final m = g.members.firstWhere((m) => m.id != 'me');
  return SplitPerson(groupId: g.id, memberId: m.id, name: m.name);
}

/// The line under a split: what is yours and what they owe, in plain words.
String shareLine(double amount, double mine, String name) =>
    'Your share ${Money.aed(mine)} · $name owes you ${Money.aed(amount - mine)}';

/// Split [tx] with [person] and say so, with Undo. Used by the one-tap
/// buttons on a payment.
Future<void> quickSplitAndTell(
  BuildContext context,
  WidgetRef ref,
  Transaction tx,
  SplitPerson person,
) async {
  final repo = ref.read(repositoryProvider);
  final container = ProviderScope.containerOf(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final SplitExpense saved;
  try {
    saved = await splitHalfWith(repo, tx, person);
  } on Object {
    messenger?.showSnackBar(
      const SnackBar(content: Text('Could not split that. Try again.')),
    );
    return;
  }
  ref.read(analyticsProvider).track(AnalyticsEvent.splitExpenseAdded);
  invalidateLedger(ref);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(shareLine(tx.amount, tx.amount / 2, person.name)),
        action: repo is SplitLedger
            ? SnackBarAction(
                label: 'Undo',
                onPressed: () async {
                  await (repo as SplitLedger).deleteSplitExpense(
                    person.groupId,
                    saved.id,
                  );
                  invalidateLedgerIn(container);
                },
              )
            : null,
      ),
    );
}

/// The "Split with" row of buttons: the people you split with most, then
/// "Someone new". [selected] is highlighted; [onPick] gets the person (or
/// null for Someone new).
class SplitWithChips extends StatelessWidget {
  const SplitWithChips({
    super.key,
    required this.people,
    required this.onPick,
    this.selected,
    this.max = 4,
    this.newLabel = 'Someone new',
  });
  final List<SplitPerson> people;
  final void Function(SplitPerson? person) onPick;
  final String? selected;
  final int max;
  final String newLabel;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: Space.sm,
    runSpacing: Space.sm,
    children: [
      for (final p in people.take(max))
        Pill(
          p.name,
          key: ValueKey('split-with-${p.name}'),
          selected: selected == p.name,
          onTap: () => onPick(p),
        ),
      Pill(
        newLabel,
        key: const Key('split-with-new'),
        icon: Icons.add_rounded,
        selected: false,
        onTap: () => onPick(null),
      ),
    ],
  );
}

/// One tap: everything between you and [name] is settled (they paid you
/// back, or you paid them). Says so, with Undo.
Future<void> settleUpAndTell(
  BuildContext context,
  WidgetRef ref,
  List<SplitGroup> groups,
  String name,
  double balance,
) async {
  final repo = ref.read(repositoryProvider);
  final container = ProviderScope.containerOf(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final done = <(String, String)>[];
  try {
    for (final (groupId, s) in settleUpWith(groups, name)) {
      final rec = await repo.markSettlementPaid(
        groupId,
        from: s.from,
        to: s.to,
        amount: s.amount,
      );
      await repo.confirmSettlement(groupId, rec.id);
      done.add((groupId, rec.id));
    }
  } on Object {
    messenger?.showSnackBar(
      const SnackBar(content: Text('Could not settle that. Try again.')),
    );
  }
  if (done.isEmpty) return;
  ref.read(analyticsProvider).track(AnalyticsEvent.firstSplitSettled);
  invalidateLedger(ref);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          balance > 0
              ? '$name paid you back ${Money.aed(balance)}'
              : 'You paid $name back ${Money.aed(-balance)}',
        ),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            for (final (g, id) in done) {
              await repo.undoSettlement(g, id);
            }
            invalidateLedgerIn(container);
          },
        ),
      ),
    );
}
