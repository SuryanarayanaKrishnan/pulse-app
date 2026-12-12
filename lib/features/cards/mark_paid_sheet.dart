import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/api/api_exception.dart';
import '../../data/card_util.dart';
import '../../data/models.dart';
import '../../data/providers.dart';

/// "I paid this card": the full amount, the minimum or another amount, on a
/// day. The bank's own text or email for the same payment later joins it,
/// and a payment Pulse already saw is not added twice.
Future<void> showMarkPaid(BuildContext context, CreditCard card) =>
    showPulseSheet<void>(context, builder: (_) => MarkPaidSheet(card: card));

enum _Pick { full, minimum, other }

class MarkPaidSheet extends ConsumerStatefulWidget {
  const MarkPaidSheet({super.key, required this.card});
  final CreditCard card;

  @override
  ConsumerState<MarkPaidSheet> createState() => _MarkPaidSheetState();
}

class _MarkPaidSheetState extends ConsumerState<MarkPaidSheet> {
  late final DueInfo _due = dueInfo(widget.card);
  late _Pick _pick = _due.totalDue > 0 ? _Pick.full : _Pick.other;
  final _other = TextEditingController();
  DateTime _date = DateTime.now();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  double? get _amount => switch (_pick) {
    _Pick.full => _due.totalDue > 0 ? _due.totalDue : null,
    _Pick.minimum => _due.minDue > 0 ? _due.minDue : null,
    _Pick.other => () {
      final a = double.tryParse(_other.text.trim().replaceAll(',', ''));
      return (a == null || a <= 0 || !a.isFinite) ? null : a;
    }(),
  };

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: now.subtract(const Duration(days: 60)),
      lastDate: now,
    );
    if (d != null) setState(() => _date = d);
  }

  Future<void> _save() async {
    final amount = _amount;
    if (amount == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final now = DateTime.now();
      final today = DateUtils.isSameDay(_date, now);
      final r = await ref
          .read(repositoryProvider)
          .markCardPaid(
            accountId: widget.card.id,
            amount: amount,
            date: today
                ? null
                : DateTime(_date.year, _date.month, _date.day, 12),
          );
      invalidateWallet(ref);
      if (mounted) Navigator.of(context).pop();
      final on = DateFormat('d MMM').format(r.transaction.date);
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            persist: false,
            content: Text(
              r.alreadyLogged
                  ? 'Already there: ${Money.aed(r.transaction.amount)} paid on $on. Nothing new added.'
                  : 'Marked ${Money.aed(amount)} as paid. A bank text or email for it joins this one.',
            ),
          ),
        );
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } on Object {
      setState(() => _error = 'Could not save that. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final today = DateUtils.isSameDay(_date, DateTime.now());
    return SheetScaffold(
      title: 'Mark as paid',
      subtitle: widget.card.name,
      footer: PrimaryButton(
        key: const Key('mark_paid_save'),
        label: _amount == null
            ? 'Mark as paid'
            : 'Mark ${Money.aed(_amount!)} as paid',
        loading: _busy,
        onPressed: _amount == null ? null : _save,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RowGroup(
            padding: EdgeInsets.zero,
            children: [
              if (_due.totalDue > 0)
                _choice(
                  _Pick.full,
                  'Full amount',
                  'No interest',
                  Money.aed(_due.totalDue),
                ),
              if (_due.minDue > 0)
                _choice(
                  _Pick.minimum,
                  'Minimum',
                  'Interest on the rest',
                  Money.aed(_due.minDue),
                ),
              _choice(_Pick.other, 'Another amount', null, null),
            ],
          ),
          if (_pick == _Pick.other) ...[
            const SizedBox(height: Space.md),
            TextField(
              key: const Key('mark_paid_amount'),
              controller: _other,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                hintText: 'Amount you paid',
                prefixIcon: CurrencyPrefix('AED'),
                prefixIconConstraints: kCurrencyPrefixConstraints,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
          const SizedBox(height: Space.md),
          RowGroup(
            padding: EdgeInsets.zero,
            children: [
              ListRow(
                dense: true,
                title: 'Paid on',
                trailing: Text(
                  today ? 'Today' : DateFormat('d MMM').format(_date),
                  style: context.tt.bodyLarge,
                ),
                chevron: true,
                onTap: _pickDate,
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: Space.md),
            Text(
              _error!,
              style: context.tt.bodyMedium!.copyWith(color: c.negative),
            ),
          ],
        ],
      ),
    );
  }

  Widget _choice(_Pick p, String title, String? subtitle, String? amount) {
    final c = context.pc;
    final on = _pick == p;
    return ListRow(
      key: Key('mark_paid_${p.name}'),
      dense: true,
      leading: Icon(
        on ? Icons.radio_button_checked : Icons.radio_button_off,
        color: on ? c.accent : c.textSecondary,
      ),
      title: title,
      subtitle: subtitle,
      trailing: amount == null
          ? null
          : Text(amount, style: PulseTheme.amount(c.textPrimary)),
      onTap: () => setState(() => _pick = p),
    );
  }
}
