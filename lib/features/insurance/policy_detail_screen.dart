import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/valuation.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/health_cover.dart';
import '../../data/insurance_models.dart';
import '../../data/insurance_service.dart';
import '../../data/providers.dart';
import '../../data/vault_service.dart';
import '../wealth/document_screens.dart' show statusColor;
import '../wealth/wealth_widgets.dart';
import 'claim_sheet.dart';
import 'claims_providers.dart';
import 'claims_screen.dart';
import 'health_details.dart';
import 'insurance_providers.dart';
import 'policy_end_sheet.dart';
import 'policy_sheet.dart';
import 'premium_link_card.dart';

/// Opens a policy's details.
Future<void> openPolicy(BuildContext context, String policyId) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PolicyDetailScreen(policyId: policyId),
      ),
    );

/// Asks before a policy is deleted. True when the person confirmed. When
/// health top-ups sit on it, the person picks whether to keep them (they are
/// unlinked when the policy goes) or delete them too; deleting them happens
/// here, before this returns true.
Future<bool?> confirmPolicyDelete(
  BuildContext context,
  InsurancePolicy p,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final all = container.read(policiesProvider).value ?? const [];
  final tops = topUpsOf(p.id, all);
  if (tops.isEmpty) {
    return confirmAction(
      context,
      title: 'Delete ${policyTitle(p)}?',
      message: 'Its reminders, claims and papers are removed from this phone.',
      confirm: 'Delete',
      confirmKey: const Key('policy-delete-confirm'),
    );
  }
  final names = tops.map(policyTitle).join(', ');
  final keep = await showDialog<bool>(
    context: context,
    builder: (ctx) => _TopUpDeleteDialog(
      title: 'Delete ${policyTitle(p)}?',
      message:
          '$names ${tops.length == 1 ? 'is a top-up' : 'are top-ups'} on it. Keep ${tops.length == 1 ? 'it' : 'them'} as ${tops.length == 1 ? 'its own policy' : 'separate policies'}, or delete ${tops.length == 1 ? 'it' : 'them'} too?',
    ),
  );
  if (keep == null) return false;
  if (!keep) {
    final svc = container.read(insuranceServiceProvider);
    for (final t in tops) {
      await svc.deletePolicy(t.id);
    }
  }
  return true;
}

/// Delete a base policy: keep its top-up (pops true), delete both (false)
/// or cancel (null).
class _TopUpDeleteDialog extends StatelessWidget {
  const _TopUpDeleteDialog({required this.title, required this.message});
  final String title, message;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
      textStyle: WidgetStatePropertyAll(tt.titleSmall),
      alignment: Alignment.centerLeft,
    );
    return AlertDialog(
      scrollable: true,
      backgroundColor: c.surfaceElevated,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.lg),
      ),
      title: Text(title, style: tt.titleLarge),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(message, style: tt.bodyMedium!.copyWith(color: c.textSecondary)),
          const SizedBox(height: Space.md),
          TextButton(
            key: const Key('policy-delete-keep-topup'),
            style: style.copyWith(
              foregroundColor: WidgetStatePropertyAll(c.negative),
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete, keep the top-up'),
          ),
          TextButton(
            key: const Key('policy-delete-both'),
            style: style.copyWith(
              foregroundColor: WidgetStatePropertyAll(c.negative),
            ),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Delete both'),
          ),
          TextButton(
            key: const Key('policy-delete-cancel'),
            style: style.copyWith(
              foregroundColor: WidgetStatePropertyAll(c.textPrimary),
            ),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }
}

/// Everything about one policy, with Edit, Delete and Add to family vault.
/// The policy number shows masked here; only the edit field shows it whole.
class PolicyDetailScreen extends ConsumerWidget {
  const PolicyDetailScreen({super.key, required this.policyId});
  final String policyId;

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    InsurancePolicy p,
  ) async {
    final ok = await confirmPolicyDelete(context, p);
    if (ok != true) return;
    await ref.read(insuranceServiceProvider).deletePolicy(p.id);
    invalidateInsurance(ref);
    invalidateClaims(ref);
    if (context.mounted) Navigator.of(context).maybePop();
  }

  Future<void> _reopen(WidgetRef ref, InsurancePolicy p) async {
    await ref.read(insuranceServiceProvider).reopenPolicy(p.id);
    invalidateInsurance(ref);
  }

  Future<void> _addToVault(
    BuildContext context,
    WidgetRef ref,
    InsurancePolicy p,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final (_, created) = await addPolicyToVault(
        ref.read(vaultServiceProvider),
        p,
      );
      ref.invalidate(vaultEntriesProvider);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            created
                ? 'Added to your family vault.'
                : 'It is already in your family vault.',
          ),
        ),
      );
    } on VaultGuardException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('That did not save. Try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final async = ref.watch(policiesProvider);
    final p = async.value?.where((x) => x.id == policyId).firstOrNull;
    final svc = ref.watch(insuranceServiceProvider);
    final vault = ref.watch(vaultEntriesProvider).value ?? const [];
    final inVault =
        p != null && vault.any((e) => e.sourceRef == policyVaultRef(p.id));
    return Scaffold(
      appBar: AppBar(
        title: Text(p == null ? 'Policy' : p.insurer),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        actions: [
          if (p != null)
            IconButton(
              key: const Key('policy-edit'),
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => showPulseSheet<void>(
                context,
                full: true,
                builder: (_) => PolicySheet(initial: p),
              ),
            ),
        ],
      ),
      body: p == null
          ? (async.isLoading
                ? const SkeletonList(rows: 3)
                : const SingleChildScrollView(
                    child: EmptyState(
                      icon: Icons.shield_outlined,
                      title: 'Policy not found',
                      message: 'It may have been deleted.',
                    ),
                  ))
          : ListView(
              padding: const EdgeInsets.only(bottom: 60),
              children: [
                _Countdown(policy: p, today: svc.today),
                const SectionHeader('Details'),
                RowGroup(
                  children: [
                    ..._rows(context, p),
                    if (topUpLine(p, async.value ?? const []) case final t?)
                      ListRow(
                        key: const Key('policy-topup-line'),
                        dense: true,
                        title: t,
                      ),
                  ],
                ),
                // The premium: next due, paid so far, "Is this your
                // premium?" and saving for it monthly (#552).
                PremiumLinkCard(policyId: p.id),
                ..._health(context, p),
                _Claims(policy: p),
                if (p.filePaths.isNotEmpty) ...[
                  const SectionHeader('Papers'),
                  PhotoStrip(p.filePaths, size: 120, document: true),
                ],
                if (p.notes.isNotEmpty) ...[
                  const SectionHeader('Notes'),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Space.gutter,
                    ),
                    child: Text(p.notes, style: context.tt.bodyMedium),
                  ),
                ],
                const SizedBox(height: Space.xl),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PrimaryButton(
                        key: const Key('policy-vault'),
                        label: inVault
                            ? 'In your family vault'
                            : 'Add to family vault',
                        icon: inVault
                            ? Icons.check_rounded
                            : Icons.family_restroom_outlined,
                        secondary: true,
                        onPressed: inVault
                            ? null
                            : () => _addToVault(context, ref, p),
                      ),
                      const SizedBox(height: Space.md),
                      if (p.isEnded)
                        PrimaryButton(
                          key: const Key('policy-reopen'),
                          label: 'Mark as active again',
                          icon: Icons.restart_alt_rounded,
                          secondary: true,
                          onPressed: () => _reopen(ref, p),
                        )
                      else
                        PrimaryButton(
                          key: const Key('policy-end'),
                          label: 'Mark as ended',
                          icon: Icons.do_not_disturb_on_outlined,
                          secondary: true,
                          onPressed: () => showEndPolicySheet(context, p),
                        ),
                      const SizedBox(height: Space.md),
                      PrimaryButton(
                        key: const Key('policy-delete'),
                        label: 'Delete policy',
                        destructive: true,
                        secondary: true,
                        onPressed: () => _delete(context, ref, p),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.gutter,
                    Space.md,
                    Space.gutter,
                    0,
                  ),
                  child: Text(
                    'The vault copy has the insurer, plan and nominee. The policy number stays here.',
                    style: context.tt.bodySmall!.copyWith(
                      color: c.textTertiary,
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  List<Widget> _health(BuildContext context, InsurancePolicy p) {
    final rows = healthCoverRows(context, p);
    return [
      if (rows.isNotEmpty) ...[
        const SectionHeader('Cover details'),
        RowGroup(children: rows),
      ],
      LimitUsedBar(policy: p),
    ];
  }

  List<Widget> _rows(BuildContext context, InsurancePolicy p) {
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
    final money = p.currency;
    final ended = p.endedOn;
    final keptValue = p.details[PolicyEndKeys.cashValueAtEnd];
    return [
      if (p.isEnded)
        row(
          'Status',
          [
            'Ended',
            if (p.endReason case final r?) r.word,
            if (ended != null) formatDate(ended),
          ].join(', '),
          key: const Key('policy-status-ended'),
        ),
      row('Type', p.kind.label),
      row('Insurer', p.insurer),
      if (p.planName.isNotEmpty) row('Plan', p.planName),
      if (p.policyNumber.isNotEmpty)
        row(
          'Policy number',
          p.maskedNumber,
          key: const Key('policy-number-masked'),
        ),
      if (p.holder.isNotEmpty) row('Holder', p.holder),
      if (p.members.isNotEmpty)
        ListRow(
          dense: true,
          title: 'People covered',
          subtitle: p.members.join(', '),
          subtitleMaxLines: null,
        ),
      if (p.sumInsuredMinor != null)
        row('Sum insured', policyMoney(money, p.sumInsuredMinor!)),
      if (p.employerProvided)
        row('Premium', 'Paid by employer')
      else if (p.premiumMinor != null) ...[
        row(
          'Premium',
          '${policyMoney(money, p.premiumMinor!)} ${p.premiumFrequency.label.toLowerCase()}',
        ),
        if (p.yearlyPremiumMinor != null)
          row(
            'Each year',
            policyMoney(money, p.yearlyPremiumMinor!),
            key: const Key('policy-yearly'),
          ),
      ],
      if (p.startOn != null) row('Started', formatDate(p.startOn!)),
      if (p.renewsOn != null) row('Renews', formatDate(p.renewsOn!)),
      if (p.maturesOn != null) row('Matures', formatDate(p.maturesOn!)),
      if (p.kind.canHoldValue && p.cashValueMinor != null)
        row('Cash value', policyMoney(money, p.cashValueMinor!)),
      if (p.isEnded && p.kind.canHoldValue && keptValue is num)
        row('Cash value when it ended', policyMoney(money, keptValue.toInt())),
      if (p.nominee.isNotEmpty) row('Nominee', p.nominee),
    ];
  }
}

/// The Claims row on a policy: how many are open or paid back, a tap to
/// see them and Add to start one.
class _Claims extends ConsumerWidget {
  const _Claims({required this.policy});
  final InsurancePolicy policy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final claims = ref.watch(policyClaimsProvider(policy.id)).value ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Claims',
          action: 'Add',
          onAction: () => openClaimSheet(context, policy),
        ),
        RowGroup(
          children: [
            ListRow(
              key: const Key('policy-claims'),
              leading: IconWell(
                Icons.receipt_long_outlined,
                size: 40,
                color: c.calm,
              ),
              title: 'Claims',
              subtitle: claimsSummary(claims),
              chevron: true,
              onTap: () => openClaims(context, policy.id),
            ),
          ],
        ),
      ],
    );
  }
}

class _Countdown extends StatelessWidget {
  const _Countdown({required this.policy, required this.today});
  final InsurancePolicy policy;
  final CalDate today;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final ended = policy.isEnded;
    final due = ended ? null : policyReminderDate(policy);
    final maturity = policyDateIsMaturity(policy);
    final status = due == null ? null : dueStatus(due, today);
    final days = due?.daysSince(today);
    final endedOn = policy.endedOn;
    final big = ended
        ? 'Ended'
        : days == null
        ? 'No date'
        : days < 0
        ? '${-days} ${-days == 1 ? 'day' : 'days'} late'
        : days == 0
        ? 'Today'
        : '$days ${days == 1 ? 'day' : 'days'}';
    final caption = ended
        ? [
            if (policy.endReason case final r?)
              '${r.label}${endedOn == null ? '' : ' on ${formatDate(endedOn)}'}'
            else if (endedOn != null)
              'On ${formatDate(endedOn)}',
            'No more reminders',
          ].join('. ')
        : due == null
        ? ''
        : days! < 0
        ? '${maturity ? 'Matured' : 'Renewal was due'} on ${formatDate(due)}'
        : '${maturity ? 'Until it matures' : 'Until it renews'} on ${formatDate(due)}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.lg,
        Space.gutter,
        0,
      ),
      child: Row(
        children: [
          IconWell(policyIcon(policy.kind), size: 48, color: c.calm),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(policyTitle(policy), style: context.tt.titleMedium),
                const SizedBox(height: Space.xs),
                Text(
                  big,
                  key: const Key('policy-countdown'),
                  style: context.tt.headlineMedium!.copyWith(
                    color: ended
                        ? c.textTertiary
                        : status == null || status == DueStatus.upcoming
                        ? null
                        : statusColor(context, status),
                  ),
                ),
                if (caption.isNotEmpty)
                  Text(caption, style: context.tt.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
