import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/local/holding_store.dart';
import 'package:pulse/data/local/insurance_store.dart';

import 'support.dart';

/// The real on-device holding store, with the app killed where [killer] says.
class KillingHoldingStore implements HoldingStore {
  KillingHoldingStore(this.inner, this.killer);
  final HoldingStore inner;
  final Killer killer;

  @override
  Future<List<ManualHolding>> holdings({String? kind}) =>
      inner.holdings(kind: kind);
  @override
  Future<ManualHolding> saveHolding(ManualHolding h) =>
      killer.write('saveHolding', () => inner.saveHolding(h));
  @override
  Future<void> deleteHolding(String id) =>
      killer.write('deleteHolding', () => inner.deleteHolding(id));
  @override
  Future<T> transaction<T>(Future<T> Function() run) => inner.transaction(run);
}

/// The real on-device insurance store, with the app killed where [killer]
/// says.
class KillingInsuranceStore implements InsuranceStore {
  KillingInsuranceStore(this.inner, this.killer);
  final InsuranceStore inner;
  final Killer killer;

  @override
  Future<List<InsurancePolicy>> policies() => inner.policies();
  @override
  Future<InsurancePolicy> savePolicy(InsurancePolicy p) =>
      killer.write('savePolicy', () => inner.savePolicy(p));
  @override
  Future<void> deletePolicy(String id) =>
      killer.write('deletePolicy', () => inner.deletePolicy(id));
  @override
  Future<List<InsuranceClaim>> claims({String? policyId}) =>
      inner.claims(policyId: policyId);
  @override
  Future<InsuranceClaim> saveClaim(InsuranceClaim c) =>
      killer.write('saveClaim', () => inner.saveClaim(c));
  @override
  Future<void> deleteClaim(String id) =>
      killer.write('deleteClaim', () => inner.deleteClaim(id));
  @override
  Future<T> transaction<T>(Future<T> Function() run) => inner.transaction(run);
}
