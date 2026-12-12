import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/pay_cycle.dart';
import '../../core/env/env.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/app_clock.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart';

/// Setup's first step: the three answers that make "left to spend" right on
/// day one (surya, 2026-12-08: "I don't have any money to spend" on a fresh
/// install). Monthly salary, the day it last came in (that starts the budget
/// month), and roughly how much is in the bank now (the ceiling until bank
/// texts keep it current). Saved together, then setup goes straight on to
/// Build my budget with the salary filled in.
class SetupMoneyScreen extends ConsumerStatefulWidget {
  const SetupMoneyScreen({super.key});
  @override
  ConsumerState<SetupMoneyScreen> createState() => _SetupMoneyScreenState();
}

class _SetupMoneyScreenState extends ConsumerState<SetupMoneyScreen> {
  final _salary = TextEditingController();
  final _balance = TextEditingController();
  CalDate? _lastPaid;
  bool _busy = false;

  /// True when Pulse already knows a bank balance (an account was added or
  /// filled from Gmail): the balance question is not asked again.
  bool _hasBank = false;

  /// The salary already saved, if any (its frequency and employer stay).
  ManualSalary? _saved;

  CalDate get _today => toDubaiDate(AppClock.now());

  @override
  void initState() {
    super.initState();
    ref.read(manualSalaryProvider.future).then((s) {
      if (!mounted || s == null || _salary.text.isNotEmpty) return;
      _saved = s;
      // The question is monthly: pay that lands weekly shows as a month.
      setState(() => _salary.text = _plain(s.monthlyMinor));
    }, onError: (_) {});
    ref.read(bankAccountsProvider.future).then((accounts) {
      if (!mounted) return;
      setState(
        () => _hasBank = accounts.any((a) => a.kind != BankAccountKind.cash),
      );
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _salary.dispose();
    _balance.dispose();
    super.dispose();
  }

  static String _plain(int minor) {
    final aed = minor / 100;
    return aed == aed.roundToDouble()
        ? aed.toStringAsFixed(0)
        : aed.toStringAsFixed(2);
  }

  static double? _amount(TextEditingController c) {
    final a = double.tryParse(c.text.trim().replaceAll(',', ''));
    return (a == null || !a.isFinite || a < 0) ? null : a;
  }

  bool get _ready {
    final s = _amount(_salary);
    return s != null &&
        s > 0 &&
        _lastPaid != null &&
        (_hasBank || _amount(_balance) != null);
  }

  Future<void> _save() async {
    if (!_ready || _busy) return;
    setState(() => _busy = true);
    final repo = ref.read(repositoryProvider);
    try {
      final salaryMinor = (_amount(_salary)! * 100).round();
      final saved = _saved;
      // The day it last came in is the payday the budget month starts on.
      // How often it lands and who pays it (set in Settings) stay; so does a
      // weekly amount when its monthly figure was left as it was.
      await repo.setManualSalary(
        saved != null && saved.monthlyMinor == salaryMinor
            ? saved.copyWith(day: _lastPaid!.day)
            : ManualSalary(
                amountMinor: salaryMinor,
                day: _lastPaid!.day,
                employer: saved?.employer,
              ),
      );
      if (!_hasBank) {
        await _setMoneyNow(repo, _amount(_balance)!);
      }
      ref.invalidate(manualSalaryProvider);
      ref.invalidate(payCycleProvider);
      ref.invalidate(bankAccountsProvider);
      invalidateBudgetPlan(ref);
      invalidateLedger(ref);
      if (mounted) context.pop(true);
    } on Object {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save. Try again.')),
      );
    }
  }

  /// Puts what is in the bank now on the money pot Pulse keeps for payments
  /// it logs by hand, counted from this moment. A planned salary for a
  /// payday already past is before that moment, so it is not added twice.
  Future<void> _setMoneyNow(PulseRepository repo, double aed) async {
    final accounts = await repo.bankAccounts();
    final pot = accounts.where((a) => a.kind == BankAccountKind.cash);
    if (pot.isNotEmpty) {
      await repo.updateAsset(
        'account:${pot.first.id}',
        name: pot.first.name,
        value: aed,
      );
    } else {
      await repo.addBankAccount(
        bank: '',
        name: 'Cash',
        kind: BankAccountKind.cash,
        balance: aed,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final today = _today;
    final paid = _lastPaid;
    final cycle = paid == null ? null : payCycleOn(today, paid.day);
    final fmt = DateFormat('d MMM');
    String show(CalDate d) => fmt.format(DateTime(d.year, d.month, d.day));
    final first = today.addDays(-45);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const Key('setup-money-back'),
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => context.pop(false),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  0,
                  Space.gutter,
                  Space.lg,
                ),
                children: [
                  Text(
                    'Your salary and payday',
                    style: context.tt.displayMedium,
                  ),
                  const SizedBox(height: Space.sm),
                  Text(
                    'Three answers and ${Env.appName} knows what you can '
                    'spend from today.',
                    style: context.tt.bodyLarge!.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: Space.xl),
                  const _Question('1. Your monthly salary'),
                  TextField(
                    key: const Key('setup-money-salary'),
                    controller: _salary,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      hintText: 'After deductions, as it lands',
                      prefixIcon: CurrencyPrefix('AED'),
                      prefixIconConstraints: kCurrencyPrefixConstraints,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: Space.xl),
                  if (!_hasBank) ...[
                    _Question('2. Money in your bank right now'),
                    TextField(
                      key: const Key('setup-money-balance'),
                      controller: _balance,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(
                        hintText: 'Roughly is fine',
                        prefixIcon: CurrencyPrefix('AED'),
                        prefixIconConstraints: kCurrencyPrefixConstraints,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: Space.sm),
                    Text(
                      'What is left until payday. You can change it any '
                      'time.',
                      style: context.tt.bodySmall!.copyWith(
                        color: c.textTertiary,
                      ),
                    ),
                  ],
                  const SizedBox(height: Space.xl),
                  _Question(
                    _hasBank
                        ? '2. When did it last come in?'
                        : '3. When did it last come in?',
                  ),
                  Text(
                    paid == null
                        ? 'Tap the day on the calendar.'
                        : 'Last paid ${show(paid)}. Your month runs '
                              '${show(cycle!.start)} to ${show(cycle.end)}, '
                              '${cycle.daysLeft(today)} days left.',
                    key: const Key('setup-money-cycle'),
                    style: context.tt.bodyMedium!.copyWith(
                      color: paid == null ? c.textTertiary : c.textSecondary,
                    ),
                  ),
                  CalendarDatePicker(
                    key: const Key('setup-money-calendar'),
                    initialDate: paid == null
                        ? null
                        : DateTime(paid.year, paid.month, paid.day),
                    currentDate: DateTime(today.year, today.month, today.day),
                    firstDate: DateTime(first.year, first.month, first.day),
                    lastDate: DateTime(today.year, today.month, today.day),
                    // A day picked on a calendar is already a calendar day.
                    onDateChanged: (d) => setState(
                      () =>
                          _lastPaid = CalDate(d.year, d.month, d.day), // local
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.gutter,
                Space.sm,
                Space.gutter,
                Space.md,
              ),
              child: PrimaryButton(
                key: const Key('setup-money-save'),
                label: 'Save and build my budget',
                loading: _busy,
                onPressed: _ready ? _save : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Question extends StatelessWidget {
  const _Question(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.sm),
    child: Text(text, style: context.tt.titleMedium),
  );
}
