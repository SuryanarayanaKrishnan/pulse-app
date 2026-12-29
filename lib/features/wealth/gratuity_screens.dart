/// The UAE end-of-service gratuity on the Wealth tab (#548): an opt-in card
/// that invites the user to estimate it, then shows the estimate with the
/// formula in one line, and the sheet to add, edit or remove it.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/holdings/gratuity.dart';
import '../../core/engine/holdings/holding_meta.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import 'gratuity_providers.dart';
import 'wealth_widgets.dart';

String _aed(int minor) => Money.aed(minor / 100, decimals: false);

/// The one line under the estimate that says how it was worked out.
String gratuityExplanation(GratuityEstimate e) {
  if (e.fromScheme) {
    return 'The balance of your employer savings scheme, as you entered it.';
  }
  if (e.beforeFirstYear) {
    return 'Nothing is owed before one full year of service. '
        'After that it is 21 days of basic pay a year.';
  }
  final years = fmtNum(e.years, maxDecimals: 1);
  final base =
      '21 days of basic pay for each of the first 5 years, 30 days for each '
      'year after. $years years counted.';
  return e.capped ? '$base Capped at 2 years of basic pay.' : base;
}

/// Opens the add or edit sheet.
Future<void> showGratuitySheet(
  BuildContext context, {
  ManualHolding? existing,
}) => showPulseSheet<void>(
  context,
  builder: (_) => GratuitySheet(existing: existing),
);

/// The gratuity on the Wealth tab. Off until the user adds it: an invite to
/// "Estimate my gratuity", then the estimate, labelled as one.
class GratuityCard extends ConsumerWidget {
  const GratuityCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final holding = ref.watch(gratuityHoldingProvider);
    return holding.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (h) => h == null ? const _Invite() : _Estimate(holding: h),
    );
  }
}

class _Invite extends StatelessWidget {
  const _Invite();

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return SurfaceCard(
      key: const Key('gratuity_invite'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const IconWell(Icons.work_history_outlined),
              const SizedBox(width: Space.md),
              Expanded(
                child: Text(
                  'End of service gratuity',
                  style: context.tt.titleSmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.sm),
          Text(
            'If you work in the UAE private sector, what your employer would '
            'owe you if you left today. It is not counted until you add it.',
            style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: Space.md),
          PrimaryButton(
            key: const Key('gratuity_start'),
            label: 'Estimate my gratuity',
            secondary: true,
            onPressed: () => showGratuitySheet(context),
          ),
        ],
      ),
    );
  }
}

class _Estimate extends ConsumerWidget {
  const _Estimate({required this.holding});
  final ManualHolding holding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final meta = holding.retirement;
    final today = ref.watch(gratuityTodayProvider);
    final est = meta == null ? null : gratuityEstimate(meta, today);
    final value = est?.valueMinor ?? holding.valueMinor ?? 0;
    return SurfaceCard(
      key: const Key('gratuity_card'),
      onTap: () => showGratuitySheet(context, existing: holding),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const IconWell(Icons.work_history_outlined),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Gratuity (estimate)', style: context.tt.titleSmall),
                if (meta != null && meta.provider.isNotEmpty)
                  Text(
                    meta.provider,
                    style: context.tt.bodySmall!.copyWith(
                      color: c.textTertiary,
                    ),
                  ),
                const SizedBox(height: Space.xs),
                Text(
                  _aed(value),
                  key: const Key('gratuity_value'),
                  style: context.tt.titleLarge,
                ),
                const SizedBox(height: Space.xs),
                if (est != null)
                  Text(
                    gratuityExplanation(est),
                    style: context.tt.bodySmall!.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: c.textTertiary),
        ],
      ),
    );
  }
}

/// Add or edit the gratuity: joining date and basic monthly salary, or an
/// employer scheme's balance. The estimate updates as the fields change.
class GratuitySheet extends ConsumerStatefulWidget {
  const GratuitySheet({super.key, this.existing});
  final ManualHolding? existing;

  @override
  ConsumerState<GratuitySheet> createState() => _GratuitySheetState();
}

class _GratuitySheetState extends ConsumerState<GratuitySheet> {
  late final GratuityInput? _initial = widget.existing == null
      ? null
      : GratuityInput.of(widget.existing!);
  late CalDate? _joined = _initial?.joinedOn;
  late bool _scheme = _initial?.schemeBalanceMinor != null;
  late final _basic = TextEditingController(
    text: _minorText(_initial?.basicMonthlyMinor),
  );
  late final _balance = TextEditingController(
    text: _minorText(_initial?.schemeBalanceMinor),
  );
  late final _employer = TextEditingController(text: _initial?.employer);
  late final _unpaid = TextEditingController(
    text: _initial?.unpaidLeaveDays?.toString() ?? '',
  );
  int? _prefilled;
  bool _busy = false;

  static String _minorText(int? minor) =>
      minor == null ? '' : fmtNum(minor / 100, maxDecimals: 2);

  @override
  void initState() {
    super.initState();
    if (widget.existing != null) return;
    ref.read(gratuitySalaryHintProvider.future).then((hint) {
      if (!mounted || hint == null || _basic.text.isNotEmpty) return;
      setState(() {
        _prefilled = hint;
        _basic.text = _minorText(hint);
      });
    }, onError: (_) {});
  }

  @override
  void dispose() {
    for (final c in [_basic, _balance, _employer, _unpaid]) {
      c.dispose();
    }
    super.dispose();
  }

  GratuityInput? get _input {
    final joined = _joined;
    if (joined == null) return null;
    final input = GratuityInput(
      joinedOn: joined,
      basicMonthlyMinor: _scheme ? null : parseMinor(_basic.text),
      schemeBalanceMinor: _scheme ? parseMinor(_balance.text) : null,
      unpaidLeaveDays: int.tryParse(_unpaid.text.trim()),
      employer: _employer.text,
    );
    return input.valid ? input : null;
  }

  Future<void> _save() async {
    final input = _input;
    if (input == null) return;
    setState(() => _busy = true);
    try {
      await saveGratuity(ref, input, existing: widget.existing);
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

  Future<void> _delete() async {
    final h = widget.existing;
    if (h == null) return;
    final ok = await confirmAction(
      context,
      title: 'Remove your gratuity?',
      message:
          'It stops counting towards your net worth. You can add it '
          'again any time.',
      confirm: 'Remove',
      confirmKey: const Key('gratuity_confirm_remove'),
    );
    if (ok != true) return;
    await deleteGratuity(ref, h);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final today = ref.watch(gratuityTodayProvider);
    final input = _input;
    final preview = input == null
        ? null
        : gratuityEstimate(gratuityHolding(input, today).retirement!, today);
    final editing = widget.existing != null;
    final muted = context.tt.bodySmall!.copyWith(color: c.textSecondary);
    return SheetScaffold(
      title: editing ? 'Edit gratuity' : 'Estimate my gratuity',
      subtitle:
          'UAE private sector, under the labour law. Worked out on '
          'this phone.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const FieldLabel('When you joined this employer'),
          PrimaryButton(
            key: const Key('gratuity_joined'),
            label: _joined == null ? 'Joining date' : formatDate(_joined!),
            icon: Icons.event_outlined,
            secondary: true,
            onPressed: () async {
              final d = await pickDate(context, initial: _joined);
              if (d != null) setState(() => _joined = d);
            },
          ),
          const SizedBox(height: Space.md),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Employer savings scheme',
                      style: context.tt.titleSmall,
                    ),
                    Text(
                      'DIFC DEWS or a company scheme holds it instead',
                      style: muted,
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                key: const Key('gratuity_scheme'),
                value: _scheme,
                onChanged: (v) => setState(() => _scheme = v),
              ),
            ],
          ),
          const SizedBox(height: Space.md),
          if (_scheme) ...[
            TextField(
              key: const Key('gratuity_balance'),
              controller: _balance,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                hintText: 'Scheme balance today',
                prefixIcon: CurrencyPrefix('AED'),
                prefixIconConstraints: kCurrencyPrefixConstraints,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ] else ...[
            TextField(
              key: const Key('gratuity_basic'),
              controller: _basic,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                hintText: 'Basic salary a month',
                prefixIcon: CurrencyPrefix('AED'),
                prefixIconConstraints: kCurrencyPrefixConstraints,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: Space.sm),
            Text(
              _prefilled != null
                  ? 'Filled in from your latest salary of '
                        '${_aed(_prefilled!)}. Basic pay is often less than '
                        'your total pay, so check it on your contract or '
                        'payslip.'
                  : 'Basic pay only, from your contract or payslip. It is '
                        'often less than your total pay.',
              key: const Key('gratuity_basic_note'),
              style: muted,
            ),
          ],
          const SizedBox(height: Space.lg),
          SurfaceCard(
            color: c.surfaceElevated,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Estimate today', style: muted),
                Text(
                  preview == null
                      ? 'Not enough details yet'
                      : _aed(preview.valueMinor),
                  key: const Key('gratuity_preview'),
                  style: context.tt.titleLarge,
                ),
                if (preview != null)
                  Text(gratuityExplanation(preview), style: muted),
              ],
            ),
          ),
          const SizedBox(height: Space.md),
          DisclosureSection(
            title: 'More details',
            summary: 'Employer, unpaid leave',
            children: [
              const SizedBox(height: Space.sm),
              TextField(
                key: const Key('gratuity_employer'),
                controller: _employer,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  hintText: 'Employer (optional)',
                ),
              ),
              const SizedBox(height: Space.md),
              TextField(
                key: const Key('gratuity_unpaid'),
                controller: _unpaid,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  hintText: 'Days of unpaid leave (optional)',
                  suffixText: 'days',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: Space.sm),
              Text('Unpaid leave does not count as service.', style: muted),
            ],
          ),
          const SizedBox(height: Space.xl),
          PrimaryButton(
            key: const Key('gratuity_save'),
            label: editing ? 'Save changes' : 'Add gratuity',
            loading: _busy,
            onPressed: input == null ? null : _save,
          ),
          if (editing) ...[
            const SizedBox(height: Space.sm),
            PrimaryButton(
              key: const Key('gratuity_remove'),
              label: 'Remove gratuity',
              secondary: true,
              destructive: true,
              onPressed: _delete,
            ),
          ],
        ],
      ),
    );
  }
}
