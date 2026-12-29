/// Cars and other vehicles (#544): a section for the Wealth tab, the add and
/// edit sheet, "Set today's value" and the car's own page with its value
/// today, the next five years, equity against a linked car loan and the
/// linked motor policy's insured value.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/holdings/depreciation.dart';
import '../../core/engine/holdings/holding_meta.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/insurance_models.dart';
import '../../data/models.dart';
import '../../data/home_currency_providers.dart';
import '../../data/providers.dart';
import 'vehicle_providers.dart';
import 'wealth_widgets.dart';

/// "AED 85,000" or "INR 8,50,000"-style text for whole units.
String vehicleMoney(String currency, int minor) => currency == 'AED'
    ? Money.aed(minor / 100, decimals: false)
    : '${minor < 0 ? '-' : ''}$currency ${Money.number(minor.abs() / 100)}';

String _modelLabel(DepreciationModel m) => switch (m) {
  DepreciationModel.decliningBalance => 'Falls each year',
  DepreciationModel.indiaIdv => 'India insurance table',
  DepreciationModel.manual => 'I set the value',
};

String _modelNote(VehicleMeta m) => switch (m.depreciation) {
  DepreciationModel.decliningBalance =>
    'Estimate: falls ${_pct(m.yearlyRatePct)} a year',
  DepreciationModel.indiaIdv =>
    'Estimate: India motor insurance table, then ${_pct(m.yearlyRatePct)} a year after 5 years',
  DepreciationModel.manual => 'The value you set',
};

String _pct(double p) =>
    '${p == p.roundToDouble() ? p.toStringAsFixed(0) : p.toStringAsFixed(1)}%';

Future<void> openAddVehicle(BuildContext context, {ManualHolding? initial}) =>
    showPulseSheet<void>(
      context,
      full: true,
      builder: (_) => AddVehicleSheet(initial: initial),
    );

void _openDetail(BuildContext context, String id) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => VehicleDetailScreen(id: id)));

Future<bool> _confirmDelete(
  BuildContext context,
  WidgetRef ref,
  VehicleView v,
) async {
  final ok = await confirmAction(
    context,
    title: 'Delete ${v.name}?',
    message: 'It comes off your net worth. Linked loans and policies stay.',
    confirm: 'Delete',
    confirmKey: const Key('vehicle-delete-confirm'),
  );
  if (ok != true) return false;
  await ref.read(holdingStoreProvider).deleteHolding(v.id);
  invalidateVehicles(ref);
  return true;
}

/// Cars and vehicles on the Wealth tab: each with its estimated value today,
/// an Add action and an empty state.
class VehicleSection extends ConsumerWidget {
  const VehicleSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final list = ref.watch(vehiclesProvider).value ?? const <VehicleView>[];
    final header = SectionHeader(
      'Cars and vehicles',
      action: 'Add',
      onAction: () => openAddVehicle(context),
    );
    if (list.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Text(
              'Add your car with what you paid and when. Pulse estimates what it is worth as it gets older, on this phone.',
              key: const Key('vehicle-empty'),
              style: context.tt.bodySmall,
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        RowGroup(
          children: [
            for (final v in list)
              Dismissible(
                key: Key('vehicle-swipe-${v.id}'),
                direction: DismissDirection.endToStart,
                background: Container(
                  color: c.negative,
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: Space.gutter),
                  child: const Icon(
                    Icons.delete_outline_rounded,
                    color: Colors.white,
                  ),
                ),
                confirmDismiss: (_) => _confirmDelete(context, ref, v),
                child: ListRow(
                  key: Key('vehicle-row-${v.id}'),
                  leading: IconWell(
                    Icons.directions_car_outlined,
                    color: c.calm,
                  ),
                  title: v.name,
                  subtitle: v.meta == null
                      ? 'Value you typed'
                      : 'Bought ${formatDate(v.meta!.purchasedOn)}',
                  stackTrailingOnLargeText: true,
                  chevron: true,
                  onTap: () => _openDetail(context, v.id),
                  trailing: Text(
                    vehicleMoney(v.currency, v.valueMinor),
                    style: PulseTheme.amount(c.textPrimary, size: 15),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// A plain error for a car amount field, or null when it is empty or holds
/// an amount the sheet can save: too big, negative or unreadable text, and
/// zero where [allowZero] is false.
String? vehicleAmountError(String text, {required bool allowZero}) {
  final t = text.trim();
  if (t.isEmpty) return null;
  final big = moneyTooBigError(t);
  if (big != null) return big;
  final v = parseMinor(t);
  if (v == null) {
    return allowZero
        ? 'Enter an amount of zero or more'
        : 'Enter an amount more than zero';
  }
  if (v == 0 && !allowZero) return 'Enter an amount more than zero';
  return null;
}

/// Add or edit a car. Name (or make and model), price paid and purchase date
/// are all it needs; the rest sits under "More details".
class AddVehicleSheet extends ConsumerStatefulWidget {
  const AddVehicleSheet({super.key, this.initial});
  final ManualHolding? initial;

  @override
  ConsumerState<AddVehicleSheet> createState() => _AddVehicleSheetState();
}

class _AddVehicleSheetState extends ConsumerState<AddVehicleSheet> {
  late final VehicleMeta? _m = widget.initial?.vehicle;
  late final _name = TextEditingController(text: widget.initial?.name);
  late final _price = TextEditingController(
    text: _m == null ? '' : _whole(_m.purchasePriceMinor),
  );
  late final _make = TextEditingController(text: _m?.make);
  late final _model = TextEditingController(text: _m?.model);
  late final _year = TextEditingController(text: _m?.year?.toString());
  late final _rate = TextEditingController(
    text: _pct(_m?.yearlyRatePct ?? 15).replaceAll('%', ''),
  );
  late final _reg = TextEditingController(text: _m?.registration);
  late CalDate? _date = _m?.purchasedOn;
  late String _currency = widget.initial?.currency ?? 'AED';
  late DepreciationModel _dep =
      _m?.depreciation ?? DepreciationModel.decliningBalance;
  late String? _loanId = _m?.loanId;
  late String? _policyId = _m?.policyId;
  bool _busy = false;

  static String _whole(int minor) => minor % 100 == 0
      ? (minor ~/ 100).toString()
      : (minor / 100).toStringAsFixed(2);

  @override
  void dispose() {
    for (final c in [_name, _price, _make, _model, _year, _rate, _reg]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _hasName =>
      _name.text.trim().isNotEmpty ||
      _make.text.trim().isNotEmpty ||
      _model.text.trim().isNotEmpty;

  int? get _priceMinor {
    final v = parseMinor(_price.text);
    return v == null || v <= 0 ? null : v;
  }

  double get _ratePct {
    final r = parseNumber(_rate.text);
    return r == null ? 15 : r.clamp(0, 100).toDouble();
  }

  bool get _valid => _hasName && _priceMinor != null && _date != null;

  /// Why the typed price cannot be used, shown under the field; null while
  /// it is empty or fine. A too big or negative price used to leave Save
  /// off with no word why.
  String? get _priceError => vehicleAmountError(_price.text, allowZero: false);

  /// [loans] and [policies] are null while they load; a link is then kept
  /// as it was rather than dropped.
  VehicleMeta _meta(List<Asset>? loans, List<InsurancePolicy>? policies) =>
      VehicleMeta(
        make: _make.text.trim(),
        model: _model.text.trim(),
        year: int.tryParse(_year.text.trim()),
        purchasePriceMinor: _priceMinor!,
        purchasedOn: _date!,
        depreciation: _dep,
        yearlyRatePct: _ratePct,
        // A value set earlier stays only while the price and date are the
        // same car; a new purchase restarts the curve.
        anchorValueMinor:
            _m != null &&
                _m.purchasePriceMinor == _priceMinor &&
                _m.purchasedOn == _date
            ? _m.anchorValueMinor
            : null,
        anchorOn:
            _m != null &&
                _m.purchasePriceMinor == _priceMinor &&
                _m.purchasedOn == _date
            ? _m.anchorOn
            : null,
        registration: _reg.text.trim(),
        loanId: loans == null || loans.any((l) => l.id == _loanId)
            ? _loanId
            : null,
        policyId: policies == null || policies.any((p) => p.id == _policyId)
            ? _policyId
            : null,
      );

  Future<void> _save(
    List<Asset>? loans,
    List<InsurancePolicy>? policies,
  ) async {
    if (!_valid) return;
    setState(() => _busy = true);
    try {
      await saveVehicle(
        ref,
        existing: widget.initial,
        name: _name.text,
        currency: _currency,
        meta: _meta(loans, policies),
      );
      invalidateVehicles(ref);
      if (mounted) Navigator.of(context).pop();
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

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final loadedLoans = ref.watch(vehicleLoanOptionsProvider).value;
    final loadedPolicies = ref.watch(motorPoliciesProvider).value;
    final loans = loadedLoans ?? const <Asset>[];
    final policies = loadedPolicies ?? const <InsurancePolicy>[];
    final today = ref.watch(vehicleTodayProvider);
    final editing = widget.initial != null;
    final preview = _valid
        ? vehicleValueMinor(_meta(loadedLoans, loadedPolicies), today)
        : null;
    final loanValue = loans.any((l) => l.id == _loanId) ? _loanId : null;
    final policyValue = policies.any((p) => p.id == _policyId)
        ? _policyId
        : null;
    final summary = [
      _currency,
      _modelLabel(_dep),
      if (loanValue != null) 'Loan linked',
      if (policyValue != null) 'Policy linked',
    ].join(' · ');
    return SheetScaffold(
      title: editing ? 'Edit car' : 'Add a car',
      subtitle: 'Its value is estimated on this phone as it gets older.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('vehicle-name'),
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              hintText: 'Name or make and model, like "Toyota Camry"',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('vehicle-price'),
            controller: _price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              hintText: 'Price you paid',
              prefixIcon: CurrencyPrefix(_currency),
              prefixIconConstraints: kCurrencyPrefixConstraints,
              errorText: _priceError,
              errorMaxLines: 2,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.md),
          PrimaryButton(
            key: const Key('vehicle-date'),
            label: _date == null ? 'Purchase date' : formatDate(_date!),
            icon: Icons.event_outlined,
            secondary: true,
            onPressed: () async {
              final d = await pickDate(context, initial: _date);
              if (d != null) setState(() => _date = d);
            },
          ),
          if (preview != null)
            Padding(
              padding: const EdgeInsets.only(top: Space.md),
              child: Text(
                'Worth about ${vehicleMoney(_currency, preview)} today',
                key: const Key('vehicle-preview'),
                style: context.tt.bodyMedium!.copyWith(color: c.textPrimary),
              ),
            ),
          const SizedBox(height: Space.lg),
          DisclosureSection(
            title: 'More details',
            summary: summary,
            children: [
              const FieldLabel('Currency'),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  for (final cur in const ['AED', 'INR'])
                    Pill(
                      cur,
                      key: Key('vehicle-currency-$cur'),
                      selected: _currency == cur,
                      onTap: () => setState(() => _currency = cur),
                    ),
                ],
              ),
              const FieldLabel('How its value falls'),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  for (final m in DepreciationModel.values)
                    Pill(
                      _modelLabel(m),
                      key: Key('vehicle-model-${m.name}'),
                      selected: _dep == m,
                      onTap: () => setState(() => _dep = m),
                    ),
                ],
              ),
              if (_dep != DepreciationModel.manual) ...[
                const SizedBox(height: Space.md),
                TextField(
                  key: const Key('vehicle-rate'),
                  controller: _rate,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    hintText: 'Yearly fall',
                    suffixText: '% a year',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: Space.xs),
                  child: Text(
                    _dep == DepreciationModel.indiaIdv
                        ? 'Used after 5 years, when the India table stops. 15% is an estimate you can change.'
                        : '15% a year is an estimate. Change it if you know better.',
                    style: context.tt.bodySmall!.copyWith(
                      color: c.textTertiary,
                    ),
                  ),
                ),
              ],
              const FieldLabel('Car'),
              TextField(
                controller: _make,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(hintText: 'Make'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: Space.md),
              TextField(
                controller: _model,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(hintText: 'Model'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: Space.md),
              TextField(
                controller: _year,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(hintText: 'Model year'),
              ),
              const SizedBox(height: Space.md),
              TextField(
                controller: _reg,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  hintText: 'Plate number (stays on this phone)',
                ),
              ),
              const FieldLabel('Car loan'),
              DropdownButtonFormField<String?>(
                key: ValueKey('vehicle-loan-$loanValue'),
                initialValue: loanValue,
                isExpanded: true,
                items: [
                  const DropdownMenuItem(value: null, child: Text('None')),
                  for (final l in loans)
                    DropdownMenuItem(
                      value: l.id,
                      child: Text(l.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setState(() => _loanId = v),
              ),
              if (loans.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: Space.xs),
                  child: Text(
                    'Add the loan under Other asset or loan to link it here.',
                    style: context.tt.bodySmall!.copyWith(
                      color: c.textTertiary,
                    ),
                  ),
                ),
              const FieldLabel('Motor insurance'),
              DropdownButtonFormField<String?>(
                key: ValueKey('vehicle-policy-$policyValue'),
                initialValue: policyValue,
                isExpanded: true,
                items: [
                  const DropdownMenuItem(value: null, child: Text('None')),
                  for (final p in policies)
                    DropdownMenuItem(
                      value: p.id,
                      child: Text(
                        p.planName.isEmpty
                            ? p.insurer
                            : '${p.insurer} · ${p.planName}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _policyId = v),
              ),
            ],
          ),
          const SizedBox(height: Space.xl),
          PrimaryButton(
            key: const Key('vehicle-save'),
            label: editing ? 'Save changes' : 'Add car',
            loading: _busy,
            onPressed: _valid ? () => _save(loadedLoans, loadedPolicies) : null,
          ),
        ],
      ),
    );
  }
}

/// "Set today's value": the curve restarts from the amount typed.
class SetVehicleValueSheet extends ConsumerStatefulWidget {
  const SetVehicleValueSheet({super.key, required this.view});
  final VehicleView view;

  @override
  ConsumerState<SetVehicleValueSheet> createState() =>
      _SetVehicleValueSheetState();
}

class _SetVehicleValueSheetState extends ConsumerState<SetVehicleValueSheet> {
  late final _value = TextEditingController(
    text: (widget.view.valueMinor / 100).round().toString(),
  );
  bool _busy = false;

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  int? get _minor {
    final v = parseMinor(_value.text);
    return v == null || v < 0 ? null : v;
  }

  Future<void> _save() async {
    final m = widget.view.meta, v = _minor;
    if (m == null || v == null) return;
    setState(() => _busy = true);
    try {
      final today = ref.read(vehicleTodayProvider);
      await saveVehicle(
        ref,
        existing: widget.view.holding,
        name: widget.view.name,
        currency: widget.view.currency,
        meta: vehicleWithAnchor(m, v, today),
      );
      invalidateVehicles(ref);
      if (mounted) Navigator.of(context).pop();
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

  @override
  Widget build(BuildContext context) => SheetScaffold(
    title: "Set today's value",
    subtitle: 'From a valuation or a dealer quote. The estimate carries on from here.',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('vehicle-anchor'),
          controller: _value,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            hintText: 'Value today',
            prefixIcon: CurrencyPrefix(widget.view.currency),
            prefixIconConstraints: kCurrencyPrefixConstraints,
            errorText: vehicleAmountError(_value.text, allowZero: true),
            errorMaxLines: 2,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: Space.xl),
        PrimaryButton(
          key: const Key('vehicle-anchor-save'),
          label: 'Save value',
          loading: _busy,
          onPressed: _minor == null ? null : _save,
        ),
      ],
    ),
  );
}

/// One car: value today, the next five years, equity, insurance, details.
class VehicleDetailScreen extends ConsumerWidget {
  const VehicleDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(vehiclesProvider);
    final view = list.value?.where((v) => v.id == id).firstOrNull;
    return Scaffold(
      appBar: AppBar(
        title: Text(view?.name ?? '', overflow: TextOverflow.ellipsis),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        actions: [
          if (view != null)
            IconButton(
              key: const Key('vehicle-edit'),
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => openAddVehicle(context, initial: view.holding),
            ),
        ],
      ),
      body: view == null
          ? (list.isLoading
                ? const SkeletonList(rows: 4)
                : const EmptyState(
                    icon: Icons.directions_car_outlined,
                    title: 'Car not found',
                    message: 'It may have been deleted.',
                  ))
          : _VehicleBody(view),
    );
  }
}

class _VehicleBody extends ConsumerWidget {
  const _VehicleBody(this.view);
  final VehicleView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final m = view.meta;
    final cur = view.currency;
    final today = ref.watch(vehicleTodayProvider);
    final loans = ref.watch(vehicleLoanOptionsProvider).value ?? const [];
    final policies = ref.watch(motorPoliciesProvider).value ?? const [];
    final loan = m?.loanId == null
        ? null
        : loans.where((l) => l.id == m!.loanId).firstOrNull;
    final policy = m?.policyId == null
        ? null
        : policies.where((p) => p.id == m!.policyId).firstOrNull;
    final curve = m == null ? const <(CalDate, int)>[] : vehicleCurve(m, today);
    Widget kv(String k, String v, {Key? key}) => ListRow(
      dense: true,
      title: k,
      stackTrailingOnLargeText: true,
      trailing: Text(
        v,
        key: key,
        style: PulseTheme.amount(c.textPrimary, size: 15),
      ),
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: 60),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Worth today', style: context.tt.bodyMedium),
              const SizedBox(height: Space.xs),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  vehicleMoney(cur, view.valueMinor),
                  key: const Key('vehicle-value'),
                  style: PulseTheme.amount(c.textPrimary, size: 34),
                ),
              ),
              if (m != null)
                Padding(
                  padding: const EdgeInsets.only(top: Space.xs),
                  child: Text(
                    m.anchorOn != null &&
                            m.depreciation != DepreciationModel.manual
                        ? '${_modelNote(m)}, from the value you set on ${formatDate(m.anchorOn!)}'
                        : _modelNote(m),
                    style: context.tt.bodySmall,
                  ),
                ),
            ],
          ),
        ),
        if (m != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.lg,
              Space.gutter,
              0,
            ),
            child: PrimaryButton(
              key: const Key('vehicle-set-value'),
              label: "Set today's value",
              icon: Icons.edit_note_rounded,
              secondary: true,
              onPressed: () => showPulseSheet<void>(
                context,
                builder: (_) => SetVehicleValueSheet(view: view),
              ),
            ),
          ),
        if (curve.length > 1) ...[
          const SectionHeader('Next 5 years'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: InspectLineChart(
              labels: [
                for (var k = 0; k < curve.length; k++)
                  k == 0 ? 'Now' : (k % 12 == 0 ? '${k ~/ 12}y' : ''),
              ],
              title: (k) => formatDate(curve[k].$1),
              fill: true,
              height: 140,
              format: (x) => vehicleMoney(cur, (x * 100).round()),
              series: [
                ChartSeries('Value', [
                  for (final p in curve) p.$2 / 100,
                ], c.accent),
              ],
            ),
          ),
          RowGroup(
            children: [
              for (final y in const [1, 3, 5])
                kv(
                  'In $y ${y == 1 ? 'year' : 'years'}',
                  vehicleMoney(cur, curve[y * 12].$2),
                ),
            ],
          ),
        ],
        if (loan != null) ...[
          const SectionHeader('Car loan'),
          RowGroup(
            children: [
              kv(
                'Still owed on ${loan.name}',
                ref.watch(homeMoneyProvider).fmt(loan.value, decimals: false),
              ),
              _equityRow(context, ref, loan, kv),
            ],
          ),
        ],
        if (policy != null) ...[
          const SectionHeader('Motor insurance'),
          RowGroup(
            children: [
              kv('Insurer', policy.insurer),
              if (policy.details['insuredValueMinor'] is num)
                kv(
                  'Insured value',
                  vehicleMoney(
                    policy.currency,
                    (policy.details['insuredValueMinor']! as num).round(),
                  ),
                  key: const Key('vehicle-insured-value'),
                ),
              if (policy.renewsOn != null)
                kv('Renews', formatDate(policy.renewsOn!)),
            ],
          ),
        ],
        if (m != null) ...[
          const SectionHeader('Details'),
          RowGroup(
            children: [
              kv('Paid', vehicleMoney(cur, m.purchasePriceMinor)),
              kv('Bought', formatDate(m.purchasedOn)),
              if ('${m.make} ${m.model}'.trim().isNotEmpty)
                kv('Car', '${m.make} ${m.model}'.trim()),
              if (m.year != null) kv('Model year', '${m.year}'),
              if (m.registration.isNotEmpty)
                kv('Plate', maskedRegistration(m.registration)),
            ],
          ),
        ],
        const SizedBox(height: Space.xl),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: PrimaryButton(
            key: const Key('vehicle-delete'),
            label: 'Delete this car',
            destructive: true,
            secondary: true,
            onPressed: () async {
              final ok = await _confirmDelete(context, ref, view);
              if (ok && context.mounted) Navigator.of(context).maybePop();
            },
          ),
        ),
      ],
    );
  }

  /// Value minus what is still owed, in the home currency (#582): the loan
  /// comes from net worth already in it, and so does a car held in another
  /// currency.
  Widget _equityRow(
    BuildContext context,
    WidgetRef ref,
    Asset loan,
    Widget Function(String, String, {Key? key}) kv,
  ) {
    final owed = (loan.value * 100).round();
    final home = ref.watch(homeMoneyProvider);
    int? valueAed;
    var about = false;
    if (view.currency.toUpperCase() == home.code) {
      valueAed = view.valueMinor;
    } else {
      final own = ref
          .watch(assetsProvider)
          .value
          ?.where((a) => a.id == view.id)
          .firstOrNull;
      if (own != null) {
        valueAed = (own.value * 100).round();
        about = true;
      }
    }
    if (valueAed == null) {
      return kv('Yours after the loan', 'Not known yet');
    }
    return kv(
      'Yours after the loan',
      '${about ? 'About ' : ''}${home.fmtMinor(valueAed - owed, decimals: false)}',
      key: const Key('vehicle-equity'),
    );
  }
}
