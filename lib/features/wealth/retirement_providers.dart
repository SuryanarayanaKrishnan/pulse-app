/// State for the Retirement section (#547): PPF, EPF, NPS, Sukanya
/// Samriddhi and other retirement accounts kept as manual holdings.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/engine/dates.dart';
import '../../core/utils/app_clock.dart';
import '../../core/engine/holdings/holding_meta.dart';
import '../../core/engine/holdings/retirement.dart';
import '../../data/providers.dart';

/// Today in Dubai. Overridden in tests.
final retirementTodayProvider = Provider<CalDate>(
  (ref) => toDubaiDate(AppClock.now()),
);

/// Retirement holdings shown in this section: every `retirement` holding
/// except gratuity, which has its own screens (#548).
final retirementHoldingsProvider = FutureProvider<List<ManualHolding>>((
  ref,
) async {
  final all = await ref
      .watch(holdingStoreProvider)
      .holdings(kind: RetirementMeta.kind);
  return [
    for (final h in all)
      if (h.retirement?.scheme != RetirementScheme.gratuity) h,
  ];
});

/// What an account is worth on [today]: the engine's value from its
/// details, or the last saved value when the details cannot be read.
int retirementValueToday(ManualHolding h, CalDate today) {
  final m = h.retirement;
  final v = m == null ? null : retirementValueMinor(m, today);
  return v ?? h.valueMinor ?? m?.balanceMinor ?? 0;
}

/// Saves [h] with its value worked out for [today], so net worth reads it
/// even before the engine runs again.
Future<ManualHolding> saveRetirementHolding(
  WidgetRef ref,
  ManualHolding h,
  CalDate today,
) async {
  final saved = await ref
      .read(holdingStoreProvider)
      .saveHolding(h.copyWith(valueMinor: retirementValueToday(h, today)));
  refreshRetirement(ref);
  return saved;
}

Future<void> deleteRetirementHolding(WidgetRef ref, String id) async {
  await ref.read(holdingStoreProvider).deleteHolding(id);
  refreshRetirement(ref);
}

/// Reloads this section and the net worth figures that include it.
void refreshRetirement(WidgetRef ref) {
  ref.invalidate(retirementHoldingsProvider);
  invalidateWealth(ref);
}
