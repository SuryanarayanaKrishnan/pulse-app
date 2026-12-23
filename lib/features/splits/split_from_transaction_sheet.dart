import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/splits_util.dart';
import '../transactions/payment_amount.dart';
import 'tx_split_row.dart';

/// "Split from a transaction": your recent payments in one list, one tap on
/// Split and the amount and merchant are already filled in.
///
/// With [group] (opened inside a group) the split goes to that group's people.
Future<void> showSplitFromTransaction(
  BuildContext context, {
  SplitGroup? group,
}) => showPulseSheet<void>(
  context,
  full: true,
  builder: (_) => SplitFromTransactionSheet(group: group),
);

/// Payments worth splitting: spending that is not excluded, a transfer, or
/// already in a split. Newest first.
List<Transaction> splittable(
  List<Transaction> all,
  List<SplitGroup> groups, {
  String query = '',
  int limit = 40,
}) {
  final q = query.trim().toLowerCase();
  final out = [
    for (final t in all)
      if (!t.isIncome &&
          !t.excluded &&
          t.transferKind == null &&
          !t.pendingHold &&
          splitForTransaction(groups, t.id) == null &&
          (q.isEmpty || t.merchant.toLowerCase().contains(q)))
        t,
  ]..sort((a, b) => b.date.compareTo(a.date));
  return out.take(limit).toList();
}

class SplitFromTransactionSheet extends ConsumerStatefulWidget {
  const SplitFromTransactionSheet({super.key, this.group});
  final SplitGroup? group;
  @override
  ConsumerState<SplitFromTransactionSheet> createState() => _State();
}

class _State extends ConsumerState<SplitFromTransactionSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(transactionsProvider).value ?? const <Transaction>[];
    final groups = ref.watch(splitGroupsProvider).value ?? const [];
    final rows = splittable(all, groups, query: _q);
    return SheetScaffold(
      title: widget.group == null
          ? 'Split from a transaction'
          : 'Split a payment with ${widget.group!.name}',
      subtitle: 'Pick a payment. Its amount and merchant are filled in.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('split-tx-search'),
            onChanged: (v) => setState(() => _q = v),
            decoration: const InputDecoration(
              hintText: 'Search payments',
              prefixIcon: Icon(Icons.search_rounded),
            ),
          ),
          const SizedBox(height: Space.md),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.xl),
              child: Text(
                _q.isEmpty
                    ? 'No payments left to split.'
                    : 'No payment matches "$_q".',
                textAlign: TextAlign.center,
                style: context.tt.bodyMedium!.copyWith(
                  color: context.pc.textSecondary,
                ),
              ),
            )
          else
            RowGroup(
              padding: EdgeInsets.zero,
              indent: ListRow.leadingInset,
              children: [
                for (final t in rows)
                  ListRow(
                    key: ValueKey('split-tx-${t.id}'),
                    leading: MerchantMark.forTx(t),
                    title: t.merchant,
                    subtitle:
                        '${DateFormat('d MMM').format(t.date)} · ${paymentAmountPlain(t)}',
                    trailing: TextAction('Split', onTap: () => _split(t)),
                    onTap: () => _split(t),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// The split sheet opens on top, so after saving you are back in this list
  /// with that payment gone, ready for the next one.
  Future<void> _split(Transaction t) =>
      startSplitFromTransaction(context, ref, t, group: widget.group);
}
