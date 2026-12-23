import 'models.dart';

/// One hop of money between the person's own accounts.
typedef MoveHop = ({Transaction out, Transaction into});

/// How long after money lands its next move still counts as the same journey.
const chainGap = Duration(days: 7);

/// The hops [tx] belongs to, in order: UAE to NRE, then NRE to a local
/// account (#702). Each hop is a linked pair. Two hops follow on when the
/// second leaves the account the first reached, within [chainGap], for no
/// more than what arrived. Empty when [tx] is not linked.
List<MoveHop> moveChain(Transaction tx, List<Transaction> all) {
  final byId = {for (final t in all) t.id: t};
  final hops = <MoveHop>[
    for (final t in all)
      if (!t.isIncome && byId[t.linkedTo] != null)
        (out: t, into: byId[t.linkedTo]!),
  ]..sort((a, b) => a.out.date.compareTo(b.out.date));
  final start = hops
      .where((h) => h.out.id == tx.id || h.into.id == tx.id)
      .firstOrNull;
  if (start == null) return const [];
  bool follows(MoveHop a, MoveHop b) {
    if (a.into.cardId != b.out.cardId) return false;
    if (a.into.chargedCurrency != b.out.chargedCurrency) return false;
    final gap = b.out.date.difference(a.into.date);
    return gap >= const Duration(days: -1) &&
        gap <= chainGap &&
        b.out.chargedAmount <= a.into.chargedAmount + 0.004;
  }

  final chain = [start];
  final used = {start.out.id};
  while (true) {
    final next = hops
        .where((h) => !used.contains(h.out.id) && follows(chain.last, h))
        .firstOrNull;
    if (next == null) break;
    chain.add(next);
    used.add(next.out.id);
  }
  while (true) {
    final before = hops
        .where((h) => !used.contains(h.out.id) && follows(h, chain.first))
        .lastOrNull;
    if (before == null) break;
    chain.insert(0, before);
    used.add(before.out.id);
  }
  return chain;
}
