/// Marking a policy as ended (#627): surrendered, cancelled or lapsed. Its
/// reminders stop, it leaves Upcoming and the totals, and its papers and
/// claims stay. Opened from the policy's page, or from the insurer's mail
/// on Plus ("Mark Acme policy as surrendered?"), never applied by itself.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/insurance_models.dart';
import '../../data/insurance_service.dart';
import '../../data/local/mail_suggestions.dart';
import '../../data/premium_service.dart' show PremiumKeys;
import '../wealth/mail_wealth.dart'
    show mailSuggestionStoreProvider, mailSuggestionsProvider;
import '../wealth/wealth_widgets.dart';
import 'insurance_providers.dart';
import 'premium_providers.dart';

/// Opens the sheet for [policy]. True when it was marked as ended.
/// [reason] and [on] prefill the choice (from the insurer's mail).
Future<bool> showEndPolicySheet(
  BuildContext context,
  InsurancePolicy policy, {
  PolicyEndReason? reason,
  CalDate? on,
}) async =>
    await showPulseSheet<bool>(
      context,
      builder: (_) => EndPolicySheet(policy: policy, reason: reason, on: on),
    ) ??
    false;

/// Marks [policy] as ended for [reason] on [on] and does what goes with
/// it: stops saving for its premium, takes the mail's offer off the list
/// and refreshes every insurance view.
Future<void> endPolicyEverywhere(
  WidgetRef ref,
  InsurancePolicy policy, {
  required PolicyEndReason reason,
  required CalDate on,
}) async {
  await ref
      .read(insuranceServiceProvider)
      .endPolicy(policy.id, reason: reason, on: on);
  if (policy.details[PremiumKeys.fund] == true) {
    // The premium fund stops counting this policy's monthly share; what it
    // already holds stays.
    try {
      await (await ref.read(premiumServiceProvider.future))
          .stopSaving(policy.id);
    } on Object {
      // The policy has ended either way; the fund is put right next time.
    }
  }
  await ref
      .read(mailSuggestionStoreProvider)
      .resolveRef(policy.id, MailSuggestionKind.endPolicy);
  ref.invalidate(mailSuggestionsProvider);
  ref.invalidate(premiumStateProvider(policy.id));
  ref.invalidate(premiumNotesProvider);
  invalidateInsurance(ref);
}

class EndPolicySheet extends ConsumerStatefulWidget {
  const EndPolicySheet({super.key, required this.policy, this.reason, this.on});
  final InsurancePolicy policy;
  final PolicyEndReason? reason;
  final CalDate? on;

  @override
  ConsumerState<EndPolicySheet> createState() => _EndPolicySheetState();
}

class _EndPolicySheetState extends ConsumerState<EndPolicySheet> {
  late PolicyEndReason? _reason = widget.reason;
  late CalDate _on = _clamp(
    widget.on ?? ref.read(insuranceServiceProvider).today,
  );
  bool _busy = false;

  /// An end date is a day that has happened: never after today.
  CalDate _clamp(CalDate d) {
    final t = ref.read(insuranceServiceProvider).today;
    return d > t ? t : d;
  }

  Future<void> _save() async {
    final r = _reason;
    if (r == null) return;
    setState(() => _busy = true);
    try {
      await endPolicyEverywhere(ref, widget.policy, reason: r, on: _on);
      if (mounted) Navigator.of(context).pop(true);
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
    final p = widget.policy;
    final savings = p.kind.canHoldValue && p.cashValueMinor != null;
    return SheetScaffold(
      title: 'Mark as ended',
      subtitle:
          '${policyTitle(p)}. Reminders stop and it leaves your totals. Its papers and claims stay.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const FieldLabel('What happened'),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final r in PolicyEndReason.values)
                Pill(
                  r.label,
                  key: Key('policy-end-reason-${r.name}'),
                  selected: _reason == r,
                  onTap: () => setState(() => _reason = r),
                ),
            ],
          ),
          const SizedBox(height: Space.md),
          PrimaryButton(
            key: const Key('policy-end-date'),
            label: 'Ended on ${formatDate(_on)}',
            icon: Icons.event_outlined,
            secondary: true,
            onPressed: () async {
              final d = await pickDate(context, initial: _on);
              if (d != null) setState(() => _on = _clamp(d));
            },
          ),
          if (savings) ...[
            const SizedBox(height: Space.md),
            Text(
              'Its cash value leaves your net worth. Add the money paid out to your bank balance if it has not shown up.',
              style: context.tt.bodySmall,
            ),
          ],
          const SizedBox(height: Space.xl),
          PrimaryButton(
            key: const Key('policy-end-save'),
            label: 'Mark as ended',
            loading: _busy,
            onPressed: _reason == null ? null : _save,
          ),
        ],
      ),
    );
  }
}
