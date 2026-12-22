import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/insurance_models.dart';
import '../../data/insurance_service.dart' show policyTitle;
import '../insurance/claims_screen.dart' show openClaims;
import '../insurance/insurance_providers.dart';
import '../insurance/policy_sheet.dart' show policyIcon;

/// Search's "Insurance claims" (#556). Claims belong to a policy, so this
/// goes where a claim can be added or followed: with no policy yet, to
/// Insurance (to add one first); with one, straight to its claims; with
/// more, a short pick of which policy, health first.
Future<void> openClaimsEntry(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  List<InsurancePolicy> policies;
  try {
    policies = await container.read(policiesProvider.future);
  } catch (_) {
    policies = const [];
  }
  if (!context.mounted) return;
  if (policies.isEmpty) {
    GoRouter.of(context).push(Routes.insurance);
    return;
  }
  if (policies.length == 1) {
    await openClaims(context, policies.single.id);
    return;
  }
  final sorted = [...policies]
    ..sort((a, b) {
      final h = (a.kind == PolicyKind.health ? 0 : 1).compareTo(
        b.kind == PolicyKind.health ? 0 : 1,
      );
      return h != 0 ? h : policyTitle(a).compareTo(policyTitle(b));
    });
  final picked = await showPulseSheet<String>(
    context,
    builder: (_) => ClaimPolicyPicker(policies: sorted),
  );
  if (picked != null && context.mounted) await openClaims(context, picked);
}

/// Which policy a claim is for. Pops with the chosen policy's id.
class ClaimPolicyPicker extends StatelessWidget {
  const ClaimPolicyPicker({super.key, required this.policies});
  final List<InsurancePolicy> policies;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return SheetScaffold(
      title: 'Which policy is the claim for?',
      child: RowGroup(
        padding: EdgeInsets.zero,
        indent: ListRow.leadingInset,
        children: [
          for (final p in policies)
            ListRow(
              key: Key('claims-pick-${p.id}'),
              leading: IconWell(policyIcon(p.kind), color: c.calm),
              title: policyTitle(p),
              subtitle: p.kind.label,
              chevron: true,
              onTap: () => Navigator.of(context).pop(p.id),
            ),
        ],
      ),
    );
  }
}
