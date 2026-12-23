import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_platform_interface/in_app_purchase_platform_interface.dart';

import '../entitlement/entitlement.dart';
import 'products.dart';

/// The platform the store plugin talks to. Creating [InAppPurchase.instance]
/// registers the App Store or Google Play implementation (on Android this
/// also opens the billing connection), so it only runs in a store build, on
/// first use.
InAppPurchasePlatform defaultStorePlatform() {
  InAppPurchase.instance;
  return InAppPurchasePlatform.instance;
}

/// Tests replace the store with a fake here.
final storePlatformProvider = Provider<InAppPurchasePlatform Function()>(
  (ref) => defaultStorePlatform,
);

/// Plus sold through the App Store and Google Play (#648).
///
/// Only built when the build was made with `PULSE_BILLING=store`
/// ([entitlementServiceProvider]). Nothing touches the store until the first
/// call, so constructing this has no side effects.
///
/// Built in steps: products and prices here (#649); the purchase flow
/// (#650), the offline cache (#651), verification (#653) and the
/// subscription lifecycle (#654) land on top.
class StoreEntitlementService implements EntitlementService {
  StoreEntitlementService({InAppPurchasePlatform Function()? platform})
    : _platformOf = platform ?? defaultStorePlatform;

  final InAppPurchasePlatform Function() _platformOf;
  InAppPurchasePlatform? _platform;
  InAppPurchasePlatform get _store => _platform ??= _platformOf();

  final _changes = StreamController<Entitlement>.broadcast();

  /// Store products by id, from the last [offers] call.
  final Map<String, ProductDetails> _products = {};

  @override
  Stream<Entitlement> get changes => _changes.stream;

  @override
  Future<Entitlement> load() async => const Entitlement.free();

  @override
  Future<List<PlusOffer>> offers() async {
    if (!await _store.isAvailable()) return const [];
    final res = await _store.queryProductDetails(PlusProducts.all);
    final byId = <String, ProductDetails>{};
    for (final p in res.productDetails) {
      // Google Play lists one entry per offer of a subscription; the first
      // is the base plan, which is the price we show.
      byId.putIfAbsent(p.id, () => p);
    }
    _products
      ..clear()
      ..addAll(byId);
    return [
      for (final id in PlusProducts.ordered)
        if (byId[id] case final p?)
          PlusOffer(
            id,
            PlusProducts.title(id),
            0,
            PlusProducts.period(id),
            priceLabel: p.price,
            rawPrice: p.rawPrice,
            currencyCode: p.currencyCode,
          ),
    ];
  }

  @override
  Future<Entitlement> purchase(PlusOffer offer) =>
      throw StateError('Store purchases are built in #650.');

  @override
  Future<Entitlement> restore() => load();

  /// The store owns cancelling: the person cancels in their App Store or
  /// Google Play settings. Here we only read the plan again.
  @override
  Future<Entitlement> cancel() => load();

  Future<void> dispose() => _changes.close();
}
