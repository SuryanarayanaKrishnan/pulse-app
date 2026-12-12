import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';

/// "4 Mar 2027".
String loanDay(DateTime d) {
  const m = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${d.day} ${m[d.month - 1]} ${d.year}';
}

/// What is being typed for a loan's terms, shared by the add and edit sheets.
class LoanTermsDraft extends ChangeNotifier {
  LoanTermsDraft([LoanDetails? from])
    : kind = from?.kind ?? LoanKind.personal,
      nextDueOn = from?.nextDueOn,
      endDate = from?.endDate,
      lender = TextEditingController(text: from?.lender ?? ''),
      principal = TextEditingController(text: _plain(from?.principal)),
      rate = TextEditingController(text: _plain(from?.interestRatePct)),
      monthly = TextEditingController(text: _plain(from?.monthlyPayment));

  LoanKind kind;
  DateTime? nextDueOn, endDate;
  final TextEditingController lender, principal, rate, monthly;

  static String _plain(double? v) =>
      v == null ? '' : (v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v');

  static double? _num(String s) =>
      s.trim().isEmpty ? null : Money.parseTyped(s, allowZero: true);

  void setKind(LoanKind k) {
    kind = k;
    notifyListeners();
  }

  void setNextDue(DateTime? d) {
    nextDueOn = d;
    notifyListeners();
  }

  void setEnd(DateTime? d) {
    endDate = d;
    notifyListeners();
  }

  /// A typed number that is not a number, in words; null when all is fine.
  String? get problem {
    for (final (c, what) in [
      (principal, 'the amount borrowed'),
      (rate, 'the interest rate'),
      (monthly, 'the monthly payment'),
    ]) {
      if (c.text.trim().isNotEmpty && _num(c.text) == null) {
        return 'Enter $what as a number, or leave it empty.';
      }
    }
    if ((_num(rate.text) ?? 0) > 100) {
      return 'Enter the yearly rate as a percentage, like 4.5.';
    }
    return null;
  }

  LoanDetails toDetails() => LoanDetails(
    kind: kind,
    lender: lender.text.trim().isEmpty ? null : lender.text.trim(),
    principal: _num(principal.text),
    interestRatePct: _num(rate.text),
    monthlyPayment: _num(monthly.text),
    nextDueOn: nextDueOn,
    endDate: endDate,
  );

  @override
  void dispose() {
    for (final c in [lender, principal, rate, monthly]) {
      c.dispose();
    }
    super.dispose();
  }
}

/// Type, lender, amount borrowed, rate, monthly payment, next payment and
/// end date: every one optional.
class LoanTermsFields extends StatelessWidget {
  const LoanTermsFields(this.draft, {super.key});
  final LoanTermsDraft draft;

  Future<void> _pick(
    BuildContext context,
    DateTime? current,
    void Function(DateTime?) set,
  ) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: current ?? now,
      firstDate: DateTime(now.year - 30),
      lastDate: DateTime(now.year + 40),
    );
    if (d != null) set(DateTime(d.year, d.month, d.day));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: draft,
    builder: (context, _) {
      final c = context.pc;
      Widget dateRow(
        String key,
        String label,
        DateTime? value,
        void Function(DateTime?) set,
      ) => ListRow(
        key: Key(key),
        dense: true,
        title: label,
        subtitle: value == null ? 'Not set' : loanDay(value),
        trailing: value == null
            ? Icon(Icons.calendar_today_outlined, size: 18, color: c.calm)
            : IconButton(
                tooltip: 'Clear $label',
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () => set(null),
              ),
        onTap: () => _pick(context, value, set),
      );
      final money = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
      return Column(
        key: const Key('loan_terms'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Loan details (optional)', style: context.tt.labelMedium),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final k in LoanKind.values)
                ChoiceChip(
                  key: Key('loan_kind_${k.name}'),
                  label: Text(k.label),
                  selected: draft.kind == k,
                  onSelected: (_) => draft.setKind(k),
                ),
            ],
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('loan_lender'),
            controller: draft.lender,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Lender',
              hintText: 'Bank or person',
            ),
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('loan_principal'),
            controller: draft.principal,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: money,
            decoration: const InputDecoration(
              labelText: 'Amount borrowed',
              prefixIcon: CurrencyPrefix('AED'),
              prefixIconConstraints: kCurrencyPrefixConstraints,
            ),
          ),
          const SizedBox(height: Space.md),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('loan_rate'),
                  controller: draft.rate,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: money,
                  decoration: const InputDecoration(
                    labelText: 'Rate a year',
                    suffixText: '%',
                  ),
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: TextField(
                  key: const Key('loan_monthly'),
                  controller: draft.monthly,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: money,
                  decoration: const InputDecoration(
                    labelText: 'Monthly payment',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.sm),
          RowGroup(
            padding: EdgeInsets.zero,
            children: [
              dateRow(
                'loan_next_due',
                'Next payment',
                draft.nextDueOn,
                draft.setNextDue,
              ),
              dateRow('loan_end', 'Last payment', draft.endDate, draft.setEnd),
            ],
          ),
        ],
      );
    },
  );
}
