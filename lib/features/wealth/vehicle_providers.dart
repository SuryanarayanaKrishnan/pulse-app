/// State for cars and other vehicles (#544): the vehicle holdings with their
/// value today, the loans and motor policies a car can be linked to, and the
/// one save path that keeps the stored value in step with the curve.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/engine/dates.dart';
import '../../core/utils/app_clock.dart';
import '../../core/engine/holdings/depreciation.dart';
import '../../core/engine/holdings/holding_value.dart';
import '../../data/insurance_models.dart';
import '../../data/models.dart';
import '../../data/providers.dart';

/// Today in Dubai. A provider so tests can pin the date.
final vehicleTodayProvider = Provider<CalDate>(
  (ref) => toDubaiDate(AppClock.now()),
);

/// One car as the screens show it.
class VehicleView {
  const VehicleView({
    required this.holding,
    required this.meta,
    required this.valueMinor,
  });

  final ManualHolding holding;

  /// Null when the stored details cannot be read; the row then shows the
  /// last saved value.
  final VehicleMeta? meta;

  /// Value today in [currency] minor units.
  final int valueMinor;

  String get id => holding.id;
  String get name => holding.name;
  String get currency => holding.currency;
}

final vehiclesProvider = FutureProvider<List<VehicleView>>((ref) async {
  final today = ref.watch(vehicleTodayProvider);
  final rows = await ref
      .watch(holdingStoreProvider)
      .holdings(kind: VehicleMeta.kind);
  return [
    for (final h in rows)
      VehicleView(
        holding: h,
        meta: h.vehicle,
        valueMinor: holdingValueMinor(h, today) ?? h.valueMinor ?? 0,
      ),
  ];
});

/// Loans the user typed in, to link a car loan to. Card balances and pay
/// later plans are not offered.
final vehicleLoanOptionsProvider = FutureProvider<List<Asset>>((ref) async {
  final all = await ref.watch(assetsProvider.future);
  return [
    for (final a in all)
      if (a.kind == AssetKind.liability && a.editable) a,
  ];
});

/// Motor policies, to link a car's insurance to.
final motorPoliciesProvider = FutureProvider<List<InsurancePolicy>>((
  ref,
) async {
  final all = await ref.watch(insuranceStoreProvider).policies();
  return [
    for (final p in all)
      if (p.kind == PolicyKind.motor) p,
  ];
});

/// Refreshes the car list and everything net worth reads.
void invalidateVehicles(WidgetRef ref) {
  ref.invalidate(vehiclesProvider);
  ref.invalidate(assetsProvider);
  ref.invalidate(netWorthProvider);
}

/// A car name for [m] when the user typed none.
String vehicleDisplayName(String name, VehicleMeta m) {
  final n = name.trim();
  if (n.isNotEmpty) return n;
  final mm = '${m.make.trim()} ${m.model.trim()}'.trim();
  return mm.isEmpty ? 'Car' : mm;
}

/// Saves [meta] as a vehicle holding, with the value on [today] written into
/// the stored value so lists and backups read it without the engine.
Future<ManualHolding> saveVehicle(
  WidgetRef ref, {
  ManualHolding? existing,
  required String name,
  required String currency,
  required VehicleMeta meta,
}) {
  final today = ref.read(vehicleTodayProvider);
  final h = ManualHolding(
    id: existing?.id ?? '',
    kind: VehicleMeta.kind,
    name: vehicleDisplayName(name, meta),
    currency: currency,
    valueMinor: vehicleValueMinor(meta, today),
    meta: meta.toJson(),
    owner: existing?.owner ?? 'me',
    isPrivate: existing?.isPrivate ?? false,
  );
  return ref.read(holdingStoreProvider).saveHolding(h);
}

/// [m] with "Set today's value" applied: the curve restarts from
/// [valueMinor] on [today].
VehicleMeta vehicleWithAnchor(VehicleMeta m, int valueMinor, CalDate today) =>
    VehicleMeta(
      make: m.make,
      model: m.model,
      year: m.year,
      purchasePriceMinor: m.purchasePriceMinor,
      purchasedOn: m.purchasedOn,
      depreciation: m.depreciation,
      yearlyRatePct: m.yearlyRatePct,
      anchorValueMinor: valueMinor,
      anchorOn: today,
      registration: m.registration,
      loanId: m.loanId,
      policyId: m.policyId,
    );

/// The plate with all but its last two characters hidden.
String maskedRegistration(String reg) {
  final r = reg.replaceAll(RegExp(r'\s'), '');
  if (r.isEmpty) return '';
  if (r.length <= 3) return '•••• ${r.substring(r.length - 1)}';
  return '•••• ${r.substring(r.length - 2)}';
}
