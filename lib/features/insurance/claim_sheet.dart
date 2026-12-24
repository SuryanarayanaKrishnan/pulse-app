import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/health_claims.dart';
import '../../data/insurance_models.dart';
import '../../data/insurance_service.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../wealth/wealth_widgets.dart';
import 'claims_providers.dart';
import 'insurance_providers.dart';
import 'policy_sheet.dart' show amountText;

/// Opens the add or edit claim sheet for [policy].
Future<void> openClaimSheet(
  BuildContext context,
  InsurancePolicy policy, {
  InsuranceClaim? claim,
}) => showPulseSheet<void>(
  context,
  full: true,
  builder: (_) => ClaimSheet(policy: policy, initial: claim),
);

/// The colour a claim's status is shown in.
Color claimStatusColor(BuildContext context, ClaimStatus s) {
  final c = context.pc;
  return switch (s) {
    ClaimStatus.submitted => c.textSecondary,
    ClaimStatus.infoRequested => c.warning,
    ClaimStatus.approved => c.accent,
    ClaimStatus.paid => c.positive,
    ClaimStatus.rejected => c.negative,
  };
}

/// A small tinted label with a claim's status.
class ClaimStatusChip extends StatelessWidget {
  const ClaimStatusChip(this.status, {super.key});
  final ClaimStatus status;

  @override
  Widget build(BuildContext context) {
    final color = claimStatusColor(context, status);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.sm,
        vertical: Space.xs,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Text(
        status.label,
        style: context.tt.labelMedium!.copyWith(color: color),
      ),
    );
  }
}

/// Asks before a claim is deleted.
Future<bool?> confirmClaimDelete(
  BuildContext context,
  InsuranceClaim c,
) => confirmAction(
  context,
  title: 'Delete this claim?',
  message:
      'The ${policyMoney(c.currency, c.amountClaimedMinor)} claim from ${formatDate(c.claimedOn)} is removed. Its linked payment stays on your ledger.',
  confirm: 'Delete',
  confirmKey: const Key('claim-delete-confirm'),
);

/// Add or edit one claim. Only the amount claimed and the date are needed;
/// once approved or paid, the approved and paid back amounts show, with
/// payments on your ledger that look like the payback. Pulse links one only
/// when you tap Link.
class ClaimSheet extends ConsumerStatefulWidget {
  const ClaimSheet({super.key, required this.policy, this.initial});
  final InsurancePolicy policy;
  final InsuranceClaim? initial;

  @override
  ConsumerState<ClaimSheet> createState() => _ClaimSheetState();
}

class _ClaimSheetState extends ConsumerState<ClaimSheet> {
  InsuranceClaim? get _old => widget.initial;
  String get _cur => widget.policy.currency;

  late final _claimed = TextEditingController(
    text: amountText(_old?.amountClaimedMinor),
  );
  late final _approved = TextEditingController(
    text: amountText(_old?.amountApprovedMinor),
  );
  late final _paid = TextEditingController(
    text: amountText(_old?.amountPaidMinor),
  );
  late final _notes = TextEditingController(text: _old?.notes);
  late String _member = _old?.member ?? '';
  late CalDate _date =
      _old?.claimedOn ?? ref.read(insuranceServiceProvider).today;
  late ClaimStatus _status = _old?.status ?? ClaimStatus.submitted;
  late String? _paidTxId = _old?.paidTxId;
  late bool _more = (_old?.notes ?? '').isNotEmpty;
  bool _busy = false;

  /// Why the amount claimed can't be saved, or null. Shown only once
  /// something is typed, so an empty new form shows no error.
  String? get _claimedError {
    final t = _claimed.text.trim();
    if (t.isEmpty) return null;
    final v = parseMinor(t);
    if (v == null) return moneyTooBigError(t) ?? 'Enter an amount, like 1,500';
    return v > 0 ? null : 'Enter an amount above zero';
  }

  /// Approved can't be more than claimed (#614).
  String? get _approvedError {
    if (!_showApproved) return null;
    final t = _approved.text.trim();
    if (t.isEmpty) return null;
    final v = parseMinor(t);
    if (v == null) {
      return moneyTooBigError(t) ?? 'Enter an amount of zero or more';
    }
    final claimed = parseMinor(_claimed.text);
    if (claimed != null && v > claimed) {
      return 'This is more than the amount claimed';
    }
    return null;
  }

  /// Paid back can't be more than approved, or than claimed when nothing
  /// approved is entered (#614).
  String? get _paidError {
    if (_status != ClaimStatus.paid) return null;
    final t = _paid.text.trim();
    if (t.isEmpty) return null;
    final v = parseMinor(t);
    if (v == null) {
      return moneyTooBigError(t) ?? 'Enter an amount of zero or more';
    }
    final approved = _approved.text.trim().isEmpty
        ? null
        : parseMinor(_approved.text);
    if (approved != null && v > approved) {
      return 'This is more than the amount approved';
    }
    final claimed = parseMinor(_claimed.text);
    if (approved == null && claimed != null && v > claimed) {
      return 'This is more than the amount claimed';
    }
    return null;
  }

  bool get _valid =>
      (parseMinor(_claimed.text) ?? 0) > 0 &&
      _approvedError == null &&
      _paidError == null;
  bool get _showApproved =>
      _status == ClaimStatus.approved || _status == ClaimStatus.paid;

  @override
  void dispose() {
    for (final c in [_claimed, _approved, _paid, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  /// The claim as the form stands.
  InsuranceClaim _current() => InsuranceClaim(
    id: _old?.id ?? '',
    policyId: widget.policy.id,
    member: _member,
    claimedOn: _date,
    currency: _cur,
    amountClaimedMinor: parseMinor(_claimed.text) ?? 0,
    amountApprovedMinor: _showApproved ? parseMinor(_approved.text) : null,
    amountPaidMinor: _status == ClaimStatus.paid
        ? parseMinor(_paid.text)
        : null,
    status: _status,
    paidTxId: _status == ClaimStatus.paid ? _paidTxId : null,
    notes: _notes.text.trim(),
  );

  Future<void> _save() async {
    if (!_valid) return;
    setState(() => _busy = true);
    try {
      await ref.read(insuranceServiceProvider).saveClaim(_current());
      invalidateClaims(ref);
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
    final old = _old;
    if (old == null) return;
    final ok = await confirmClaimDelete(context, old);
    if (ok != true) return;
    await ref.read(insuranceServiceProvider).deleteClaim(old.id);
    invalidateClaims(ref);
    if (mounted) Navigator.of(context).pop();
  }

  void _link(Transaction t) {
    setState(() {
      _paidTxId = t.id;
      _status = ClaimStatus.paid;
      if (parseMinor(_paid.text) == null) {
        _paid.text = amountText((t.amount * 100).round());
      }
      if (parseMinor(_approved.text) == null) {
        _approved.text = amountText(parseMinor(_claimed.text));
      }
    });
  }

  Widget _amountField(
    String key,
    TextEditingController c,
    String hint, {
    String? helper,
    String? error,
  }) => TextField(
    key: Key(key),
    controller: c,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(
      hintText: hint,
      helperText: helper,
      helperMaxLines: 2,
      errorText: error,
      errorMaxLines: 2,
      prefixText: '$_cur ',
    ),
    onChanged: (_) => setState(() {}),
  );

  @override
  Widget build(BuildContext context) {
    final editing = _old != null;
    final c = context.pc;
    final members = widget.policy.members;
    return SheetScaffold(
      title: editing ? 'Edit claim' : 'Add a claim',
      subtitle: policyTitle(widget.policy),
      footer: PrimaryButton(
        key: const Key('claim-save'),
        label: editing ? 'Save changes' : 'Save claim',
        loading: _busy,
        onPressed: _valid ? _save : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _amountField(
            'claim-amount',
            _claimed,
            'Amount claimed',
            error: _claimedError,
          ),
          const FieldLabel('Date of the claim'),
          PrimaryButton(
            key: const Key('claim-date'),
            label: formatDate(_date),
            icon: Icons.event_outlined,
            secondary: true,
            onPressed: () async {
              final d = await pickDate(context, initial: _date);
              if (d != null) setState(() => _date = d);
            },
          ),
          if (members.isNotEmpty) ...[
            const FieldLabel('Who it was for'),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final m in members)
                  Pill(
                    m,
                    selected: _member == m,
                    onTap: () =>
                        setState(() => _member = _member == m ? '' : m),
                  ),
              ],
            ),
          ],
          const FieldLabel('Where it stands'),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final s in ClaimStatus.values)
                Pill(
                  s.label,
                  key: Key('claim-status-${s.wire}'),
                  selected: _status == s,
                  onTap: () => setState(() => _status = s),
                ),
            ],
          ),
          if (_showApproved) ...[
            const SizedBox(height: Space.lg),
            _amountField(
              'claim-approved',
              _approved,
              'Amount approved (optional)',
              helper:
                  'What the insurer agreed to pay. Counts toward the limit.',
              error: _approvedError,
            ),
          ],
          if (_status == ClaimStatus.paid) ...[
            const SizedBox(height: Space.md),
            _amountField(
              'claim-paid',
              _paid,
              'Paid back to you (optional)',
              error: _paidError,
            ),
          ],
          if (_showApproved) ..._payback(context),
          const SizedBox(height: Space.md),
          Semantics(
            button: true,
            expanded: _more,
            child: Pressable(
              key: const Key('claim-more'),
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
          if (_more) ...[
            const SizedBox(height: Space.sm),
            TextField(
              key: const Key('claim-notes'),
              controller: _notes,
              minLines: 1,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Notes, like the claim reference (optional)',
              ),
            ),
          ],
          if (editing) ...[
            const SizedBox(height: Space.xl),
            PrimaryButton(
              key: const Key('claim-delete'),
              label: 'Delete claim',
              destructive: true,
              secondary: true,
              onPressed: _delete,
            ),
          ],
        ],
      ),
    );
  }

  /// The linked payback, or ledger credits that look like it.
  List<Widget> _payback(BuildContext context) {
    final c = context.pc;
    final ledger = ref.watch(transactionsProvider).value ?? const [];
    final claims = ref.watch(allClaimsProvider).value ?? const [];
    final linkedElsewhere = {
      for (final x in claims)
        if (x.id != _old?.id && x.paidTxId != null) x.paidTxId!,
    };
    Widget txRow(Transaction t, {Widget? trailing, Key? key}) => ListRow(
      key: key,
      dense: true,
      leading: IconWell(Icons.south_west_rounded, size: 36, color: c.positive),
      title: t.merchant,
      subtitle:
          '${policyMoney(t.shownCurrency, (t.shownAmount * 100).round())} · ${formatDate(toDubaiDate(t.date))}',
      stackTrailingOnLargeText: true,
      trailing: trailing,
    );
    final linkedId = _status == ClaimStatus.paid ? _paidTxId : null;
    if (linkedId != null) {
      final t = ledger.where((x) => x.id == linkedId).firstOrNull;
      return [
        const FieldLabel('Paid back to you'),
        RowGroup(
          children: [
            if (t == null)
              const ListRow(
                dense: true,
                title: 'Linked payment',
                subtitle: 'It is no longer on your ledger.',
              )
            else
              txRow(t, key: const Key('claim-linked')),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const Key('claim-unlink'),
            onPressed: () => setState(() => _paidTxId = null),
            child: const Text('Unlink this payment'),
          ),
        ),
      ];
    }
    final suggestions = reimbursementSuggestions(
      _current(),
      ledger,
      linkedElsewhere: linkedElsewhere,
    );
    return [
      const FieldLabel('Paid back to you'),
      if (suggestions.isEmpty)
        Text(
          'No matching money in yet. Payments within 3% of the approved amount, up to 60 days after the claim, show here to link.',
          style: context.tt.bodySmall,
        )
      else ...[
        Padding(
          padding: const EdgeInsets.only(bottom: Space.sm),
          child: Text(
            'These look like the payback. Link one if it is right.',
            style: context.tt.bodySmall,
          ),
        ),
        RowGroup(
          children: [
            for (final t in suggestions.take(3))
              txRow(
                t,
                key: Key('claim-suggestion-${t.id}'),
                trailing: TextButton(
                  key: Key('claim-link-${t.id}'),
                  onPressed: () => _link(t),
                  child: const Text('Link'),
                ),
              ),
          ],
        ),
      ],
    ];
  }
}
