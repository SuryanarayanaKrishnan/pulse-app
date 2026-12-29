/// Fixed deposits on the Wealth tab (#545): the list section, the add and
/// edit sheet, and the detail screen with "Renewed or paid out?" once a
/// deposit matures. Values come from the deposit engine, on this phone.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/holdings/deposits.dart';
import '../../core/engine/holdings/holding_meta.dart';
import '../../core/engine/valuation.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/providers.dart';
import '../../data/wealth_models.dart';
import 'deposit_providers.dart';
import 'document_screens.dart' show statusColor;
import 'wealth_widgets.dart';

const _depositCurrencies = ['AED', 'INR'];

String compoundingLabel(Compounding c) => switch (c) {
  Compounding.monthly => 'Monthly',
  Compounding.quarterly => 'Every 3 months',
  Compounding.halfYearly => 'Every 6 months',
  Compounding.yearly => 'Yearly',
  Compounding.atMaturity => 'At maturity',
};

String payoutLabel(DepositPayout p) => switch (p) {
  DepositPayout.cumulative => 'Kept in the deposit',
  DepositPayout.periodic => 'Paid out to me',
};

/// "7.25%" from basis points.
String rateText(int bps) {
  final v = bps / 100;
  final s = v.toStringAsFixed(2);
  return '${s.endsWith('00')
      ? v.toStringAsFixed(0)
      : s.endsWith('0')
      ? v.toStringAsFixed(1)
      : s}%';
}

/// "Apr 2026 to Mar 2027" for the Indian financial year starting [y].
String indiaFyLabel(int y) => 'Apr $y to Mar ${y + 1}';

Future<void> _openDetail(BuildContext context, String id) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DepositDetailScreen(depositId: id),
      ),
    );

Future<void> _openSheet(BuildContext context, {DepositView? initial}) =>
    showPulseSheet<void>(
      context,
      full: true,
      builder: (_) => AddDepositSheet(initial: initial),
    );

/// Asks, then removes a deposit and its reminders. True when removed.
Future<bool> confirmDeleteDeposit(
  BuildContext context,
  WidgetRef ref,
  DepositView v, {
  bool paidOut = false,
}) async {
  final ok = await confirmAction(
    context,
    title: paidOut ? 'Mark ${v.title} as paid out?' : 'Delete ${v.title}?',
    message: paidOut
        ? 'The money came back to you, so this deposit leaves your net worth and its reminders stop.'
        : 'It leaves your net worth and its maturity reminders stop.',
    cancel: 'Cancel',
    confirm: paidOut ? 'Paid out' : 'Delete',
  );
  if (ok != true) return false;
  await ref.read(depositServiceProvider).delete(v.id);
  invalidateDeposits(ref);
  return true;
}

/// Fixed deposits on the Wealth tab: value today and maturity for each, an
/// Add action, and a short empty state.
class DepositSection extends ConsumerWidget {
  const DepositSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final list = ref.watch(depositsProvider).value ?? const <DepositView>[];
    final header = SectionHeader(
      'Fixed deposits',
      action: 'Add',
      onAction: () => _openSheet(context),
    );
    if (list.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Text(
              'Add an FD with its amount, rate and term. Pulse works out its value as interest adds up and reminds you before it matures.',
              style: context.tt.bodySmall,
            ),
          ),
        ],
      );
    }
    final sorted = [...list]
      ..sort((a, b) => a.meta.maturesOn.compareTo(b.meta.maturesOn));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        RowGroup(
          children: [
            for (final v in sorted)
              Dismissible(
                key: Key('fd_swipe_${v.id}'),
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
                confirmDismiss: (_) => confirmDeleteDeposit(context, ref, v),
                child: ListRow(
                  key: Key('fd_row_${v.id}'),
                  leading: IconWell(Icons.savings_outlined, color: c.calm),
                  title: v.title,
                  subtitle: v.matured
                      ? 'Matured. Renewed or paid out?'
                      : 'Matures ${formatDate(v.meta.maturesOn)} · ${rateText(v.meta.rateBps)}',
                  subtitleColor: v.matured
                      ? c.warning
                      : statusColor(
                          context,
                          dueStatus(v.meta.maturesOn, v.today, soonDays: 7),
                        ),
                  chevron: true,
                  stackTrailingOnLargeText: true,
                  onTap: () => _openDetail(context, v.id),
                  trailing: Text(
                    depositMoney(v.valueMinor, v.currency),
                    style: PulseTheme.amount(c.textPrimary, size: 15),
                  ),
                ),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.sm,
            Space.gutter,
            0,
          ),
          child: Text(
            'Values are estimates. Banks count days a little differently.',
            style: context.tt.bodySmall,
          ),
        ),
      ],
    );
  }
}

/// Add or edit a fixed deposit. Required: bank, amount, rate, start and
/// term. The rest sits under More details.
class AddDepositSheet extends ConsumerStatefulWidget {
  const AddDepositSheet({super.key, this.initial, this.onSaved});

  /// The deposit to edit. One with an empty id only prefills a new deposit
  /// (a suggestion read from the bank's mail, #555).
  final DepositView? initial;

  /// Called with the saved deposit before the sheet closes.
  final ValueChanged<ManualHolding>? onSaved;

  @override
  ConsumerState<AddDepositSheet> createState() => _AddDepositSheetState();
}

class _AddDepositSheetState extends ConsumerState<AddDepositSheet> {
  DepositMeta? get _old => widget.initial?.meta;

  late final _bank = TextEditingController(text: _old?.bank);
  late final _principal = TextEditingController(
    text: _old == null || _old!.principalMinor <= 0
        ? ''
        : _plain(_old!.principalMinor / 100),
  );
  late final _rate = TextEditingController(
    text: _old == null || _old!.rateBps <= 0 ? '' : _plain(_old!.rateBps / 100),
  );
  late final int? _oldMonths = _old == null
      ? null
      : wholeMonthsBetween(_old!.startOn, _old!.maturesOn);
  late bool _byDate = _old != null && _oldMonths == null;
  late final _months = TextEditingController(
    text: _old == null ? '12' : '${_oldMonths ?? ''}',
  );
  late CalDate _start = _old?.startOn ?? ref.read(depositServiceProvider).today;
  late CalDate? _maturity = _old?.maturesOn;
  late String _currency = widget.initial?.currency ?? 'AED';
  late Compounding _compounding = _old?.compounding ?? Compounding.quarterly;
  late DepositPayout _payout = _old?.payout ?? DepositPayout.cumulative;
  late bool _autoRenew = _old?.autoRenew ?? false;
  late String? _documentId = _old?.documentId;
  bool _busy = false;

  static String _plain(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  @override
  void dispose() {
    for (final c in [_bank, _principal, _rate, _months]) {
      c.dispose();
    }
    super.dispose();
  }

  int? get _principalMinor {
    final v = parseMinor(_principal.text);
    return v == null || v <= 0 ? null : v;
  }

  int? get _rateBps {
    final v = parseNumber(_rate.text);
    if (v == null || v <= 0 || v > 100) return null;
    return (v * 100).round();
  }

  CalDate? get _maturesOn {
    if (_byDate) {
      final m = _maturity;
      return m != null && m > _start ? m : null;
    }
    final n = int.tryParse(_months.text.trim());
    if (n == null || n <= 0 || n > 600) return null;
    return depositAddMonths(_start, n);
  }

  DepositMeta? get _meta {
    final p = _principalMinor, r = _rateBps, end = _maturesOn;
    if (p == null || r == null || end == null) return null;
    return DepositMeta(
      bank: _bank.text.trim(),
      principalMinor: p,
      rateBps: r,
      startOn: _start,
      maturesOn: end,
      compounding: _compounding,
      payout: _payout,
      autoRenew: _autoRenew,
      documentId: _documentId,
    );
  }

  bool get _valid => _bank.text.trim().isNotEmpty && _meta != null;

  Future<void> _save() async {
    final meta = _meta;
    if (meta == null || !_valid) return;
    setState(() => _busy = true);
    try {
      final svc = ref.read(depositServiceProvider);
      if (meta.maturesOn > svc.today) {
        final ok = await svc.reminders.requestPermission();
        if (!ok && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Notifications are off, so there will be no alert. The maturity still shows under Upcoming.',
              ),
            ),
          );
        }
      }
      final old = widget.initial;
      final saved = await svc.save(
        id: old == null || old.id.isEmpty ? null : old.id,
        meta: meta,
        currency: _currency,
        owner: old?.holding.owner ?? 'me',
        isPrivate: old?.holding.isPrivate ?? false,
      );
      widget.onSaved?.call(saved);
      invalidateDeposits(ref);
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

  Widget _dateButton({
    required Key key,
    required String label,
    required CalDate? value,
    required bool future,
    required ValueChanged<CalDate> onPicked,
  }) => PrimaryButton(
    key: key,
    label: value == null ? label : '$label: ${formatDate(value)}',
    icon: Icons.event_outlined,
    secondary: true,
    onPressed: () async {
      final d = await pickDate(context, initial: value, future: future);
      if (d != null) onPicked(d);
    },
  );

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final editing = widget.initial != null && widget.initial!.id.isNotEmpty;
    final meta = _meta;
    final docs = (ref.watch(documentsProvider).value ?? const [])
        .where((d) => d.category == DocCategory.fdCertificate)
        .toList();
    return SheetScaffold(
      title: editing ? 'Edit fixed deposit' : 'Add a fixed deposit',
      subtitle: 'Worked out on this phone. Values are estimates.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('fd_bank'),
            controller: _bank,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(hintText: 'Bank'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('fd_principal'),
            controller: _principal,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              hintText: 'Amount deposited ($_currency)',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const Key('fd_rate'),
            controller: _rate,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              hintText: 'Interest rate, % a year',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const FieldLabel('Started on'),
          _dateButton(
            key: const Key('fd_start'),
            label: 'Start date',
            value: _start,
            future: true,
            onPicked: (d) => setState(() => _start = d),
          ),
          const FieldLabel('Term'),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              Pill(
                'In months',
                selected: !_byDate,
                onTap: () => setState(() => _byDate = false),
              ),
              Pill(
                'Maturity date',
                selected: _byDate,
                onTap: () => setState(() => _byDate = true),
              ),
            ],
          ),
          const SizedBox(height: Space.sm),
          if (_byDate)
            _dateButton(
              key: const Key('fd_maturity'),
              label: 'Matures on',
              value: _maturity,
              future: true,
              onPicked: (d) => setState(() => _maturity = d),
            )
          else
            TextField(
              key: const Key('fd_months'),
              controller: _months,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(hintText: 'Months'),
              onChanged: (_) => setState(() {}),
            ),
          if (meta != null) ...[
            const SizedBox(height: Space.md),
            Text(
              meta.payout == DepositPayout.cumulative
                  ? 'About ${depositMoney(depositMaturityValueMinor(meta), _currency)} on ${formatDate(meta.maturesOn)}'
                  : 'About ${depositMoney(interestEarnedMinor(meta, meta.startOn, meta.maturesOn), _currency)} interest paid out by ${formatDate(meta.maturesOn)}',
              key: const Key('fd_preview'),
              style: context.tt.bodyMedium!.copyWith(color: c.textSecondary),
            ),
          ],
          const SizedBox(height: Space.lg),
          DisclosureSection(
            title: 'More details',
            summary:
                '$_currency · ${compoundingLabel(_compounding)} · ${payoutLabel(_payout)}',
            children: [
              const FieldLabel('Currency'),
              Wrap(
                spacing: Space.sm,
                children: [
                  for (final cur in _depositCurrencies)
                    Pill(
                      cur,
                      selected: _currency == cur,
                      onTap: () => setState(() => _currency = cur),
                    ),
                ],
              ),
              const FieldLabel('Interest added'),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  for (final k in Compounding.values)
                    Pill(
                      compoundingLabel(k),
                      selected: _compounding == k,
                      onTap: () => setState(() => _compounding = k),
                    ),
                ],
              ),
              const FieldLabel('Interest'),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  for (final k in DepositPayout.values)
                    Pill(
                      payoutLabel(k),
                      selected: _payout == k,
                      onTap: () => setState(() => _payout = k),
                    ),
                ],
              ),
              const SizedBox(height: Space.md),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Renews by itself', style: context.tt.titleSmall),
                        Text(
                          'The bank rolls it over at maturity',
                          style: context.tt.bodySmall!.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch.adaptive(
                    key: const Key('fd_auto_renew'),
                    value: _autoRenew,
                    onChanged: (v) => setState(() => _autoRenew = v),
                  ),
                ],
              ),
              if (docs.isNotEmpty) ...[
                const FieldLabel('FD certificate'),
                Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.sm,
                  children: [
                    Pill(
                      'None',
                      selected: _documentId == null,
                      onTap: () => setState(() => _documentId = null),
                    ),
                    for (final d in docs)
                      Pill(
                        d.title,
                        icon: Icons.savings_outlined,
                        selected: _documentId == d.id,
                        onTap: () => setState(() => _documentId = d.id),
                      ),
                  ],
                ),
              ],
            ],
          ),
          const SizedBox(height: Space.xl),
          PrimaryButton(
            key: const Key('fd_save'),
            label: editing ? 'Save changes' : 'Save deposit',
            loading: _busy,
            onPressed: _valid ? _save : null,
          ),
        ],
      ),
    );
  }
}

/// One deposit: value today, maturity, interest, and "Renewed or paid
/// out?" once it has matured.
class DepositDetailScreen extends ConsumerWidget {
  const DepositDetailScreen({super.key, required this.depositId});
  final String depositId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final all = ref.watch(depositsProvider);
    final v = all.value?.where((x) => x.id == depositId).firstOrNull;
    final docs = ref.watch(documentsProvider).value ?? const [];
    Widget amount(String s) =>
        Text(s, style: PulseTheme.amount(c.textPrimary, size: 15));
    return Scaffold(
      appBar: AppBar(
        title: Text(v?.title ?? ''),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        actions: [
          if (v != null)
            IconButton(
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _openSheet(context, initial: v),
            ),
        ],
      ),
      body: v == null
          ? (all.isLoading
                ? const SkeletonList(rows: 3)
                : const EmptyState(
                    icon: Icons.savings_outlined,
                    title: 'Deposit not found',
                    message: 'It may have been deleted.',
                  ))
          : ListView(
              padding: const EdgeInsets.only(bottom: 60),
              children: [
                if (v.matured) _MaturedCard(v),
                const SectionHeader('Value'),
                RowGroup(
                  children: [
                    ListRow(
                      dense: true,
                      title: v.matured ? 'Value at maturity' : 'Value today',
                      stackTrailingOnLargeText: true,
                      trailing: amount(depositMoney(v.valueMinor, v.currency)),
                    ),
                    if (!v.matured)
                      ListRow(
                        dense: true,
                        title: 'At maturity',
                        stackTrailingOnLargeText: true,
                        trailing: amount(
                          depositMoney(v.maturityMinor, v.currency),
                        ),
                      ),
                    ListRow(
                      dense: true,
                      title: v.meta.payout == DepositPayout.periodic
                          ? 'Interest paid out so far'
                          : 'Interest so far',
                      stackTrailingOnLargeText: true,
                      trailing: amount(
                        depositMoney(v.interestSoFarMinor, v.currency),
                      ),
                    ),
                    if (v.currency == 'INR')
                      ListRow(
                        dense: true,
                        title: 'Interest earned this financial year',
                        subtitle: indiaFyLabel(indiaFyStartYear(v.today)),
                        stackTrailingOnLargeText: true,
                        trailing: amount(
                          depositMoney(v.interestThisFyMinor, v.currency),
                        ),
                      ),
                  ],
                ),
                const SectionHeader('Details'),
                RowGroup(
                  children: [
                    ListRow(
                      dense: true,
                      title: v.matured ? 'Matured' : 'Matures',
                      subtitle: v.matured
                          ? null
                          : v.daysToMaturity == 1
                          ? 'In 1 day'
                          : 'In ${v.daysToMaturity} days',
                      subtitleColor: statusColor(
                        context,
                        dueStatus(v.meta.maturesOn, v.today, soonDays: 7),
                      ),
                      trailing: amount(formatDate(v.meta.maturesOn)),
                    ),
                    ListRow(
                      dense: true,
                      title: 'Deposited',
                      subtitle: 'On ${formatDate(v.meta.startOn)}',
                      stackTrailingOnLargeText: true,
                      trailing: amount(
                        depositMoney(v.meta.principalMinor, v.currency),
                      ),
                    ),
                    ListRow(
                      dense: true,
                      title: 'Rate',
                      trailing: amount('${rateText(v.meta.rateBps)} a year'),
                    ),
                    ListRow(
                      dense: true,
                      title: 'Interest added',
                      trailing: amount(compoundingLabel(v.meta.compounding)),
                    ),
                    ListRow(
                      dense: true,
                      title: 'Interest',
                      trailing: amount(payoutLabel(v.meta.payout)),
                    ),
                    if (v.meta.autoRenew)
                      ListRow(
                        dense: true,
                        title: 'Renews by itself',
                        trailing: amount('Yes'),
                      ),
                    if (docs.where((d) => d.id == v.meta.documentId).firstOrNull
                        case final d?)
                      ListRow(
                        dense: true,
                        title: 'FD certificate',
                        subtitle: d.title,
                        leading: IconWell(
                          Icons.savings_outlined,
                          color: c.calm,
                        ),
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.gutter,
                    Space.sm,
                    Space.gutter,
                    0,
                  ),
                  child: Text(
                    'Values are estimates. Banks count days a little differently, and tax is not taken off.',
                    style: context.tt.bodySmall,
                  ),
                ),
                const SizedBox(height: Space.xl),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                  child: PrimaryButton(
                    key: const Key('fd_delete'),
                    label: 'Delete deposit',
                    destructive: true,
                    secondary: true,
                    onPressed: () async {
                      final gone = await confirmDeleteDeposit(context, ref, v);
                      if (gone && context.mounted) {
                        Navigator.of(context).maybePop();
                      }
                    },
                  ),
                ),
              ],
            ),
    );
  }
}

class _MaturedCard extends ConsumerWidget {
  const _MaturedCard(this.v);
  final DepositView v;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.md,
        Space.gutter,
        0,
      ),
      child: Container(
        padding: const EdgeInsets.all(Space.lg),
        decoration: BoxDecoration(
          color: c.surfaceElevated,
          borderRadius: BorderRadius.circular(Radii.md),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Renewed or paid out?', style: context.tt.titleMedium),
            const SizedBox(height: Space.xs),
            Text(
              'This deposit matured on ${formatDate(v.meta.maturesOn)}. Tell Pulse what happened so your net worth stays right.',
              style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: Space.md),
            PrimaryButton(
              key: const Key('fd_renewed'),
              label: 'Renewed',
              icon: Icons.autorenew_rounded,
              onPressed: () async {
                final saved = await ref.read(depositServiceProvider).renew(v);
                invalidateDeposits(ref);
                final until = saved.deposit?.maturesOn;
                if (context.mounted && until != null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Renewed at the same rate until ${formatDate(until)}. Edit it if the bank changed the rate.',
                      ),
                    ),
                  );
                }
              },
            ),
            const SizedBox(height: Space.sm),
            PrimaryButton(
              key: const Key('fd_paid_out'),
              label: 'Paid out',
              icon: Icons.account_balance_wallet_outlined,
              secondary: true,
              onPressed: () async {
                final gone = await confirmDeleteDeposit(
                  context,
                  ref,
                  v,
                  paidOut: true,
                );
                if (gone && context.mounted) {
                  Navigator.of(context).maybePop();
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}
