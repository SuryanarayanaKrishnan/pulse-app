import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/currency/home_currency.dart';
import '../../core/utils/plural.dart';
import '../../core/engine/dates.dart';
import '../../core/engine/prices.dart' show bundledPriceBook;
import '../../core/engine/pay_cycle.dart';
import '../../core/engine/recurring_plan.dart' show RecChoice;
import '../../core/engine/subscriptions.dart' show SubItem;
import '../../core/env/env.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/utils/app_clock.dart';
import '../../core/widgets/widgets.dart';
import '../../data/models.dart';
import '../../data/home_currency_providers.dart';
import '../../data/providers.dart';
import '../../data/recurring_providers.dart' show recurringChoicesProvider;
import '../../data/repository.dart';
import '../../data/setup_prefill.dart';
import '../recurring/recurring_screen.dart' show cadenceLabel;
import '../settings/home_currency_picker.dart';
import '../settings/pay_cycle_sheet.dart' show ordinalDay;
import 'setup_bills.dart';

/// Setup's first step: the three answers that make "left to spend" right on
/// day one (surya, 2026-12-08: "I don't have any money to spend" on a fresh
/// install). Monthly salary, the day it last came in (that starts the budget
/// month), and roughly how much is in the bank now (the ceiling until bank
/// texts keep it current). Saved together, then setup goes straight on to
/// Build my budget with the salary filled in.
///
/// When history Pulse already read shows a salary, the first thing asked is
/// "We found salary of AED X on the 25th, right?" (#337): one tap fills the
/// answers in, still editable, or "No" leaves them to type. Subscriptions it
/// found come with keep / remove switches. Nothing is saved until the save
/// button; going back saves nothing.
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

  /// The home currency picked on this screen (#578): what the amounts below
  /// are typed in and what totals show in. Saved with the rest.
  late HomeCurrency _currency;
  bool _currencyTouched = false;

  /// True when Pulse already knows a bank balance (an account was added or
  /// filled from Gmail): the balance question is not asked again.
  bool _hasBank = false;

  /// The salary already saved, if any (its frequency and employer stay).
  ManualSalary? _saved;

  /// The salary the ledger shows, offered for one-tap confirmation.
  DetectedSalary? _found;

  /// The answer to "right?": null until tapped.
  bool? _foundRight;

  /// Subscriptions found and not answered yet, with keep (true) / remove.
  List<SubItem> _subs = const [];
  final Map<String, bool> _keep = {};

  /// Rent, loans and money sent home, all optional (#724).
  final _bills = SetupBills();

  /// Asking "right?" now: something was found, nothing saved, not answered.
  bool get _asking => _found != null && _saved == null && _foundRight == null;

  CalDate get _today => toDubaiDate(AppClock.now());

  @override
  void initState() {
    super.initState();
    _currency = ref.read(homeCurrencyProvider);
    // A phone that never picked starts on the suggestion (India time: INR);
    // one that did keeps its pick.
    ref.read(storedHomeCurrencyProvider.future).then((stored) {
      if (!mounted || _currencyTouched) return;
      setState(
        () => _currency = stored ?? ref.read(homeCurrencySuggestionProvider),
      );
    }, onError: (_) {});
    ref.read(manualSalaryProvider.future).then((s) {
      if (!mounted || s == null || _salary.text.isNotEmpty) return;
      // The question is monthly: pay that lands weekly shows as a month.
      setState(() {
        _saved = s;
        _salary.text = _plain(s.monthlyMinor);
      });
    }, onError: (_) {});
    ref.read(detectedSalaryProvider.future).then((d) {
      if (!mounted || d == null) return;
      setState(() => _found = d);
    }, onError: (_) {});
    ref.read(setupSubscriptionsProvider.future).then((subs) {
      if (!mounted || subs.isEmpty) return;
      setState(() {
        _subs = subs.take(8).toList();
        for (final i in _subs) {
          _keep[i.key] = true;
        }
      });
    }, onError: (_) {});
    _bills.load(ref).then((_) {
      if (mounted) setState(() {});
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
    _bills.dispose();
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

  /// "Yes, that's right": the answers are filled in, still editable.
  void _useFound() {
    final f = _found;
    if (f == null) return;
    // The salary found is in AED; typed amounts are in the home currency.
    final book = ref.read(priceBookProvider).value ?? bundledPriceBook();
    final minor =
        HomeMoney(_currency, book).minorFrom(f.amountMinor, 'AED') ??
        f.amountMinor;
    setState(() {
      _foundRight = true;
      _salary.text = _plain(minor);
      _lastPaid = f.lastPaid;
    });
  }

  bool get _ready {
    if (_asking) return false;
    final s = _amount(_salary);
    return s != null &&
        s > 0 &&
        _lastPaid != null &&
        _bills.ok &&
        (_hasBank || _amount(_balance) != null);
  }

  Future<void> _save() async {
    if (!_ready || _busy) return;
    setState(() => _busy = true);
    final repo = ref.read(repositoryProvider);
    try {
      // A switch with budgets or goals already made (back on this step after
      // the budget one) converts them after one confirm, never relabels
      // them (#631). Cancel keeps the person here with nothing saved.
      if (_currency != ref.read(homeCurrencyProvider)) {
        final switched = await confirmHomeCurrencyChange(
          context,
          ref,
          _currency,
          askWhenNothingToConvert: false,
        );
        if (!switched) {
          if (mounted) setState(() => _busy = false);
          return;
        }
      } else {
        await applyHomeCurrency(ref, _currency);
      }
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
                employer:
                    saved?.employer ??
                    (_foundRight == true ? _found?.employer : null),
              ),
      );
      // The subscriptions as left on the switches: kept ones are confirmed,
      // removed ones stop showing as bills.
      final choices = ref.read(recurringChoicesProvider.notifier);
      for (final i in _subs) {
        await choices.chooseKey(
          i.key,
          i.merchant,
          (_keep[i.key] ?? true) ? RecChoice.confirmed : RecChoice.ignored,
          cadence: i.cadence,
        );
      }
      await _bills.save(ref, _today);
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
        name: bankAndCashName,
        value: aed,
        currency: _currency.code,
      );
    } else {
      await repo.addBankAccount(
        bank: '',
        name: bankAndCashName,
        kind: BankAccountKind.cash,
        balance: aed,
        // Typed in the home currency; the pot is kept in it (#632).
        currency: _currency.code,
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
    final asking = _asking;
    var n = 0;
    String q(String text) => '${++n}. $text';
    final salaryQ = asking ? null : q('Your monthly salary');
    final balanceQ = _hasBank ? null : q('Money in your bank right now');
    final paidQ = asking ? null : q('When did it last come in?');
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
                key: const Key('setup-money-list'),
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
                  // Which currency the answers are in, and totals show in
                  // (#578). It takes the subtitle's place, so the questions
                  // stay where they were on a small phone.
                  const SizedBox(height: Space.sm),
                  HomeCurrencyChoice(
                    key: const Key('setup-money-currency'),
                    value: _currency,
                    onChanged: (v) => setState(() {
                      _currencyTouched = true;
                      _currency = v;
                    }),
                  ),
                  const SizedBox(height: Space.lg),
                  if (asking) ...[
                    _FoundSalaryCard(
                      found: _found!,
                      onYes: _useFound,
                      onNo: () => setState(() => _foundRight = false),
                    ),
                    const SizedBox(height: Space.xl),
                  ] else if (_foundRight == true) ...[
                    Text(
                      'Filled in from the salary ${Env.appName} found. '
                      'Change anything below.',
                      key: const Key('setup-money-found-used'),
                      style: context.tt.bodyMedium!.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                    const SizedBox(height: Space.lg),
                  ],
                  if (salaryQ != null) ...[
                    _Question(salaryQ),
                    TextField(
                      key: const Key('setup-money-salary'),
                      controller: _salary,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      textInputAction: TextInputAction.done,
                      decoration: InputDecoration(
                        hintText: 'After deductions, as it lands',
                        // Wraps at large text rather than "After
                        // deduction..." (#695).
                        hintMaxLines: 3,
                        prefixIcon: CurrencyPrefix(_currency.symbol),
                        prefixIconConstraints: kCurrencyPrefixConstraints,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: Space.xl),
                  ],
                  if (balanceQ != null) ...[
                    _Question(balanceQ),
                    TextField(
                      key: const Key('setup-money-balance'),
                      controller: _balance,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      textInputAction: TextInputAction.done,
                      decoration: InputDecoration(
                        hintText: 'Roughly is fine',
                        hintMaxLines: 3,
                        prefixIcon: CurrencyPrefix(_currency.symbol),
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
                  if (paidQ != null) ...[
                    const SizedBox(height: Space.xl),
                    _Question(paidQ),
                    Text(
                      paid == null
                          ? 'Tap the day on the calendar.'
                          : 'Last paid ${show(paid)}. Your month runs '
                                '${show(cycle!.start)} to ${show(cycle.end)}, '
                                '${counted(cycle.daysLeft(today), 'day')} left.',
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
                        () => _lastPaid = CalDate(
                          d.year,
                          d.month,
                          d.day,
                        ), // local
                      ),
                    ),
                  ],
                  if (!asking) ...[
                    const SizedBox(height: Space.xl),
                    SetupBillsBlock(
                      bills: _bills,
                      currency: _currency.code,
                      onChanged: () => setState(() {}),
                    ),
                  ],
                  if (_subs.isNotEmpty) ...[
                    const SizedBox(height: Space.xl),
                    _FoundSubscriptions(
                      currency: ref.watch(homeCurrencyProvider).code,
                      subs: _subs,
                      keep: _keep,
                      onChanged: (key, v) => setState(() => _keep[key] = v),
                    ),
                  ],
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

/// "We found salary of AED X on the 25th, right?"
class _FoundSalaryCard extends StatelessWidget {
  const _FoundSalaryCard({
    required this.found,
    required this.onYes,
    required this.onNo,
  });
  final DetectedSalary found;
  final VoidCallback onYes, onNo;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final who = found.employer;
    return SurfaceCard(
      key: const Key('setup-money-found'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.auto_awesome_rounded, size: 20, color: c.accent),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  'We found salary of '
                  '${Money.aed(found.amountMinor / 100, decimals: false)} '
                  'on the ${ordinalDay(found.day)}. Right?',
                  key: const Key('setup-money-found-text'),
                  style: context.tt.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.xs),
          Text(
            who == null
                ? 'From the salary credits in your history. Nothing is saved '
                      'until you say so.'
                : 'From $who in your history. Nothing is saved until you say '
                      'so.',
            style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: Space.md),
          PrimaryButton(
            key: const Key('setup-money-found-yes'),
            label: 'Yes, that\'s right',
            onPressed: onYes,
          ),
          const SizedBox(height: Space.sm),
          PrimaryButton(
            key: const Key('setup-money-found-no'),
            label: 'No, I\'ll type it',
            secondary: true,
            onPressed: onNo,
          ),
        ],
      ),
    );
  }
}

/// Subscriptions found, each with a keep / remove switch. Saved with the
/// salary; until then nothing changes.
class _FoundSubscriptions extends StatelessWidget {
  const _FoundSubscriptions({
    required this.subs,
    required this.keep,
    required this.onChanged,
    this.currency = 'AED',
  });
  final List<SubItem> subs;

  /// The currency the amounts are in: the stored home currency the
  /// subscriptions were worked out in (#583).
  final String currency;
  final Map<String, bool> keep;
  final void Function(String key, bool keep) onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final fmt = DateFormat('d MMM');
    return Column(
      key: const Key('setup-money-subs'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Subscriptions we found', style: context.tt.titleMedium),
        const SizedBox(height: Space.xs),
        Text(
          'Keep the ones you pay for. Removed ones stop showing as bills. '
          'Saved with your salary.',
          style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: Space.sm),
        for (final i in subs)
          MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.xs),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(i.merchant, style: context.tt.bodyLarge),
                        Text(
                          '${Money.fmt(i.amountMinor / 100, currency)} '
                          '${cadenceLabel(i.cadence).toLowerCase()} · next '
                          '${fmt.format(DateTime(i.nextOn.year, i.nextOn.month, i.nextOn.day))}'
                          '${(keep[i.key] ?? true) ? '' : ' · removed'}',
                          style: PulseTheme.amount(c.textSecondary, size: 13),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    key: Key('setup-sub-${i.key}'),
                    value: keep[i.key] ?? true,
                    onChanged: (v) => onChanged(i.key, v),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
