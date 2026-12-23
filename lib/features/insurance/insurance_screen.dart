import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/valuation.dart';
import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/insurance_models.dart';
import '../../data/insurance_service.dart';
import '../wealth/document_screens.dart' show statusColor;
import '../wealth/wealth_widgets.dart';
import 'insurance_providers.dart';
import 'policy_detail_screen.dart';
import 'policy_sheet.dart';
import 'tax_summary_screen.dart' show IndiaTaxEntry;

/// Opens the add-a-policy sheet.
Future<void> addPolicy(BuildContext context, {PolicyKind? kind}) =>
    showPulseSheet<void>(
      context,
      full: true,
      builder: (_) => PolicySheet(kind: kind),
    );

/// The line under a policy in a list: "Renews in 12 days" or "Matures …".
/// An ended policy (#627) reads "Ended 3 Mar 2026, surrendered".
String policyDueLine(InsurancePolicy p, CalDate today) {
  if (p.isEnded) {
    final on = p.endedOn, r = p.endReason;
    return [
      on == null ? 'Ended' : 'Ended ${formatDate(on)}',
      ?r?.word,
    ].join(', ');
  }
  final due = policyReminderDate(p);
  if (due == null) return p.kind.label;
  final verb = policyDateIsMaturity(p) ? 'Matures' : 'Renews';
  return '$verb ${dueText(due, today)}';
}

/// The compact Insurance card for the Wealth tab: how many policies, the next
/// renewal and what the premiums come to each year. Tapping it opens the full
/// Insurance screen.
class InsuranceSection extends ConsumerWidget {
  const InsuranceSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final summary = ref.watch(insuranceSummaryProvider).value;
    final today = ref.watch(insuranceServiceProvider).today;
    void open() => context.push(Routes.insurance);
    if (summary == null || (summary.count == 0 && summary.ended == 0)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            'Insurance',
            action: 'Add',
            onAction: () => addPolicy(context),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Text(
              'Keep health, life, car and home policies here, with reminders before they renew.',
              style: context.tt.bodySmall,
            ),
          ),
        ],
      );
    }
    final next = summary.nextPolicy;
    final nextLine = next == null
        ? 'No renewal coming up'
        : '${policyTitle(next)} · ${policyDueLine(next, today).toLowerCase()}';
    final nextStatus = summary.nextDate == null
        ? null
        : dueStatus(summary.nextDate!, today);
    // Totalled in the home currency (#621).
    final premium = summary.yearlyPremiumMinor > 0
        ? '${Money.fmt(summary.yearlyPremiumMinor / 100, summary.currency, decimals: false)} a year'
        : null;
    final others = summary.otherCurrencies.join(' and ');
    final notes = [
      if (summary.mixedCurrencies && summary.unconverted == 0)
        '$others premiums shown in ${summary.currency} at today’s rate',
      if (summary.unconverted > 0)
        '${summary.unconverted} $others ${summary.unconverted == 1 ? 'premium' : 'premiums'} not counted yet, no rate',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader('Insurance', action: 'See all', onAction: open),
        RowGroup(
          children: [
            ListRow(
              key: const Key('insurance-section'),
              leading: IconWell(Icons.shield_outlined, color: c.calm, size: 40),
              title: summary.count == 0
                  ? 'No active policies'
                  : '${summary.count} ${summary.count == 1 ? 'policy' : 'policies'}',
              subtitle: [
                if (summary.count > 0) nextLine,
                if (summary.ended > 0) '${summary.ended} ended',
              ].join(' · '),
              subtitleColor:
                  nextStatus == null || nextStatus == DueStatus.upcoming
                  ? null
                  : statusColor(context, nextStatus),
              subtitleMaxLines: 2,
              stackTrailingOnLargeText: true,
              trailing: premium == null
                  ? null
                  : Text(
                      premium,
                      key: const Key('insurance-yearly'),
                      style: context.tt.labelLarge,
                    ),
              chevron: true,
              onTap: open,
            ),
          ],
        ),
        if (notes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.sm,
              Space.gutter,
              0,
            ),
            child: Text(
              notes.join('. '),
              style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
            ),
          ),
      ],
    );
  }
}

/// Every policy, grouped by type, with add, swipe to delete and a tap to see
/// one policy.
class InsuranceScreen extends ConsumerWidget {
  const InsuranceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(policiesProvider);
    final list = async.value ?? const <InsurancePolicy>[];
    final today = ref.watch(insuranceServiceProvider).today;
    final groups = <String, List<InsurancePolicy>>{
      for (final g in policyGroups) g: [],
    };
    // Ended policies (#627) sit together at the end, newest end first.
    final ended =
        [
          for (final p in list)
            if (p.isEnded) p,
        ]..sort(
          (a, b) => (b.endedOn ?? const CalDate(1970, 1, 1)).compareTo(
            a.endedOn ?? const CalDate(1970, 1, 1),
          ),
        );
    for (final p in list) {
      if (p.isEnded) continue;
      groups[policyGroup(p.kind)]!.add(p);
    }
    for (final g in groups.values) {
      g.sort((a, b) {
        final da = policyReminderDate(a), db = policyReminderDate(b);
        if (da == null && db == null) return a.insurer.compareTo(b.insurer);
        if (da == null) return 1;
        if (db == null) return -1;
        return da.compareTo(db);
      });
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Insurance'),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => leave(context),
        ),
        actions: [
          IconButton(
            key: const Key('insurance-add'),
            tooltip: 'Add a policy',
            icon: const Icon(Icons.add_rounded),
            onPressed: () => addPolicy(context),
          ),
        ],
      ),
      body: list.isEmpty
          ? (async.isLoading
                ? const SkeletonList(rows: 3)
                // Scrolls when large text makes it taller than the screen
                // (#638). The India tax summary stays one tap away for an
                // NPS or PPF account with no policy yet.
                : SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        EmptyState(
                          icon: Icons.shield_outlined,
                          title: 'No policies yet',
                          message:
                              'Add one and Pulse reminds you before it renews.',
                          action: PrimaryButton(
                            key: const Key('insurance-empty-add'),
                            label: 'Add a policy',
                            icon: Icons.add_rounded,
                            onPressed: () => addPolicy(context),
                          ),
                        ),
                        const IndiaTaxEntry(),
                      ],
                    ),
                  ))
          : ListView(
              padding: const EdgeInsets.only(bottom: 60),
              children: [
                for (final g in policyGroups)
                  if (groups[g]!.isNotEmpty) ...[
                    SectionHeader(g),
                    RowGroup(
                      children: [
                        for (final p in groups[g]!)
                          _SwipeToDelete(
                            policy: p,
                            child: _PolicyRow(policy: p, today: today),
                          ),
                      ],
                    ),
                  ],
                if (ended.isNotEmpty) ...[
                  const SectionHeader('Ended'),
                  RowGroup(
                    children: [
                      for (final p in ended)
                        _SwipeToDelete(
                          policy: p,
                          child: _PolicyRow(policy: p, today: today),
                        ),
                    ],
                  ),
                ],
                // The India tax summary, only for people with something
                // Indian in Pulse (#553).
                const IndiaTaxEntry(),
              ],
            ),
    );
  }
}

class _PolicyRow extends StatelessWidget {
  const _PolicyRow({required this.policy, required this.today});
  final InsurancePolicy policy;
  final CalDate today;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final p = policy;
    final due = p.isEnded ? null : policyReminderDate(p);
    final status = due == null ? null : dueStatus(due, today);
    final yearly = p.yearlyPremiumMinor;
    final number = p.maskedNumber;
    return ListRow(
      key: Key('policy-row-${p.id}'),
      leading: IconWell(policyIcon(p.kind), color: c.calm, size: 40),
      title: policyTitle(p),
      subtitle: [
        policyDueLine(p, today),
        if (number.isNotEmpty) number,
      ].join(' · '),
      subtitleColor: status == null || status == DueStatus.upcoming
          ? null
          : statusColor(context, status),
      subtitleMaxLines: 2,
      stackTrailingOnLargeText: true,
      trailing: p.isEnded
          ? Text(
              'Ended',
              key: Key('policy-ended-${p.id}'),
              style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
            )
          : p.employerProvided
          ? Text('Employer', style: context.tt.bodySmall)
          : yearly == null
          ? null
          : Text(
              '${policyMoney(p.currency, yearly)} a year',
              style: context.tt.labelLarge,
            ),
      chevron: true,
      onTap: () => openPolicy(context, p.id),
    );
  }
}

class _SwipeToDelete extends ConsumerWidget {
  const _SwipeToDelete({required this.policy, required this.child});
  final InsurancePolicy policy;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    return Dismissible(
      key: Key('swipe_policy_${policy.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: c.negative,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: Space.gutter),
        child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
      ),
      confirmDismiss: (_) async {
        final ok = await confirmPolicyDelete(context, policy);
        if (ok != true) return false;
        await ref.read(insuranceServiceProvider).deletePolicy(policy.id);
        invalidateInsurance(ref);
        return true;
      },
      child: child,
    );
  }
}
