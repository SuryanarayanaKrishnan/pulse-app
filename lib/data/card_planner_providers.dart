import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/engine/card_planner.dart';
import '../core/engine/dbr.dart';
import 'cap_providers.dart';
import 'models.dart';
import 'providers.dart';
import 'welcome_offers_providers.dart';
import '../core/utils/app_clock.dart';

const _spendKey = 'planner.monthly_spend_minor';

/// A monthly spend the person typed in, used when there is not enough history
/// (or when they know better). Stored on the phone only.
class PlannerSpendOverride extends AsyncNotifier<int?> {
  @override
  Future<int?> build() async {
    final raw = await ref.watch(localDatabaseProvider)?.setting(_spendKey);
    return raw == null ? null : int.tryParse(raw);
  }

  Future<void> set(int? minor) async {
    state = AsyncData(minor);
    await ref
        .read(localDatabaseProvider)
        ?.putSetting(_spendKey, minor == null ? '' : '$minor');
  }
}

final plannerSpendOverrideProvider =
    AsyncNotifierProvider<PlannerSpendOverride, int?>(PlannerSpendOverride.new);

/// What the plan is built on, and where the figure came from.
class PlannerInput {
  const PlannerInput(this.monthlySpendMinor, this.fromHistory);
  final int? monthlySpendMinor;
  final bool fromHistory;
}

final plannerInputProvider = FutureProvider<PlannerInput>((ref) async {
  final override = await ref.watch(plannerSpendOverrideProvider.future);
  if (override != null && override > 0) return PlannerInput(override, false);
  final snap = await ref.watch(capSnapshotProvider.future);
  final usual = usualMonthlySpendMinor(snap.history, snap.today);
  return PlannerInput(usual, true);
});

/// The churn plan: null until a monthly spend is known.
final churnPlanProvider = FutureProvider<ChurnPlan?>((ref) async {
  final input = await ref.watch(plannerInputProvider.future);
  final spend = input.monthlySpendMinor;
  if (spend == null || spend <= 0) return null;
  final offers = await ref.watch(welcomeOffersProvider.future);
  final cards = ref.watch(myCardsProvider).value ?? const <CreditCard>[];
  final salary = ref.watch(manualSalaryProvider).value?.monthlyMinor;
  final dbr = computeDbr(
    cards: [
      for (final k in cards)
        DbrCard(name: k.name, limitMinor: (k.limit * 100).round()),
    ],
    salaryMinor: salary,
  );
  return planChurn(
    offers: offers,
    monthlySpendMinor: spend,
    now: AppClock.now(),
    salaryMinor: salary,
    dbr: salary == null ? null : dbr,
  );
});
