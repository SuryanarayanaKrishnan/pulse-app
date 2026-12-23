import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:pulse/core/entitlement/entitlement.dart';

/// A plan that is what the test says, switchable mid-test (#576). Purchase
/// and cancel change it at once, like the beta billing without its delay.
class FixedEntitlementService implements EntitlementService {
  FixedEntitlementService(this.plan);
  Plan plan;

  Entitlement get _now => plan == Plan.plus
      ? const Entitlement(Plan.plus, offerId: 'plus-yearly')
      : const Entitlement.free();

  @override
  Future<Entitlement> load() async => _now;

  @override
  Future<Entitlement> purchase(PlusOffer offer) async {
    plan = Plan.plus;
    return _now;
  }

  @override
  Future<Entitlement> cancel() async {
    plan = Plan.free;
    return _now;
  }

  @override
  Future<Entitlement> restore() async => _now;

  @override
  Future<List<PlusOffer>> offers() async => plusOffers;

  @override
  Stream<Entitlement> get changes => const Stream.empty();
}

/// The override that puts a test on Plus: every Gmail part is read.
Override plusPlan() => entitlementServiceProvider.overrideWithValue(
  FixedEntitlementService(Plan.plus),
);
