import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/utils/app_clock.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/health_cover.dart';
import '../../data/home_currency_providers.dart';
import '../../data/insurance_models.dart';
import '../wealth/wealth_widgets.dart';
import 'health_details.dart';
import 'insurance_providers.dart';

IconData policyIcon(PolicyKind k) => switch (k) {
  PolicyKind.health => Icons.health_and_safety_outlined,
  PolicyKind.lifeTerm || PolicyKind.lifeSavings => Icons.favorite_outline,
  PolicyKind.motor => Icons.directions_car_outlined,
  PolicyKind.home => Icons.home_outlined,
  PolicyKind.travel => Icons.flight_takeoff_outlined,
  PolicyKind.other => Icons.shield_outlined,
};

/// The group a policy is listed under on the Insurance screen.
String policyGroup(PolicyKind k) => switch (k) {
  PolicyKind.health => 'Health',
  PolicyKind.lifeTerm || PolicyKind.lifeSavings => 'Life',
  PolicyKind.motor => 'Motor',
  PolicyKind.home => 'Home',
  PolicyKind.travel => 'Travel',
  PolicyKind.other => 'Other',
};

const policyGroups = ['Health', 'Life', 'Motor', 'Home', 'Travel', 'Other'];

/// Minor units as typed text: 1250 for 125000, 99.5 for 9950.
String amountText(int? minor) {
  if (minor == null) return '';
  final v = minor / 100;
  return v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}

/// Add or edit an insurance policy. Only the type, the insurer and the
/// renewal date (maturity for a savings plan) are needed; everything else
/// sits under More details.
class PolicySheet extends ConsumerStatefulWidget {
  const PolicySheet({super.key, this.initial, this.kind});

  /// The policy to edit. One with an empty id only prefills a new policy
  /// (a suggestion read from the insurer's mail, #554).
  final InsurancePolicy? initial;

  /// The type to start with when adding.
  final PolicyKind? kind;

  @override
  ConsumerState<PolicySheet> createState() => _PolicySheetState();
}

class _PolicySheetState extends ConsumerState<PolicySheet> {
  InsurancePolicy? get _old => widget.initial;

  late PolicyKind _kind = _old?.kind ?? widget.kind ?? PolicyKind.health;
  late final _insurer = TextEditingController(text: _old?.insurer);
  late final _plan = TextEditingController(text: _old?.planName);
  late final _number = TextEditingController(text: _old?.policyNumber);
  late final _holder = TextEditingController(text: _old?.holder);
  final _member = TextEditingController();
  late final _sum = TextEditingController(
    text: amountText(_old?.sumInsuredMinor),
  );
  late final _premium = TextEditingController(
    text: amountText(_old?.premiumMinor),
  );
  late final _cash = TextEditingController(
    text: amountText(_old?.cashValueMinor),
  );
  late final _nominee = TextEditingController(text: _old?.nominee);
  late final _notes = TextEditingController(text: _old?.notes);

  late List<String> _members = [...?_old?.members];
  // A new policy starts in the home currency (#636): with INR home an
  // Indian policy is in rupees, so it counts in the India tax view.
  late String _currency = _old?.currency ?? ref.read(homeCurrencyProvider).code;
  late PremiumFrequency _frequency =
      _old?.premiumFrequency ?? PremiumFrequency.yearly;
  late bool _employer = _old?.employerProvided ?? false;
  late CalDate? _start = _old?.startOn;

  /// The required date: maturity for a savings plan, renewal otherwise.
  late CalDate? _date = _old == null
      ? null
      : (_old!.kind == PolicyKind.lifeSavings
            ? (_old!.maturesOn ?? _old!.renewsOn)
            : (_old!.renewsOn ?? _old!.maturesOn));

  late List<String> _existing = [...?_old?.filePaths];
  final _removed = <String>[];
  final _added = <String>[];
  late bool _more = _old != null && _hasDetails(_old!);

  /// Health cover details (#551), collapsed until tapped.
  late final _health = HealthCoverForm(
    _old == null ? const HealthCover() : HealthCover.of(_old!),
  );
  bool _cover = false;
  bool _busy = false;

  static bool _hasDetails(InsurancePolicy p) =>
      p.planName.isNotEmpty ||
      p.policyNumber.isNotEmpty ||
      p.holder.isNotEmpty ||
      p.members.isNotEmpty ||
      p.sumInsuredMinor != null ||
      p.premiumMinor != null ||
      p.startOn != null ||
      p.employerProvided ||
      p.nominee.isNotEmpty ||
      p.notes.isNotEmpty ||
      p.filePaths.isNotEmpty ||
      p.cashValueMinor != null ||
      p.currency != 'AED';

  bool get _savings => _kind == PolicyKind.lifeSavings;

  /// A plain error for an optional money field, or null when it is empty
  /// or holds an amount. A negative, unreadable or too big amount used to
  /// vanish on save while Save stayed on (#613).
  static String? _moneyError(TextEditingController c) {
    final t = c.text.trim();
    if (t.isEmpty) return null;
    if (parseMinor(t) != null) return null;
    return moneyTooBigError(t) ?? 'Enter an amount of zero or more';
  }

  bool get _amountsOk =>
      _moneyError(_sum) == null &&
      (_employer || _moneyError(_premium) == null) &&
      (!_savings || _moneyError(_cash) == null) &&
      (_kind != PolicyKind.health || _health.amountsOk);

  static CalDate _yearAhead() {
    final t = toDubaiDate(AppClock.now());
    return CalDate(
      t.year + 1,
      t.month,
      t.month == 2 && t.day == 29 ? 28 : t.day,
    );
  }

  bool get _valid =>
      _insurer.text.trim().isNotEmpty && _date != null && _amountsOk;

  @override
  void dispose() {
    for (final c in [
      _insurer,
      _plan,
      _number,
      _holder,
      _member,
      _sum,
      _premium,
      _cash,
      _nominee,
      _notes,
    ]) {
      c.dispose();
    }
    _health.dispose();
    super.dispose();
  }

  void _addMember() {
    final name = _member.text.trim();
    if (name.isEmpty) return;
    setState(() {
      if (!_members.contains(name)) _members = [..._members, name];
      _member.clear();
    });
  }

  Future<void> _save() async {
    if (!_valid) return;
    setState(() => _busy = true);
    try {
      final svc = ref.read(insuranceServiceProvider);
      final ok = await svc.requestReminderPermission();
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Notifications are off, so there will be no alert. The date still shows under Upcoming.',
            ),
          ),
        );
      }
      final old = _old;
      // A savings plan keeps a renewal date it already had; other kinds keep
      // a maturity date it already had.
      final renews = _savings ? old?.renewsOn : _date;
      final matures = _savings
          ? _date
          : (old?.kind == PolicyKind.lifeSavings ? null : old?.maturesOn);
      final pendingMember = _member.text.trim();
      final members = pendingMember.isEmpty || _members.contains(pendingMember)
          ? _members
          : [..._members, pendingMember];
      final policy = InsurancePolicy(
        id: old?.id ?? '',
        kind: _kind,
        insurer: _insurer.text.trim(),
        planName: _plan.text.trim(),
        policyNumber: _number.text.trim(),
        holder: _holder.text.trim(),
        members: members,
        currency: _currency,
        sumInsuredMinor: parseMinor(_sum.text),
        premiumMinor: _employer ? null : parseMinor(_premium.text),
        premiumFrequency: _frequency,
        startOn: _start,
        renewsOn: renews,
        maturesOn: matures,
        cashValueMinor: _savings ? parseMinor(_cash.text) : null,
        employerProvided: _employer,
        nominee: _nominee.text.trim(),
        details: _kind == PolicyKind.health
            ? _health.toCover().writeTo(old?.details ?? const {})
            : ({...?old?.details}..remove(HealthCover.key)),
        filePaths: _existing,
        notes: _notes.text.trim(),
        notificationId: old?.notificationId,
        owner: old?.owner ?? 'me',
        isPrivate: old?.isPrivate ?? false,
      );
      final saved = await svc.savePolicy(
        policy,
        newFileSources: _added,
        removedFiles: _removed,
      );
      invalidateInsurance(ref);
      if (mounted) Navigator.of(context).pop(saved.id);
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('That did not save. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _dateButton({
    required String empty,
    required CalDate? value,
    required bool future,
    required ValueChanged<CalDate?> onChanged,
    Key? key,
    bool clearable = false,
    CalDate? lastDate,
  }) => Row(
    children: [
      Expanded(
        child: PrimaryButton(
          key: key,
          label: value == null ? empty : formatDate(value),
          icon: Icons.event_outlined,
          secondary: true,
          onPressed: () async {
            final d = await pickDate(
              context,
              initial: value,
              future: future,
              lastDate: lastDate,
            );
            if (d != null) onChanged(d);
          },
        ),
      ),
      if (clearable && value != null) ...[
        const SizedBox(width: Space.sm),
        IconButton(
          tooltip: 'Clear date',
          onPressed: () => onChanged(null),
          icon: Icon(Icons.close_rounded, color: context.pc.textTertiary),
        ),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final editing = _old != null && _old!.id.isNotEmpty;
    final c = context.pc;
    return SheetScaffold(
      title: editing ? 'Edit policy' : 'Add a policy',
      subtitle: 'Kept on this phone. Pulse reminds you before it renews.',
      footer: PrimaryButton(
        key: const Key('policy-save'),
        label: editing ? 'Save changes' : 'Save policy',
        loading: _busy,
        onPressed: _valid ? _save : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final k in PolicyKind.values)
                Pill(
                  k.label,
                  icon: policyIcon(k),
                  selected: _kind == k,
                  onTap: () => setState(() => _kind = k),
                ),
            ],
          ),
          const SizedBox(height: Space.lg),
          TextField(
            key: const Key('policy-insurer'),
            controller: _insurer,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              hintText: 'Insurer, like Daman or HDFC Life',
            ),
            onChanged: (_) => setState(() {}),
          ),
          FieldLabel(_savings ? 'Maturity date' : 'Renewal date'),
          _dateButton(
            key: const Key('policy-date'),
            empty: _savings
                ? 'Pick the maturity date'
                : 'Pick the renewal date',
            value: _date,
            future: true,
            onChanged: (d) => setState(() => _date = d),
          ),
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Text(
              'Reminders 30, 7 and 1 day before, at 9:00, on this phone.',
              style: context.tt.bodySmall,
            ),
          ),
          const SizedBox(height: Space.md),
          Semantics(
            button: true,
            expanded: _more,
            child: Pressable(
              key: const Key('policy-more'),
              onTap: () => setState(() => _more = !_more),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'More details',
                        style: context.tt.labelLarge!.copyWith(color: c.accent),
                      ),
                    ),
                    Icon(
                      _more
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      color: c.accent,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_more) ..._details(context),
          if (_kind == PolicyKind.health) ..._coverDetails(context),
        ],
      ),
    );
  }

  List<Widget> _coverDetails(BuildContext context) {
    final c = context.pc;
    final all = ref.watch(policiesProvider).value ?? const [];
    final bases = [
      for (final p in all)
        if (p.id != _old?.id &&
            p.kind == PolicyKind.health &&
            !HealthCover.of(p).layer.isTopUp)
          p,
    ];
    return [
      Semantics(
        button: true,
        expanded: _cover,
        child: Pressable(
          key: const Key('policy-cover'),
          onTap: () => setState(() => _cover = !_cover),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Cover details',
                    style: context.tt.labelLarge!.copyWith(color: c.accent),
                  ),
                ),
                Icon(
                  _cover
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  color: c.accent,
                ),
              ],
            ),
          ),
        ),
      ),
      if (_cover)
        HealthCoverFields(
          form: _health,
          currency: _currency,
          bases: bases,
          onChanged: () => setState(() {}),
        ),
    ];
  }

  List<Widget> _details(BuildContext context) => [
    const SizedBox(height: Space.sm),
    TextField(
      key: const Key('policy-plan'),
      controller: _plan,
      textCapitalization: TextCapitalization.words,
      decoration: const InputDecoration(hintText: 'Plan name (optional)'),
    ),
    const SizedBox(height: Space.md),
    TextField(
      key: const Key('policy-number'),
      controller: _number,
      autocorrect: false,
      enableSuggestions: false,
      decoration: const InputDecoration(
        hintText: 'Policy number (optional)',
        helperText: 'Shown with only the last 4 characters outside this box.',
        helperMaxLines: 2,
      ),
    ),
    const SizedBox(height: Space.md),
    TextField(
      key: const Key('policy-holder'),
      controller: _holder,
      textCapitalization: TextCapitalization.words,
      decoration: const InputDecoration(hintText: 'Policy holder (optional)'),
    ),
    const FieldLabel('People covered'),
    if (_members.isNotEmpty)
      Padding(
        padding: const EdgeInsets.only(bottom: Space.sm),
        child: Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            for (final m in _members)
              Semantics(
                label: 'Remove $m',
                excludeSemantics: true,
                button: true,
                child: Pill(
                  m,
                  icon: Icons.close_rounded,
                  onTap: () =>
                      setState(() => _members = [..._members]..remove(m)),
                ),
              ),
          ],
        ),
      ),
    Row(
      children: [
        Expanded(
          child: TextField(
            key: const Key('policy-member'),
            controller: _member,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(hintText: 'Add a name'),
            onSubmitted: (_) => _addMember(),
          ),
        ),
        IconButton(
          tooltip: 'Add person',
          onPressed: _addMember,
          icon: const Icon(Icons.add_rounded),
        ),
      ],
    ),
    const FieldLabel('Currency'),
    Wrap(
      spacing: Space.sm,
      children: [
        for (final cur in const ['AED', 'INR'])
          Pill(
            cur,
            selected: _currency == cur,
            onTap: () => setState(() => _currency = cur),
          ),
      ],
    ),
    const SizedBox(height: Space.md),
    TextField(
      key: const Key('policy-sum'),
      controller: _sum,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        hintText: 'Sum insured (optional)',
        prefixText: '$_currency ',
        errorText: _moneyError(_sum),
        errorMaxLines: 2,
      ),
      onChanged: (_) => setState(() {}),
    ),
    const SizedBox(height: Space.sm),
    MergeSemantics(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Paid by my employer', style: context.tt.titleSmall),
                Text(
                  'No premium to track.',
                  style: context.tt.bodySmall!.copyWith(
                    color: context.pc.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            key: const Key('policy-employer'),
            value: _employer,
            onChanged: (v) => setState(() => _employer = v),
          ),
        ],
      ),
    ),
    if (!_employer) ...[
      const SizedBox(height: Space.sm),
      TextField(
        key: const Key('policy-premium'),
        controller: _premium,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          hintText: 'Premium (optional)',
          prefixText: '$_currency ',
          errorText: _moneyError(_premium),
          errorMaxLines: 2,
        ),
        onChanged: (_) => setState(() {}),
      ),
      const FieldLabel('Paid'),
      Wrap(
        spacing: Space.sm,
        runSpacing: Space.sm,
        children: [
          for (final f in const [
            PremiumFrequency.monthly,
            PremiumFrequency.quarterly,
            PremiumFrequency.halfYearly,
            PremiumFrequency.yearly,
            PremiumFrequency.single,
          ])
            Pill(
              f.label,
              selected: _frequency == f,
              onTap: () => setState(() => _frequency = f),
            ),
        ],
      ),
    ],
    const FieldLabel('Start date'),
    _dateButton(
      key: const Key('policy-start'),
      empty: 'Pick the start date (optional)',
      value: _start,
      future: false,
      // A new policy can start a little ahead (bought now, cover from
      // next month), so the start runs up to a year from today.
      lastDate: _yearAhead(),
      clearable: true,
      onChanged: (d) => setState(() => _start = d),
    ),
    if (_savings) ...[
      const SizedBox(height: Space.md),
      TextField(
        key: const Key('policy-cash'),
        controller: _cash,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          hintText: 'Cash value today (optional)',
          helperText: 'What you would get if you surrendered it now.',
          helperMaxLines: 2,
          prefixText: '$_currency ',
          errorText: _moneyError(_cash),
          errorMaxLines: 2,
        ),
        onChanged: (_) => setState(() {}),
      ),
    ],
    const SizedBox(height: Space.md),
    TextField(
      key: const Key('policy-nominee'),
      controller: _nominee,
      textCapitalization: TextCapitalization.words,
      decoration: const InputDecoration(hintText: 'Nominee (optional)'),
    ),
    const FieldLabel('Policy papers'),
    PhotoPickerRow(
      document: true,
      cameraLabel: 'Scan',
      existing: _existing,
      added: _added,
      onAdd: (p) => setState(() => _added.add(p)),
      onRemoveExisting: (p) => setState(() {
        _existing = [..._existing]..remove(p);
        _removed.add(p);
      }),
      onRemoveAdded: (p) => setState(() => _added.remove(p)),
    ),
    const SizedBox(height: Space.lg),
    TextField(
      key: const Key('policy-notes'),
      controller: _notes,
      minLines: 1,
      maxLines: 4,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(hintText: 'Notes (optional)'),
    ),
  ];
}
