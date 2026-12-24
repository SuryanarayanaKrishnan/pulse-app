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
import 'payment_currency.dart';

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

  /// The currency the field starts in (#633): the one the payment is shown
  /// in on its row (#635), when that is one a payment can be typed in (AED
  /// or INR); otherwise (a USD payment shown as USD) the home currency, as
  /// before (#583). With AED at home that is AED, as before.
  late final String _startCurrency = isTypedCurrency(widget.tx.shownCurrency)
      ? widget.tx.shownCurrency
      : widget.tx.homeCurrency;

  /// The amount the field starts from, in [_startCurrency].
  late final double _start = _startCurrency == widget.tx.shownCurrency
      ? widget.tx.shownAmount
      : widget.tx.homeAmount ?? widget.tx.amount;
  late final _amount = TextEditingController(text: _typed(_start));

  /// The currency on the switch: [_startCurrency] until it is tapped.
  late String _currency = _startCurrency;

  /// True once the person types in the amount field. Until then a tap on
  /// the switch shows the payment's own figure in that currency (₹500 for
  /// a payment of ₹500 shown as its AED figure), so a tap alone never turns
  /// AED 22.10 into ₹22.10.
  bool _amountTyped = false;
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

  static int _cents(double v) => (v * 100).round();

  /// The payment's own figure in [ccy]: what was charged, what its row
  /// shows, its home figure, or else what was charged at today's rate. Null
  /// with no rate.
  double? _figureIn(String ccy) {
    final tx = widget.tx;
    if (ccy == tx.chargedCurrency) return tx.chargedAmount;
    if (ccy == tx.shownCurrency) return tx.shownAmount;
    if (ccy == tx.homeCurrency && tx.homeAmount != null) return tx.homeAmount;
    return convertPaid(
      tx.chargedAmount,
      tx.chargedCurrency,
      ccy,
      ref.read(homeMoneyProvider).book,
    );
  }

  /// [amount] in [ccy] is what the payment already is: its start figure,
  /// what was charged, or its home figure. Saving that changes nothing (a
  /// tap on the switch alone is not an edit).
  bool _unchanged(String ccy, double amount) {
    final tx = widget.tx;
    final c = _cents(amount);
    return (ccy == _startCurrency && c == _cents(_start)) ||
        (ccy == tx.chargedCurrency && c == _cents(tx.chargedAmount)) ||
        (ccy == tx.currency && c == _cents(tx.amount)) ||
        (ccy == tx.homeCurrency &&
            tx.homeAmount != null &&
            c == _cents(tx.homeAmount!));
  }

  void _switchCurrency(String ccy) {
    setState(() {
      _currency = ccy;
      if (_amountTyped) return;
      final figure = _figureIn(ccy);
      if (figure != null) _amount.text = _typed(figure);
    });
  }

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
    // The same number typed in the other currency is a change: "it was AED
    // 500, not ₹500" (#633). The payment's own figure in either is not.
    final amountChanged = _amountTyped && !_unchanged(_currency, amt);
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
            currency: amountChanged ? _currency : null,
          );
      Haptics.success();
      if (!mounted) return;
      Navigator.of(context).pop<TxEditResult>((
        tx: tx.copyWith(
          merchant: nameChanged ? name : null,
          // A new amount in the home currency drops the converted original.
          // One in the currency the payment is already held in (no original
          // beside it) keeps it. Any other (₹ typed on a payment held as its
          // AED figure) leaves the figures to the reloaded ledger, which
          // converts it.
          amount:
              amountChanged &&
                  (_currency == tx.homeCurrency ||
                      (_currency == tx.currency && tx.foreign == null))
              ? amt
              : null,
          date: when,
          clearForeign: amountChanged && _currency == tx.homeCurrency,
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
    // What was charged, when the field cannot say it: "Charged as USD
    // 20.00" (#635).
    final home = ref.watch(homeCurrencyProvider).code;
    final charged = tx.chargedCurrency;
    final onCard = (ref.watch(myCardsProvider).value ?? const <CreditCard>[])
        .any((c) => c.id == tx.cardId);
    final fxLine = paidCurrencyLine(
      amount: _parsed,
      currency: _currency,
      home: home,
      book: ref.watch(homeMoneyProvider).book,
      cardBills: onCard && !tx.isIncome ? 'AED' : null,
    );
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
          AmountWithCurrency(
            currency: _currency,
            keyPrefix: 'tx_edit_currency',
            onCurrency: _switchCurrency,
            field: TextField(
              key: const Key('tx_edit_amount'),
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                hintText: 'Amount',
                // In the currency on the switch beside it (#633).
                prefixIcon: CurrencyPrefix(Money.symbolFor(_currency)),
                prefixIconConstraints: kCurrencyPrefixConstraints,
              ),
              onChanged: (_) => setState(() => _amountTyped = true),
              onSubmitted: (_) => _save(),
            ),
          ),
          if (charged != _currency) ...[
            const SizedBox(height: Space.xs),
            Text(
              'Charged as ${Money.fmt(tx.chargedAmount, charged)}. '
              'A new amount here is in $_currency.',
              key: const Key('tx_edit_fx_note'),
              style: context.tt.bodySmall,
            ),
          ],
          if (fxLine != null) ...[
            const SizedBox(height: Space.xs),
            Text(
              fxLine,
              key: const Key('tx_edit_fx_line'),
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
