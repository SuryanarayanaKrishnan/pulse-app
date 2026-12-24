import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/utils/money.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/home_currency_providers.dart';
import '../../data/models.dart';
import '../../data/providers.dart';

/// One line for Settings: "AED 15,000 on the 25th", "AED 1,200 a week",
/// with the employer after a dot when there is one. The salary you typed is
/// in your home currency [currency] (#579, #583).
String salarySummary(ManualSalary s, {String currency = 'AED'}) {
  final amount = Money.fmt(
    s.amountMinor / 100,
    currency,
    decimals: s.amountMinor % 100 != 0,
  );
  final day = s.day;
  final th = (day % 100 >= 11 && day % 100 <= 13)
      ? 'th'
      : switch (day % 10) {
          1 => 'st',
          2 => 'nd',
          3 => 'rd',
          _ => 'th',
        };
  return [
    s.frequency == PayFrequency.monthly
        ? '$amount on the $day$th'
        : '$amount ${s.frequency.per}',
    ?s.employer,
  ].join(' · ');
}

/// Type your salary and payday by hand: how much lands, how often (weekly,
/// every two weeks, monthly or quarterly), the day and who pays it. It feeds
/// cash flow straight away, and a salary credit Pulse detects later confirms
/// it (and updates the amount).
class SalarySheet extends ConsumerStatefulWidget {
  const SalarySheet({super.key, this.current});
  final ManualSalary? current;

  @override
  ConsumerState<SalarySheet> createState() => _SalarySheetState();
}

class _SalarySheetState extends ConsumerState<SalarySheet> {
  late final _amount = TextEditingController(
    text: widget.current == null
        ? ''
        : (widget.current!.amountMinor / 100).toStringAsFixed(
            widget.current!.amountMinor % 100 == 0 ? 0 : 2,
          ),
  );
  late final _day = TextEditingController(
    text: widget.current?.day.toString() ?? '25',
  );
  late final _employer = TextEditingController(
    text: widget.current?.employer ?? '',
  );
  late PayFrequency _frequency =
      widget.current?.frequency ?? PayFrequency.monthly;
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    _day.dispose();
    _employer.dispose();
    super.dispose();
  }

  double? get _amt {
    return Money.parseTyped(_amount.text);
  }

  int? get _dayNum {
    final d = int.tryParse(_day.text.trim());
    return (d == null || d < 1 || d > 31) ? null : d;
  }

  Future<void> _save(ManualSalary? value) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(repositoryProvider).setManualSalary(value);
      ref.invalidate(manualSalaryProvider);
      invalidateLedger(ref);
      if (mounted) Navigator.of(context).pop();
    } on Object {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text('Could not save your salary. Try again.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ccy = ref.watch(homeCurrencyProvider).code;
    final ok = _amt != null && _dayNum != null;
    final monthly = _frequency == PayFrequency.monthly;
    final amt = _amt;
    final employer = _employer.text.trim();
    return SheetScaffold(
      title: 'Your salary',
      subtitle: 'Used for your money in and out until your bank\'s salary alert arrives. Then Pulse uses the real one.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final f in PayFrequency.values)
                ChoiceChip(
                  key: Key('salary_freq_${f.name}'),
                  label: Text(f.label),
                  selected: _frequency == f,
                  onSelected: (_) => setState(() => _frequency = f),
                ),
            ],
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('salary_amount'),
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              hintText: monthly ? 'Monthly salary' : 'Pay each payday',
              prefixIcon: CurrencyPrefix(Money.symbolFor(ccy)),
              prefixIconConstraints: kCurrencyPrefixConstraints,
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (!monthly && amt != null) ...[
            const SizedBox(height: Space.xs),
            Text(
              'About ${Money.fmt(ManualSalary(amountMinor: (amt * 100).round(), day: 1, frequency: _frequency).monthlyMinor / 100, ccy, decimals: false)} a month',
              key: const Key('salary_monthly_equiv'),
              style: context.tt.bodySmall,
            ),
          ],
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('salary_day'),
            controller: _day,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              hintText: monthly
                  ? 'Payday (day of month, 1 to 31)'
                  : 'A recent payday (day of month, 1 to 31)',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('salary_employer'),
            controller: _employer,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(hintText: 'Employer (optional)'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.xl),
          PrimaryButton(
            label: 'Save',
            loading: _busy,
            onPressed: ok
                ? () => _save(
                    ManualSalary(
                      amountMinor: (_amt! * 100).round(),
                      day: _dayNum!,
                      frequency: _frequency,
                      employer: employer.isEmpty ? null : employer,
                    ),
                  )
                : null,
          ),
          if (widget.current != null) ...[
            const SizedBox(height: Space.sm),
            Center(
              child: TextAction(
                'Remove',
                color: context.pc.negative,
                onTap: () => _save(null),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
