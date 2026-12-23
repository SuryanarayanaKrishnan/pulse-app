import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/move_chain.dart';
import '../../data/providers.dart';

/// On a payment that is one side of a move between your own accounts: where
/// the money went or came from, the rate it got, what it cost, and the whole
/// way when it moved on (UAE to NRE to a local account).
class MoveRows extends ConsumerWidget {
  const MoveRows({super.key, required this.tx});
  final Transaction tx;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(transactionsProvider).value ?? const [];
    final chain = moveChain(tx, all);
    final hop = chain
        .where((h) => h.out.id == tx.id || h.into.id == tx.id)
        .firstOrNull;
    if (hop == null) return const SizedBox.shrink();
    final other = hop.out.id == tx.id ? hop.into : hop.out;
    final cross = hop.out.shownCurrency != hop.into.shownCurrency;
    Widget value(String s) => Text(s, style: context.tt.bodyMedium);
    return Column(
      children: [
        ListRow(
          key: const Key('move_other_side'),
          dense: true,
          title: hop.out.id == tx.id ? 'Reached' : 'Came out of',
          subtitle: other.accountLabel,
          stackTrailingOnLargeText: true,
          trailing: value(Money.fmt(other.shownAmount, other.shownCurrency)),
        ),
        if (cross && hop.out.shownAmount > 0)
          ListRow(
            key: const Key('move_rate'),
            dense: true,
            title: 'Rate you got',
            stackTrailingOnLargeText: true,
            trailing: value(
              '${Money.fmt(hop.into.shownAmount / hop.out.shownAmount, hop.into.shownCurrency)}'
              ' for ${Money.fmt(1, hop.out.shownCurrency, decimals: false)}',
            ),
          ),
        if (hop.out.moveFee case final fee?)
          ListRow(
            key: const Key('move_fee'),
            dense: true,
            title: 'Taken on the way',
            stackTrailingOnLargeText: true,
            trailing: value(Money.fmt(fee, hop.out.shownCurrency)),
          ),
        if (chain.length > 1)
          ListRow(
            key: const Key('move_chain'),
            dense: true,
            title: 'The whole way',
            subtitle: [
              chain.first.out.accountLabel,
              for (final h in chain) h.into.accountLabel,
            ].join(' → '),
            subtitleMaxLines: 4,
          ),
      ],
    );
  }
}
