/// Retirement and small savings (#547): PPF, EPF, NPS, Sukanya Samriddhi and
/// other retirement accounts. The user types the balance from a statement
/// and its date; PPF, EPF and Sukanya grow at the rate the user entered,
/// and NPS keeps the typed balance. Statements come once a year, so each
/// account asks for a new balance when its balance is over a year old.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/holdings/holding_meta.dart';
import '../../core/engine/holdings/retirement.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../insurance/tax_summary_screen.dart' show IndiaTaxEntry;
import 'retirement_providers.dart';
import 'wealth_widgets.dart';

export '../../core/engine/holdings/retirement.dart' show needsBalanceUpdate;

/// Schemes offered in the add sheet, in order. Gratuity has its own screens.
const retirementSchemeChoices = [
  RetirementScheme.ppf,
  RetirementScheme.epf,
  RetirementScheme.nps,
  RetirementScheme.ssy,
  RetirementScheme.other,
];

const _currencies = ['INR', 'AED'];

String retirementSchemeLabel(RetirementScheme s) => switch (s) {
  RetirementScheme.ppf => 'PPF',
  RetirementScheme.epf => 'EPF',
  RetirementScheme.nps => 'NPS',
  RetirementScheme.ssy => 'Sukanya',
  RetirementScheme.gratuity => 'Gratuity',
  RetirementScheme.other => 'Other',
};

String _schemeLong(RetirementScheme s) => switch (s) {
  RetirementScheme.ppf => 'Public Provident Fund',
  RetirementScheme.epf => 'Employees Provident Fund',
  RetirementScheme.nps => 'National Pension System',
  RetirementScheme.ssy => 'Sukanya Samriddhi',
  RetirementScheme.gratuity => 'Gratuity',
  RetirementScheme.other => 'Retirement account',
};

IconData _schemeIcon(RetirementScheme s) => switch (s) {
  RetirementScheme.ssy => Icons.child_care_outlined,
  RetirementScheme.nps => Icons.elderly_outlined,
  RetirementScheme.epf => Icons.work_outline_rounded,
  _ => Icons.savings_outlined,
};

/// Schemes whose form asks what you put in each year (#637): the ones that
/// grow, and NPS, whose own contribution fills 80CCD(1B).
bool _takesContribution(RetirementScheme s) =>
    retirementGrows(s) || s == RetirementScheme.nps;

/// The yearly contribution field's words (#637). EPF counts only the
/// employee's own share toward 80C.
String retirementContributionLabel(RetirementScheme s) => switch (s) {
  RetirementScheme.epf => 'Your own share each year',
  RetirementScheme.nps => 'You put in each year',
  _ => 'You add each year',
};

/// "₹1,25,000" or "AED 125,000" for a minor-unit amount in [currency]:
/// rupees with the rupee sign and lakh grouping, like every other page
/// (#622).
String retirementMoney(String currency, int minor) =>
    Money.fmt(minor / 100, currency, decimals: false);

String _rateText(int bps) {
  final p = bps / 100;
  return p == p.roundToDouble() ? p.toStringAsFixed(0) : '$p';
}

// ---- Section ---------------------------------------------------------------

/// The Retirement block on the Wealth tab: one row per account with its
/// value and maturity, an Add action and an empty state.
class RetirementSection extends ConsumerWidget {
  const RetirementSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(retirementHoldingsProvider);
    final today = ref.watch(retirementTodayProvider);
    final items = list.value ?? const <ManualHolding>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SectionHeader(
          'Retirement',
          action: items.isEmpty ? null : 'Add',
          onAction: () => openAddRetirement(context),
        ),
        if (list.isLoading && list.value == null)
          const SkeletonList(rows: 2)
        else if (items.isEmpty)
          EmptyState(
            icon: Icons.savings_outlined,
            title: 'No retirement accounts yet',
            message: 'Add PPF, EPF, NPS or Sukanya Samriddhi so your net worth counts them.',
            action: PrimaryButton(
              label: 'Add an account',
              icon: Icons.add_rounded,
              expand: false,
              onPressed: () => openAddRetirement(context),
            ),
          )
        else
          RowGroup(
            indent: ListRow.leadingInset,
            children: [
              for (final h in items) _AccountRow(holding: h, today: today),
            ],
          ),
        // The India tax summary, only for people with something Indian in
        // Pulse (#553).
        const IndiaTaxEntry(),
      ],
    );
  }
}

Future<void> openAddRetirement(
  BuildContext context, {
  ManualHolding? initial,
}) => showPulseSheet<void>(
  context,
  full: true,
  builder: (_) => AddRetirementSheet(initial: initial),
);

class _AccountRow extends ConsumerWidget {
  const _AccountRow({required this.holding, required this.today});
  final ManualHolding holding;
  final CalDate today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final m = holding.retirement;
    final maturity = m == null ? null : retirementMaturity(m);
    final stale = m != null && needsBalanceUpdate(m, today);
    final subtitle = stale
        ? 'Update your balance'
        : maturity != null
        ? 'Matures ${formatDate(maturity)}'
        : m != null
        ? 'Balance from ${formatDate(m.balanceOn)}'
        : null;
    final row = ListRow(
      leading: IconWell(_schemeIcon(m?.scheme ?? RetirementScheme.other)),
      title: holding.name,
      subtitle: subtitle,
      subtitleColor: stale ? c.warning : null,
      stackTrailingOnLargeText: true,
      chevron: true,
      trailing: Text(
        retirementMoney(holding.currency, retirementValueToday(holding, today)),
        style: PulseTheme.amount(c.textPrimary, size: 15),
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RetirementDetailScreen(holdingId: holding.id),
        ),
      ),
    );
    return Dismissible(
      key: Key('retirement_swipe_${holding.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: c.negative,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: Space.gutter),
        child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
      ),
      confirmDismiss: (_) => _confirmDelete(context, ref, holding),
      child: row,
    );
  }
}

Future<bool> _confirmDelete(
  BuildContext context,
  WidgetRef ref,
  ManualHolding h,
) async {
  final ok = await confirmAction(
    context,
    title: 'Delete ${h.name}?',
    message: 'It stops counting in your net worth.',
    confirm: 'Delete',
  );
  if (ok != true) return false;
  await deleteRetirementHolding(ref, h.id);
  return true;
}

// ---- Add / edit sheet --------------------------------------------------------

/// Add or edit a retirement account. Balance and its date are required; the
/// rest sits under More details. The rate is prefilled with the last
/// published rate Pulse knows and its date, and stays editable.
class AddRetirementSheet extends ConsumerStatefulWidget {
  const AddRetirementSheet({super.key, this.initial});
  final ManualHolding? initial;

  @override
  ConsumerState<AddRetirementSheet> createState() => _AddRetirementSheetState();
}

class _AddRetirementSheetState extends ConsumerState<AddRetirementSheet> {
  late final RetirementMeta? _old = widget.initial?.retirement;
  late RetirementScheme _scheme = _old?.scheme ?? RetirementScheme.ppf;
  late String _currency = widget.initial?.currency ?? 'INR';
  late final _balance = TextEditingController(
    text: _old == null ? '' : _fmt(_old.balanceMinor),
  );
  late CalDate? _balanceOn = _old?.balanceOn;
  late final _provider = TextEditingController(text: _old?.provider);
  late final _name = TextEditingController(
    text: widget.initial == null || widget.initial!.name == _autoName
        ? ''
        : widget.initial!.name,
  );
  late final _contribution = TextEditingController(
    text: _old?.yearlyContributionMinor == null
        ? ''
        : _fmt(_old!.yearlyContributionMinor!),
  );
  late final _rate = TextEditingController(
    text: _old?.rateBps == null ? '' : _rateText(_old!.rateBps!),
  );
  late CalDate? _rateOn = _old?.rateOn;
  late CalDate? _openedOn = _old?.openedOn;
  late CalDate? _maturesOn = _old?.maturesOn;
  late String? _tier = _old?.details['tier'] as String?;

  /// The suggestion now in the rate field, while the user has not changed
  /// it, so a scheme switch can swap it for that scheme's suggestion.
  SuggestedRate? _suggested;
  bool _busy = false;

  String get _autoName {
    final p = (_old?.provider ?? '').trim();
    final label = retirementSchemeLabel(_old?.scheme ?? _scheme);
    return p.isEmpty ? label : '$label, $p';
  }

  static String _fmt(int minor) {
    final v = minor / 100;
    return v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();
  }

  @override
  void initState() {
    super.initState();
    if (widget.initial == null) _suggest(_scheme);
  }

  @override
  void dispose() {
    for (final c in [_balance, _provider, _name, _contribution, _rate]) {
      c.dispose();
    }
    super.dispose();
  }

  void _suggest(RetirementScheme s) {
    final untouched =
        _rate.text.isEmpty ||
        (_suggested != null &&
            _rate.text == _rateText(_suggested!.rateBps) &&
            _rateOn == _suggested!.publishedOn);
    if (!untouched) return;
    final next = suggestedRetirementRates[s];
    _suggested = next;
    _rate.text = next == null ? '' : _rateText(next.rateBps);
    _rateOn = next?.publishedOn;
  }

  int? get _balanceMinor => parseMinor(_balance.text);
  int? get _rateBps {
    final v = parseNumber(_rate.text);
    return v == null || v <= 0 || v > 50 ? null : (v * 100).round();
  }

  /// Why the typed rate can't be used, or null when it is empty or fine.
  /// A rate over 50% used to be dropped silently and the account saved
  /// without one (#615).
  String? get _rateError {
    final t = _rate.text.trim();
    if (t.isEmpty || _rateBps != null) return null;
    final v = parseNumber(t);
    if (v != null && v > 50) return 'Enter a rate of 50% or less';
    return 'Enter a rate above zero, like 7.1';
  }

  /// Why the yearly contribution can't be used, or null.
  String? get _contributionError {
    final t = _contribution.text.trim();
    if (t.isEmpty || parseMinor(t) != null) return null;
    return moneyTooBigError(t) ?? 'Enter an amount of zero or more';
  }

  bool get _valid =>
      _balanceMinor != null &&
      _balanceOn != null &&
      // The rate field only shows for a scheme that grows, the yearly
      // contribution also for NPS (#637).
      (!retirementGrows(_scheme) || _rateError == null) &&
      (!_takesContribution(_scheme) || _contributionError == null);

  RetirementMeta _meta() {
    final details = {...?_old?.details}..remove('tier');
    if (_scheme == RetirementScheme.nps && _tier != null) {
      details['tier'] = _tier;
    }
    if (_scheme != RetirementScheme.ppf) details.remove('extendedBlocks');
    final rate = _rateBps;
    return RetirementMeta(
      scheme: _scheme,
      provider: _provider.text.trim(),
      openedOn: _openedOn,
      balanceMinor: _balanceMinor!,
      balanceOn: _balanceOn!,
      // Only kept where the form asks for it (#637).
      yearlyContributionMinor: _takesContribution(_scheme)
          ? parseMinor(_contribution.text)
          : null,
      rateBps: rate,
      rateOn: rate == null ? null : _rateOn,
      maturesOn: _scheme == RetirementScheme.ppf && _openedOn != null
          ? null
          : _maturesOn,
      details: details,
    );
  }

  String _nameFor(RetirementMeta m) {
    final typed = _name.text.trim();
    if (typed.isNotEmpty) return typed;
    final label = retirementSchemeLabel(m.scheme);
    return m.provider.isEmpty ? label : '$label, ${m.provider}';
  }

  Future<void> _save() async {
    if (!_valid) return;
    setState(() => _busy = true);
    try {
      final m = _meta();
      final old = widget.initial;
      final h = ManualHolding(
        id: old?.id ?? '',
        kind: RetirementMeta.kind,
        name: _nameFor(m),
        currency: _currency,
        meta: m.toJson(),
        owner: old?.owner ?? 'me',
        isPrivate: old?.isPrivate ?? false,
      );
      await saveRetirementHolding(ref, h, ref.read(retirementTodayProvider));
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

  Widget _dateButton(
    String empty,
    CalDate? value,
    ValueChanged<CalDate?> set, {
    Key? key,
    bool future = false,
    bool clearable = true,
  }) {
    final c = context.pc;
    return Row(
      children: [
        Expanded(
          child: PrimaryButton(
            key: key,
            label: value == null ? empty : '$empty: ${formatDate(value)}',
            icon: Icons.event_outlined,
            secondary: true,
            onPressed: () async {
              final d = await pickDate(context, initial: value, future: future);
              if (d != null) setState(() => set(d));
            },
          ),
        ),
        if (value != null && clearable) ...[
          const SizedBox(width: Space.sm),
          IconButton(
            tooltip: 'Clear date',
            onPressed: () => setState(() => set(null)),
            icon: Icon(Icons.close_rounded, color: c.textTertiary),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final editing = widget.initial != null;
    final today = ref.watch(retirementTodayProvider);
    final grows = retirementGrows(_scheme);
    final ppfMaturityDate = _scheme == RetirementScheme.ppf && _openedOn != null
        ? ppfMaturity(_openedOn!, extendedBlocks: ppfExtendedBlocks(_meta0()))
        : null;
    final hasMore =
        editing &&
        (_provider.text.isNotEmpty ||
            _openedOn != null ||
            _contribution.text.isNotEmpty ||
            _rate.text.isNotEmpty ||
            _maturesOn != null);
    return SheetScaffold(
      title: editing ? 'Edit account' : 'Add a retirement account',
      subtitle: 'Type the balance from your latest statement.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final s in retirementSchemeChoices)
                Pill(
                  retirementSchemeLabel(s),
                  key: Key('retirement-scheme-${s.name}'),
                  selected: _scheme == s,
                  onTap: () => setState(() {
                    _scheme = s;
                    if (!editing || _rate.text.isEmpty) _suggest(s);
                  }),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Text(_schemeLong(_scheme), style: context.tt.bodySmall),
          ),
          if (_scheme == RetirementScheme.nps) ...[
            const FieldLabel('Tier'),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final t in const ['1', '2'])
                  Pill(
                    'Tier $t',
                    selected: _tier == t,
                    onTap: () => setState(() => _tier = _tier == t ? null : t),
                  ),
              ],
            ),
          ],
          const FieldLabel('Balance'),
          TextField(
            key: const Key('retirement-balance'),
            controller: _balance,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              hintText: 'Balance on your statement',
              prefixIcon: CurrencyPrefix(_currency),
              prefixIconConstraints: kCurrencyPrefixConstraints,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final k in _currencies)
                Pill(
                  k,
                  selected: _currency == k,
                  onTap: () => setState(() => _currency = k),
                ),
            ],
          ),
          const SizedBox(height: Space.md),
          _dateButton(
            'Balance as of',
            _balanceOn,
            (d) => _balanceOn = d,
            key: const Key('retirement-balance-date'),
            clearable: false,
          ),
          if (_balanceOn == null)
            Padding(
              padding: const EdgeInsets.only(top: Space.sm),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'The date on the statement.',
                      style: context.tt.bodySmall,
                    ),
                  ),
                  TextAction(
                    'Use today',
                    onTap: () => setState(() => _balanceOn = today),
                  ),
                ],
              ),
            ),
          const SizedBox(height: Space.md),
          DisclosureSection(
            title: 'More details',
            summary: grows
                ? 'Rate, yearly contribution, dates'
                : _takesContribution(_scheme)
                ? 'Yearly contribution, provider, dates'
                : 'Provider, dates',
            initiallyExpanded: hasMore,
            children: [
              TextField(
                controller: _provider,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  hintText: 'Bank, post office or employer',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: Space.md),
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText:
                      'Name (optional), like "${_scheme == RetirementScheme.ssy ? 'Daughter' : 'My'} ${retirementSchemeLabel(_scheme)}"',
                ),
              ),
              const SizedBox(height: Space.md),
              _dateButton('Opened', _openedOn, (d) => _openedOn = d),
              if (_takesContribution(_scheme)) ...[
                const SizedBox(height: Space.md),
                TextField(
                  key: const Key('retirement-contribution'),
                  controller: _contribution,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    hintText: retirementContributionLabel(_scheme),
                    prefixIcon: CurrencyPrefix(_currency),
                    prefixIconConstraints: kCurrencyPrefixConstraints,
                    errorText: _contributionError,
                    errorMaxLines: 2,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                if (_scheme == RetirementScheme.nps)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.xs),
                    child: Text(
                      'What you put in yourself in a year. It fills 80CCD(1B) in the India tax view.',
                      style: context.tt.bodySmall,
                    ),
                  ),
              ],
              if (grows) ...[
                const SizedBox(height: Space.md),
                TextField(
                  key: const Key('retirement-rate'),
                  controller: _rate,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Interest rate a year',
                    suffixText: '%',
                    errorText: _rateError,
                    errorMaxLines: 2,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: Space.sm),
                _dateButton('Rate published', _rateOn, (d) => _rateOn = d),
                if (_suggested != null &&
                    _rate.text == _rateText(_suggested!.rateBps))
                  Padding(
                    padding: const EdgeInsets.only(top: Space.sm),
                    child: Text(
                      'Suggested: ${_rateText(_suggested!.rateBps)}% published ${formatDate(_suggested!.publishedOn)}. '
                      'Rates change, so check yours and change it if needed.',
                      style: context.tt.bodySmall,
                    ),
                  ),
              ],
              const SizedBox(height: Space.md),
              if (ppfMaturityDate != null)
                Text(
                  'Matures ${formatDate(ppfMaturityDate)}: 15 full financial years after the year it was opened.',
                  style: context.tt.bodySmall,
                )
              else
                _dateButton(
                  'Matures',
                  _maturesOn,
                  (d) => _maturesOn = d,
                  future: true,
                ),
              if (!grows)
                Padding(
                  padding: const EdgeInsets.only(top: Space.sm),
                  child: Text(
                    'Pulse keeps the balance you type. Update it when a new statement comes.',
                    style: context.tt.bodySmall!.copyWith(
                      color: c.textTertiary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: Space.xl),
          PrimaryButton(
            key: const Key('retirement-save'),
            label: editing ? 'Save changes' : 'Add account',
            loading: _busy,
            onPressed: _valid ? _save : null,
          ),
        ],
      ),
    );
  }

  /// Old details for the PPF preview (extensions), even before the form is
  /// valid.
  RetirementMeta _meta0() =>
      _old ??
      RetirementMeta(
        scheme: _scheme,
        balanceMinor: 0,
        balanceOn: const CalDate(2000, 1, 1),
      );
}

// ---- Detail ------------------------------------------------------------------

/// One account: value today, an estimate at maturity, the PPF maturity and
/// extension option, the yearly balance nudge and the details.
class RetirementDetailScreen extends ConsumerWidget {
  const RetirementDetailScreen({super.key, required this.holdingId});
  final String holdingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(retirementHoldingsProvider);
    final h = list.value?.where((x) => x.id == holdingId).firstOrNull;
    return Scaffold(
      appBar: AppBar(
        title: Text(h?.name ?? '', overflow: TextOverflow.ellipsis),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        actions: [
          if (h != null)
            IconButton(
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => openAddRetirement(context, initial: h),
            ),
        ],
      ),
      body: h == null
          ? (list.isLoading
                ? const SkeletonList(rows: 4)
                : const EmptyState(
                    icon: Icons.savings_outlined,
                    title: 'Account not found',
                    message: 'It may have been deleted.',
                  ))
          : _DetailBody(h),
    );
  }
}

class _DetailBody extends ConsumerWidget {
  const _DetailBody(this.h);
  final ManualHolding h;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final today = ref.watch(retirementTodayProvider);
    final m = h.retirement;
    final value = retirementValueToday(h, today);
    String money(int v) => retirementMoney(h.currency, v);
    final maturity = m == null ? null : retirementMaturity(m);
    final projection = m == null || maturity == null || maturity <= today
        ? null
        : projectRetirementMinor(m, maturity);
    final stale = m != null && needsBalanceUpdate(m, today);
    final grows = m != null && retirementGrows(m.scheme);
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
                  money(value),
                  key: const Key('retirement-value-today'),
                  style: PulseTheme.amount(c.textPrimary, size: 36),
                ),
              ),
              if (m != null) ...[
                const SizedBox(height: Space.xs),
                Text(
                  grows && m.rateBps != null && today > m.balanceOn
                      ? '${money(m.balanceMinor)} on ${formatDate(m.balanceOn)}, grown at your rate of ${_rateText(m.rateBps!)}%. An estimate until your next statement.'
                      : 'The balance you typed, as of ${formatDate(m.balanceOn)}.',
                  style: context.tt.bodySmall,
                ),
              ],
            ],
          ),
        ),
        if (stale) ...[
          const SizedBox(height: Space.lg),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Update your balance', style: context.tt.titleSmall),
                  const SizedBox(height: Space.xs),
                  Text(
                    'Your balance is from ${formatDate(m.balanceOn)}. Type the one on this year\'s statement so the value stays right.',
                    style: context.tt.bodySmall,
                  ),
                  const SizedBox(height: Space.md),
                  PrimaryButton(
                    label: 'Update balance',
                    secondary: true,
                    onPressed: () => openAddRetirement(context, initial: h),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (projection != null) ...[
          const SectionHeader('At maturity'),
          RowGroup(
            children: [
              ListRow(
                dense: true,
                title: 'Estimate on ${formatDate(maturity!)}',
                subtitle: 'If the rate and yearly contribution stay as they are. Not a promise.',
                subtitleMaxLines: null,
                stackTrailingOnLargeText: true,
                trailing: Text(
                  money(projection),
                  key: const Key('retirement-projection'),
                  style: PulseTheme.amount(c.textPrimary, size: 15),
                ),
              ),
            ],
          ),
        ],
        if (m?.scheme == RetirementScheme.ppf) _PpfExtension(h: h, m: m!),
        const SectionHeader('Details'),
        RowGroup(
          children: [
            if (m != null) ...[
              _kv(context, 'Scheme', _schemeLong(m.scheme)),
              if (m.details['tier'] is String)
                _kv(context, 'Tier', 'Tier ${m.details['tier']}'),
              if (m.provider.isNotEmpty) _kv(context, 'With', m.provider),
              if (m.openedOn != null)
                _kv(context, 'Opened', formatDate(m.openedOn!)),
              _kv(context, 'Balance', money(m.balanceMinor)),
              _kv(context, 'Balance as of', formatDate(m.balanceOn)),
              if (m.yearlyContributionMinor != null)
                _kv(
                  context,
                  retirementContributionLabel(m.scheme),
                  money(m.yearlyContributionMinor!),
                ),
              if (m.rateBps != null)
                _kv(
                  context,
                  'Rate',
                  m.rateOn == null
                      ? '${_rateText(m.rateBps!)}%'
                      : '${_rateText(m.rateBps!)}% from ${formatDate(m.rateOn!)}',
                ),
              if (maturity != null)
                _kv(context, 'Matures', formatDate(maturity)),
            ],
          ],
        ),
        const SizedBox(height: Space.xl),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: PrimaryButton(
            key: const Key('retirement-delete'),
            label: 'Delete this account',
            destructive: true,
            secondary: true,
            onPressed: () async {
              if (await _confirmDelete(context, ref, h) && context.mounted) {
                Navigator.of(context).maybePop();
              }
            },
          ),
        ),
      ],
    );
  }
}

class _PpfExtension extends ConsumerWidget {
  const _PpfExtension({required this.h, required this.m});
  final ManualHolding h;
  final RetirementMeta m;

  Future<void> _change(WidgetRef ref, int by) async {
    final next = withPpfExtension(m, by: by);
    await saveRetirementHolding(
      ref,
      h.copyWith(meta: next.toJson()),
      ref.read(retirementTodayProvider),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final blocks = ppfExtendedBlocks(m);
    final maturity = retirementMaturity(m);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SectionHeader('PPF maturity'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                maturity == null
                    ? 'Add the date it was opened to see when it matures.'
                    : blocks == 0
                    ? 'Matures ${formatDate(maturity)}. You can keep it going in blocks of 5 years: tell your bank or post office within a year of maturity.'
                    : 'Matures ${formatDate(maturity)}, with $blocks ${blocks == 1 ? 'extension' : 'extensions'} of 5 years.',
                style: context.tt.bodySmall,
              ),
              if (maturity != null) ...[
                const SizedBox(height: Space.md),
                PrimaryButton(
                  key: const Key('retirement-extend'),
                  label: 'Extend by 5 years',
                  icon: Icons.update_rounded,
                  secondary: true,
                  onPressed: () => _change(ref, 1),
                ),
                if (blocks > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.sm),
                    child: TextAction(
                      'Remove the last extension',
                      onTap: () => _change(ref, -1),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

Widget _kv(BuildContext context, String k, String v) => ListRow(
  dense: true,
  title: k,
  stackTrailingOnLargeText: true,
  trailing: Text(v, style: PulseTheme.amount(context.pc.textPrimary, size: 15)),
);
