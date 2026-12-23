import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/user_edits.dart' show onDay;
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/api/api_exception.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/home_currency_providers.dart';

/// What saving [EditTxSheet] did: the payment as it is now, and what puts it
/// back (the Undo).
typedef TxEditResult = ({Transaction tx, TxEditUndo undo});

/// Fix a payment Pulse captured: its name, amount and day. What Pulse read
/// is a draft; once you change it, your version stays (later alerts and
/// statement lines for it keep your fix). Pops with a [TxEditResult], or
/// null when nothing changed.
class EditTxSheet extends ConsumerStatefulWidget {
  const EditTxSheet({super.key, required this.tx});
  final Transaction tx;

  @override
  ConsumerState<EditTxSheet> createState() => _EditTxSheetState();
}

class _EditTxSheetState extends ConsumerState<EditTxSheet> {
  late final _merchant = TextEditingController(text: widget.tx.merchant);
  // The amount as the home currency has it (#583): a new amount is saved in
  // the home currency, so the field starts from the same figure. For AED it
  // is the amount itself.
  late final double _start = widget.tx.homeAmount ?? widget.tx.amount;
  late final _amount = TextEditingController(text: _typed(_start));
  late DateTime _date = widget.tx.date.toLocal();
  bool _busy = false;

  static String _typed(double a) =>
      a == a.roundToDouble() ? '${a.round()}' : a.toStringAsFixed(2);

  @override
  void dispose() {
    _merchant.dispose();
    _amount.dispose();
    super.dispose();
  }

  double? get _parsed => Money.parseTyped(_amount.text);

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final first = DateTime(now.year - 5);
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: _date.isBefore(first) ? _date : first,
      lastDate: _date.isAfter(now) ? _date : now,
    );
    if (d != null && mounted) setState(() => _date = d);
  }

  Future<void> _save() async {
    final tx = widget.tx;
    final amt = _parsed;
    final name = _merchant.text.trim();
    if (amt == null || name.isEmpty || _busy) return;
    final nameChanged = name != tx.merchant;
    final amountChanged = (amt * 100).round() != (_start * 100).round();
    final dateChanged = !_sameDay(_date, tx.date.toLocal());
    if (!nameChanged && !amountChanged && !dateChanged) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _busy = true);
    final when = dateChanged ? onDay(tx.date, _date) : null;
    try {
      final undo = await ref
          .read(repositoryProvider)
          .editTransaction(
            tx.id,
            merchant: nameChanged ? name : null,
            amount: amountChanged ? amt : null,
            date: when,
          );
      Haptics.success();
      if (!mounted) return;
      Navigator.of(context).pop<TxEditResult>((
        tx: tx.copyWith(
          merchant: nameChanged ? name : null,
          amount: amountChanged ? amt : null,
          date: when,
          clearForeign: amountChanged,
          edited: true,
          reviewed: true,
        ),
        undo: undo,
      ));
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            e is ApiException && e.code != 'unknown'
                ? e.message
                : 'Could not save your changes. Try again.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tx = widget.tx;
    final ok = _parsed != null && _merchant.text.trim().isNotEmpty;
    // What was charged, when the field (in the home currency) cannot say
    // it: "Charged as USD 20.00" (#635).
    final home = ref.watch(homeCurrencyProvider).code;
    final charged = tx.chargedCurrency;
    return SheetScaffold(
      title: 'Edit payment',
      subtitle:
          'Fix anything Pulse got wrong. Your version stays, even when the '
          'bank\'s alert or statement arrives later.',
      footer: PrimaryButton(
        key: const Key('tx_edit_save'),
        label: 'Save',
        loading: _busy,
        onPressed: ok ? _save : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('tx_edit_merchant'),
            controller: _merchant,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              hintText: tx.isIncome ? 'From' : 'Paid to',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('tx_edit_amount'),
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              hintText: 'Amount',
              // A new amount is in the home currency (#580, #583).
              prefixIcon: CurrencyPrefix(
                ref.watch(homeCurrencyProvider).symbol,
              ),
              prefixIconConstraints: kCurrencyPrefixConstraints,
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
          ),
          if (charged != home) ...[
            const SizedBox(height: Space.xs),
            Text(
              'Charged as ${Money.fmt(tx.chargedAmount, charged)}. '
              'A new amount here is in $home.',
              key: const Key('tx_edit_fx_note'),
              style: context.tt.bodySmall,
            ),
          ],
          const SizedBox(height: Space.md),
          ListRow(
            key: const Key('tx_edit_date'),
            dense: true,
            title: 'Date',
            trailing: Text(
              DateFormat('EEE d MMM yyyy').format(_date),
              style: context.tt.bodyMedium,
            ),
            chevron: true,
            onTap: _pickDate,
          ),
        ],
      ),
    );
  }
}
