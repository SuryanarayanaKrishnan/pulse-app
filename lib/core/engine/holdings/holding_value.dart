/// One entry point for valuing a rule-based manual holding. Each kind's maths
/// lives in its own file so the features can be built side by side.
library;

import '../dates.dart';
import 'bonds.dart';
import 'deposits.dart';
import 'depreciation.dart';
import 'holding_meta.dart';
import 'retirement.dart';

export 'holding_meta.dart';

/// [h]'s value on [on] in its own currency, or null when it has no usable
/// details (the typed value is used instead). Never negative.
int? holdingValueMinor(ManualHolding h, CalDate on, {double? gold24PerGram}) {
  final v = switch (h.kind) {
    VehicleMeta.kind => _or(h.vehicle, (m) => vehicleValueMinor(m, on)),
    DepositMeta.kind => _or(h.deposit, (m) => depositValueMinor(m, on)),
    BondMeta.kind => _or(
      h.bond,
      (m) => bondValueMinor(m, on, gold24PerGram: gold24PerGram),
    ),
    RetirementMeta.kind => _or(
      h.retirement,
      (m) => retirementValueMinor(m, on),
    ),
    _ => null,
  };
  return v == null ? null : (v < 0 ? 0 : v);
}

int? _or<T>(T? meta, int? Function(T) f) => meta == null ? null : f(meta);
