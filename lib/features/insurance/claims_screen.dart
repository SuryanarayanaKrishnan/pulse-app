import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/utils/text_scale.dart';
import '../../core/widgets/widgets.dart';
import '../../data/health_claims.dart';
import '../../data/health_cover.dart';
import '../../data/insurance_models.dart';
import '../../data/insurance_service.dart';
import '../wealth/wealth_widgets.dart';
import 'claim_sheet.dart';
import 'claims_providers.dart';
import 'insurance_providers.dart';

/// Opens a policy's claims.
Future<void> openClaims(BuildContext context, String policyId) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => ClaimsScreen(policyId: policyId)),
    );

/// "2 open, 1 paid back" for the Claims row on a policy.
String claimsSummary(List<InsuranceClaim> claims) {
  if (claims.isEmpty) return 'None yet';
  final open = claims.where((c) => c.status.isOpen).length;
  final paid = claims.where((c) => c.status == ClaimStatus.paid).length;
  final rejected = claims.where((c) => c.status == ClaimStatus.rejected).length;
  return [
    if (open > 0) '$open open',
    if (paid > 0) '$paid paid back',
    if (rejected > 0) '$rejected rejected',
  ].join(', ');
}

/// "Limit used this policy year": approved and paid claims against the
/// annual limit of a health policy. Shows nothing without a limit.
class LimitUsedBar extends ConsumerWidget {
  const LimitUsedBar({super.key, required this.policy});
  final InsurancePolicy policy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    if (policy.kind != PolicyKind.health) return const SizedBox.shrink();
    if (HealthCover.of(policy).annualLimitMinor == null) {
      return const SizedBox.shrink();
    }
    final claims = ref.watch(policyClaimsProvider(policy.id)).value ?? const [];
    final today = ref.watch(insuranceServiceProvider).today;
    final use = limitUsed(policy, claims, today);
    final f = use.fraction ?? 0;
    final color = f >= 0.9 ? c.negative : (f >= 0.7 ? c.warning : c.accent);
    final cur = policy.currency;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.lg,
        Space.gutter,
        0,
      ),
      child: Semantics(
        container: true,
        label:
            'Limit used this policy year: ${policyMoney(cur, use.usedMinor)} of ${policyMoney(cur, use.limitMinor!)}',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Limit used this policy year', style: context.tt.labelMedium),
            const SizedBox(height: Space.xs),
            Text(
              '${policyMoney(cur, use.usedMinor)} of ${policyMoney(cur, use.limitMinor!)}',
              key: const Key('limit-used-text'),
              style: context.tt.titleMedium,
            ),
            const SizedBox(height: Space.sm),
            ClipRRect(
              borderRadius: BorderRadius.circular(Radii.pill),
              child: SizedBox(
                height: 8,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: ColoredBox(color: c.surfaceElevated),
                    ),
                    FractionallySizedBox(
                      key: const Key('limit-used-bar'),
                      widthFactor: f,
                      heightFactor: 1,
                      child: ColoredBox(color: color),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: Space.sm),
            Text(
              '${policyMoney(cur, use.leftMinor!)} left · ${formatDate(use.year.start)} to ${formatDate(use.year.end.addDays(-1))}',
              key: const Key('limit-left-text'),
              style: context.tt.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// One policy's claims: status, amounts, add, edit and swipe to delete.
class ClaimsScreen extends ConsumerWidget {
  const ClaimsScreen({super.key, required this.policyId});
  final String policyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref
        .watch(policiesProvider)
        .value
        ?.where((x) => x.id == policyId)
        .firstOrNull;
    final async = ref.watch(policyClaimsProvider(policyId));
    final claims = async.value ?? const <InsuranceClaim>[];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Claims'),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        actions: [
          if (p != null)
            IconButton(
              key: const Key('claims-add'),
              tooltip: 'Add a claim',
              icon: const Icon(Icons.add_rounded),
              onPressed: () => openClaimSheet(context, p),
            ),
        ],
      ),
      body: p == null
          ? const SingleChildScrollView(
              child: EmptyState(
                icon: Icons.receipt_long_outlined,
                title: 'Policy not found',
                message: 'It may have been deleted.',
              ),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 60),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.gutter,
                    Space.lg,
                    Space.gutter,
                    0,
                  ),
                  child: Text(policyTitle(p), style: context.tt.titleMedium),
                ),
                LimitUsedBar(policy: p),
                if (claims.isEmpty && !async.isLoading)
                  EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: 'No claims yet',
                    message: 'Add one when you send a claim, and follow it until the money is back.',
                    action: PrimaryButton(
                      key: const Key('claims-empty-add'),
                      label: 'Add a claim',
                      icon: Icons.add_rounded,
                      onPressed: () => openClaimSheet(context, p),
                    ),
                  )
                else ...[
                  const SectionHeader('All claims'),
                  RowGroup(
                    children: [
                      for (final cl in claims)
                        _SwipeClaim(
                          claim: cl,
                          child: _ClaimRow(policy: p, claim: cl),
                        ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }
}

class _ClaimRow extends StatelessWidget {
  const _ClaimRow({required this.policy, required this.claim});
  final InsurancePolicy policy;
  final InsuranceClaim claim;

  @override
  Widget build(BuildContext context) {
    final cl = claim;
    final amounts = [
      'Claimed ${policyMoney(cl.currency, cl.amountClaimedMinor)}',
      if (cl.amountApprovedMinor != null)
        'approved ${policyMoney(cl.currency, cl.amountApprovedMinor!)}',
      if (cl.amountPaidMinor != null)
        'paid back ${policyMoney(cl.currency, cl.amountPaidMinor!)}',
    ].join(', ');
    final title = cl.member.isEmpty
        ? formatDate(cl.claimedOn)
        : '${cl.member} · ${formatDate(cl.claimedOn)}';
    void open() => openClaimSheet(context, policy, claim: cl);
    return LayoutBuilder(
      key: Key('claim-row-${cl.id}'),
      builder: (context, box) {
        // Beside the chip the amounts get about 60% of the row. When they
        // would not fit three lines there (big amounts, a narrow phone),
        // the chip moves under them instead of cutting them (#618).
        final tp = TextPainter(
          text: TextSpan(text: amounts, style: context.tt.bodySmall),
          textDirection: TextDirection.ltr,
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 3,
        )..layout(maxWidth: box.maxWidth * 0.6);
        final fits = !tp.didExceedMaxLines;
        tp.dispose();
        if (fits || context.largeText) {
          return ListRow(
            title: title,
            subtitle: amounts,
            subtitleMaxLines: 3,
            stackTrailingOnLargeText: true,
            trailing: ClaimStatusChip(cl.status),
            chevron: true,
            onTap: open,
          );
        }
        final c = context.pc;
        return Pressable(
          onTap: open,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.md),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: context.tt.bodyLarge,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(amounts, style: context.tt.bodySmall),
                        const SizedBox(height: Space.xs),
                        ClaimStatusChip(cl.status),
                      ],
                    ),
                  ),
                  const SizedBox(width: Space.xs),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: c.textTertiary,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SwipeClaim extends ConsumerWidget {
  const _SwipeClaim({required this.claim, required this.child});
  final InsuranceClaim claim;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    return Dismissible(
      key: Key('swipe_claim_${claim.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: c.negative,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: Space.gutter),
        child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
      ),
      confirmDismiss: (_) async {
        final ok = await confirmClaimDelete(context, claim);
        if (ok != true) return false;
        await ref.read(insuranceServiceProvider).deleteClaim(claim.id);
        invalidateClaims(ref);
        return true;
      },
      child: child,
    );
  }
}
