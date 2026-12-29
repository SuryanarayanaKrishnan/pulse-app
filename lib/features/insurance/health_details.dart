import 'package:material_ui/material_ui.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/health_cover.dart';
import '../../data/insurance_models.dart';
import '../../data/insurance_service.dart';
import '../wealth/wealth_widgets.dart';

String _num(double? v) {
  if (v == null) return '';
  return v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';
}

String _amount(int? minor) {
  if (minor == null) return '';
  final v = minor / 100;
  return v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}

/// The typed state of the health "Cover details" fields while a policy is
/// being added or edited. The policy sheet owns one and disposes it.
class HealthCoverForm {
  HealthCoverForm(HealthCover c)
    : tier = TextEditingController(text: c.tier),
      network = TextEditingController(text: c.network),
      limit = TextEditingController(text: _amount(c.annualLimitMinor)),
      copay = TextEditingController(text: _num(c.copayPercent)),
      deductible = TextEditingController(text: _amount(c.deductibleMinor)),
      roomRent = TextEditingController(text: c.roomRent),
      waiting = TextEditingController(text: c.waitingPeriods),
      bonus = TextEditingController(text: _num(c.noClaimBonusPercent)),
      coverFor = c.coverFor,
      layer = c.layer,
      basePolicyId = c.basePolicyId;

  final TextEditingController tier,
      network,
      limit,
      copay,
      deductible,
      roomRent,
      waiting,
      bonus;
  HealthCoverFor? coverFor;
  HealthLayer layer;
  String? basePolicyId;

  static double? _percent(String s) {
    final v = parseNumber(s);
    if (v == null) return null;
    return v.clamp(0, 100).toDouble();
  }

  /// A plain error for an optional money field, or null when it is empty
  /// or holds an amount. A too big or negative amount used to vanish on
  /// save with no word why.
  static String? moneyError(TextEditingController c) {
    final t = c.text.trim();
    if (t.isEmpty) return null;
    if (parseMinor(t) != null) return null;
    return moneyTooBigError(t) ?? 'Enter an amount of zero or more';
  }

  /// A plain error for an optional percent field: empty, or 0 to 100.
  static String? percentError(TextEditingController c) {
    final t = c.text.trim();
    if (t.isEmpty) return null;
    final v = parseNumber(t);
    if (v == null || v > 100) return 'Enter a percent from 0 to 100';
    return null;
  }

  /// True when every amount and percent typed can be saved as typed.
  bool get amountsOk =>
      moneyError(limit) == null &&
      moneyError(deductible) == null &&
      percentError(copay) == null &&
      percentError(bonus) == null;

  HealthCover toCover() => HealthCover(
    tier: tier.text.trim(),
    network: network.text.trim(),
    annualLimitMinor: parseMinor(limit.text),
    copayPercent: _percent(copay.text),
    deductibleMinor: parseMinor(deductible.text),
    roomRent: roomRent.text.trim(),
    waitingPeriods: waiting.text.trim(),
    noClaimBonusPercent: _percent(bonus.text),
    coverFor: coverFor,
    layer: layer,
    basePolicyId: layer.isTopUp ? basePolicyId : null,
  );

  void dispose() {
    for (final c in [
      tier,
      network,
      limit,
      copay,
      deductible,
      roomRent,
      waiting,
      bonus,
    ]) {
      c.dispose();
    }
  }
}

/// The health "Cover details" fields. All optional. [bases] are the other
/// health policies a top-up can sit on.
class HealthCoverFields extends StatefulWidget {
  const HealthCoverFields({
    super.key,
    required this.form,
    required this.currency,
    this.bases = const [],
    this.onChanged,
  });
  final HealthCoverForm form;
  final String currency;
  final List<InsurancePolicy> bases;

  /// Called after any field's text changes, so the sheet can turn Save off
  /// while an amount cannot be saved.
  final VoidCallback? onChanged;

  @override
  State<HealthCoverFields> createState() => _HealthCoverFieldsState();
}

class _HealthCoverFieldsState extends State<HealthCoverFields> {
  HealthCoverForm get f => widget.form;

  Widget _field(
    String key,
    TextEditingController c,
    String hint, {
    bool money = false,
    bool percent = false,
    bool multiline = false,
    String? helper,
  }) => Padding(
    padding: const EdgeInsets.only(top: Space.md),
    child: TextField(
      key: Key(key),
      controller: c,
      minLines: 1,
      maxLines: multiline ? 4 : 1,
      keyboardType: money || percent
          ? const TextInputType.numberWithOptions(decimal: true)
          : (multiline ? TextInputType.multiline : TextInputType.text),
      textCapitalization: money || percent
          ? TextCapitalization.none
          : TextCapitalization.sentences,
      decoration: InputDecoration(
        hintText: hint,
        helperText: helper,
        helperMaxLines: 2,
        errorText: money
            ? HealthCoverForm.moneyError(c)
            : percent
            ? HealthCoverForm.percentError(c)
            : null,
        errorMaxLines: 2,
        prefixText: money ? '${widget.currency} ' : null,
        suffixText: percent ? '%' : null,
      ),
      onChanged: money || percent
          ? (_) {
              setState(() {});
              widget.onChanged?.call();
            }
          : null,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final bases = widget.bases;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _field('health-tier', f.tier, 'Plan tier, like Gold (optional)'),
        _field('health-network', f.network, 'Network, like GN+ (optional)'),
        _field(
          'health-limit',
          f.limit,
          'Annual limit (optional)',
          money: true,
          helper: 'The most it pays in one policy year.',
        ),
        _field('health-copay', f.copay, 'Co-pay (optional)', percent: true),
        _field(
          'health-deductible',
          f.deductible,
          'Deductible (optional)',
          money: true,
        ),
        _field(
          'health-room',
          f.roomRent,
          'Room rent limit, like single room (optional)',
        ),
        _field(
          'health-waiting',
          f.waiting,
          'Waiting periods (optional)',
          multiline: true,
        ),
        _field(
          'health-bonus',
          f.bonus,
          'No-claim bonus (optional)',
          percent: true,
        ),
        const FieldLabel('Covers'),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            for (final k in HealthCoverFor.values)
              Pill(
                k.label,
                key: Key('health-for-${k.wire}'),
                selected: f.coverFor == k,
                onTap: () =>
                    setState(() => f.coverFor = f.coverFor == k ? null : k),
              ),
          ],
        ),
        const FieldLabel('Kind of cover'),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            for (final l in HealthLayer.values)
              Pill(
                l.label,
                key: Key('health-layer-${l.wire}'),
                selected: f.layer == l,
                onTap: () => setState(() => f.layer = l),
              ),
          ],
        ),
        if (f.layer.isTopUp) ...[
          const FieldLabel('Sits on'),
          if (bases.isEmpty)
            Text(
              'Add the base health policy too, then link it here.',
              style: context.tt.bodySmall,
            )
          else
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final b in bases)
                  Pill(
                    policyTitle(b),
                    key: Key('health-base-${b.id}'),
                    selected: f.basePolicyId == b.id,
                    onTap: () => setState(
                      () =>
                          f.basePolicyId = f.basePolicyId == b.id ? null : b.id,
                    ),
                  ),
              ],
            ),
        ],
      ],
    );
  }
}

/// The "Top-up on Daman, Enhanced" line, or null when [p] is not a linked
/// top-up or its base is not in [all].
String? topUpLine(InsurancePolicy p, List<InsurancePolicy> all) {
  if (p.kind != PolicyKind.health) return null;
  final cover = HealthCover.of(p);
  if (!cover.layer.isTopUp) return null;
  final base = all.where((x) => x.id == cover.basePolicyId).firstOrNull;
  if (base == null) return '${cover.layer.label}, not linked to a base policy';
  return '${cover.layer.label} on ${policyTitle(base)}';
}

/// The health cover rows on a policy's details, empty when none are set.
List<Widget> healthCoverRows(BuildContext context, InsurancePolicy p) {
  if (p.kind != PolicyKind.health) return const [];
  final h = HealthCover.of(p);
  if (h.isEmpty) return const [];
  final c = context.pc;
  Widget row(String title, String value, {Key? key}) => ListRow(
    dense: true,
    title: title,
    stackTrailingOnLargeText: true,
    trailing: Text(
      value,
      key: key,
      style: PulseTheme.amount(c.textPrimary, size: 15),
    ),
  );
  Widget text(String title, String value) => ListRow(
    dense: true,
    title: title,
    subtitle: value,
    subtitleMaxLines: null,
  );
  return [
    if (h.tier.isNotEmpty) row('Plan tier', h.tier),
    if (h.network.isNotEmpty) row('Network', h.network),
    if (h.annualLimitMinor != null)
      row(
        'Annual limit',
        policyMoney(p.currency, h.annualLimitMinor!),
        key: const Key('health-limit-row'),
      ),
    if (h.copayPercent != null) row('Co-pay', percentText(h.copayPercent!)),
    if (h.deductibleMinor != null)
      row('Deductible', policyMoney(p.currency, h.deductibleMinor!)),
    if (h.roomRent.isNotEmpty) text('Room rent limit', h.roomRent),
    if (h.waitingPeriods.isNotEmpty) text('Waiting periods', h.waitingPeriods),
    if (h.noClaimBonusPercent != null)
      row('No-claim bonus', percentText(h.noClaimBonusPercent!)),
    if (h.coverFor != null) row('Covers', h.coverFor!.label),
    if (h.layer.isTopUp) row('Kind of cover', h.layer.label),
  ];
}
