import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/engine/prices.dart';
import '../../core/engine/premium_match.dart';
import '../../data/premium_service.dart';
import '../../data/providers.dart';
import 'insurance_providers.dart';

/// Premium links and the premium sinking fund (#552). Rates come from the
/// price book the app already caches; without one, only AED amounts compare.
final premiumServiceProvider = FutureProvider<PremiumService>((ref) async {
  PriceBook? book;
  try {
    book = await ref.watch(priceBookProvider.future);
  } on Object {
    book = null;
  }
  return PremiumService(
    store: ref.watch(insuranceStoreProvider),
    repository: ref.watch(repositoryProvider),
    budget: ref.watch(budgetPlanServiceProvider),
    fx: (c) => book?.fx(c) ?? (c.toUpperCase() == 'AED' ? 1.0 : null),
  );
});

/// One policy's premium card.
final premiumStateProvider = FutureProvider.family<PremiumState?, String>((
  ref,
  policyId,
) async {
  ref.watch(policiesProvider);
  ref.watch(transactionsProvider);
  final svc = await ref.watch(premiumServiceProvider.future);
  return svc.state(policyId);
});

/// Missed premium notes across every policy, for Upcoming or Home.
final premiumNotesProvider = FutureProvider<List<PremiumNote>>((ref) async {
  ref.watch(policiesProvider);
  ref.watch(transactionsProvider);
  final svc = await ref.watch(premiumServiceProvider.future);
  return svc.notes();
});

/// Links sure premium matches for policies the person confirmed once. Safe
/// to call after new payments arrive.
Future<int> premiumAutoLinkAll(WidgetRef ref) async {
  final n = await (await ref.read(premiumServiceProvider.future)).autoLink();
  if (n > 0) invalidatePremiums(ref);
  return n;
}

/// Refreshes the premium card, insurance views, the ledger and the budget
/// after a link or a fund change.
void invalidatePremiums(WidgetRef ref) {
  invalidateInsurance(ref);
  ref.invalidate(premiumStateProvider);
  ref.invalidate(premiumNotesProvider);
  invalidateLedger(ref);
  invalidateBudgetPlan(ref);
}
