import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/insurance_models.dart';
import 'insurance_providers.dart';

/// Every claim on the phone, newest first (#551).
final allClaimsProvider = FutureProvider<List<InsuranceClaim>>((ref) {
  ref.watch(policiesProvider);
  return ref.watch(insuranceServiceProvider).claims();
});

/// One policy's claims, newest first.
final policyClaimsProvider =
    FutureProvider.family<List<InsuranceClaim>, String>((ref, policyId) async {
      final all = await ref.watch(allClaimsProvider.future);
      return [
        for (final c in all)
          if (c.policyId == policyId) c,
      ];
    });

/// Refreshes claims and every insurance view that shows them (Upcoming).
void invalidateClaims(WidgetRef ref) {
  ref.invalidate(allClaimsProvider);
  ref.invalidate(policyClaimsProvider);
  ref.invalidate(policyUpcomingProvider);
}
