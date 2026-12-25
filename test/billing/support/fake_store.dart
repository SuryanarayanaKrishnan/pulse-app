import 'dart:async';

import 'package:in_app_purchase_platform_interface/in_app_purchase_platform_interface.dart';
import 'package:pulse/core/billing/billing_contracts.dart';
import 'package:pulse/core/entitlement/entitlement.dart';

/// A scriptable App Store / Google Play for billing tests (#649, #655).
///
/// Every call is counted, so a test can prove the beta build never touches
/// the store. [failOnUse] makes any call throw.
class FakeStorePlatform extends InAppPurchasePlatform {
  FakeStorePlatform({
    List<ProductDetails>? products,
    this.available = true,
    this.failOnUse = false,
  }) : products = products ?? [];

  List<ProductDetails> products;
  bool available;
  bool failOnUse;

  int calls = 0;
  final purchases = StreamController<List<PurchaseDetails>>.broadcast();
  final List<PurchaseParam> bought = [];
  final List<PurchaseDetails> completed = [];
  int restores = 0;

  /// What [buyNonConsumable] returns (false = the store refused to start).
  bool buyStarts = true;

  /// Called on [restorePurchases]; a test pushes restored purchases here.
  void Function()? onRestore;

  /// When set, [restorePurchases] sends this list on the stream with every
  /// item marked restored, as both stores do (Play sends an empty list when
  /// nothing is owned). Null sends nothing.
  List<PurchaseDetails>? restorable;

  /// When set, [restorePurchases] throws it (the store couldn't be reached).
  Object? restoreError;

  /// Called on [buyNonConsumable]; a test answers the purchase here.
  void Function(PurchaseParam param)? onBuy;

  /// When set, [buyNonConsumable] throws it.
  Object? buyError;

  /// When set, [completePurchase] throws it once and then clears itself.
  Object? completeErrorOnce;

  /// How many times the purchase stream was asked for.
  int streamReads = 0;

  void _touch() {
    calls++;
    if (failOnUse) throw StateError('The store was touched');
  }

  /// Pushes purchase updates as the store would.
  void emit(List<PurchaseDetails> update) => purchases.add(update);

  @override
  Stream<List<PurchaseDetails>> get purchaseStream {
    _touch();
    streamReads++;
    return purchases.stream;
  }

  @override
  Future<bool> isAvailable() async {
    _touch();
    return available;
  }

  @override
  Future<ProductDetailsResponse> queryProductDetails(
    Set<String> identifiers,
  ) async {
    _touch();
    final found = products.where((p) => identifiers.contains(p.id)).toList();
    final foundIds = found.map((p) => p.id).toSet();
    return ProductDetailsResponse(
      productDetails: found,
      notFoundIDs: identifiers.where((i) => !foundIds.contains(i)).toList(),
    );
  }

  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) async {
    _touch();
    if (buyError case final e?) throw e;
    bought.add(purchaseParam);
    onBuy?.call(purchaseParam);
    return buyStarts;
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {
    _touch();
    if (completeErrorOnce case final e?) {
      completeErrorOnce = null;
      throw e;
    }
    completed.add(purchase);
  }

  @override
  Future<void> restorePurchases({String? applicationUserName}) async {
    _touch();
    restores++;
    if (restoreError case final e?) throw e;
    onRestore?.call();
    if (restorable case final list?) {
      emit([for (final p in list) p..status = PurchaseStatus.restored]);
    }
  }

  /// How many times the purchase with order id [id] was completed.
  int completedCount(String id) =>
      completed.where((p) => p.purchaseID == id).length;

  @override
  Future<String> countryCode() async {
    _touch();
    return 'AE';
  }
}

ProductDetails fakeProduct(
  String id, {
  String price = 'AED 149.00',
  double rawPrice = 149,
  String currencyCode = 'AED',
}) => ProductDetails(
  id: id,
  title: id,
  description: id,
  price: price,
  rawPrice: rawPrice,
  currencyCode: currencyCode,
);

/// A store purchase update as the plugin delivers it. [pendingComplete]
/// mirrors the store asking for completion (an unacknowledged Play purchase,
/// an unfinished App Store transaction).
PurchaseDetails fakePurchase(
  String productId, {
  PurchaseStatus status = PurchaseStatus.purchased,
  String? id,
  bool pendingComplete = true,
  IAPError? error,
  String source = 'app_store',
  DateTime? at,
}) {
  final p = PurchaseDetails(
    purchaseID: id ?? 'order-$productId',
    productID: productId,
    verificationData: PurchaseVerificationData(
      localVerificationData: 'local-$productId',
      serverVerificationData: 'token-${id ?? productId}',
      source: source,
    ),
    transactionDate: (at ?? DateTime(2027, 1, 1)).millisecondsSinceEpoch
        .toString(),
    status: status,
  );
  p.pendingCompletePurchase = pendingComplete;
  p.error = error;
  return p;
}

/// A verifier whose answers a test scripts per purchase id (falling back to
/// per product id). A missing answer means "can't be trusted" (null).
class FakeVerifier implements PurchaseVerifier {
  final Map<String, VerifiedPurchase? Function()> byId = {};
  final Map<String, VerifiedPurchase? Function()> byProduct = {};
  final List<PurchaseDetails> asked = [];
  Object? throwError;

  /// Every purchase of [productId] verifies as this (unless [byId] says
  /// otherwise).
  void answer(String productId, VerifiedPurchase? Function() v) =>
      byProduct[productId] = v;

  @override
  Future<VerifiedPurchase?> verify(PurchaseDetails purchase) async {
    asked.add(purchase);
    if (throwError case final e?) throw e;
    final f = byId[purchase.purchaseID] ?? byProduct[purchase.productID];
    return f?.call();
  }
}

/// A checked purchase with sensible defaults for tests.
VerifiedPurchase verified(
  String productId, {
  DateTime? expiresAt,
  bool willRenew = true,
  bool inTrial = false,
  bool inGracePeriod = false,
  bool revoked = false,
  EntitlementSource source = EntitlementSource.appStore,
}) => VerifiedPurchase(
  productId: productId,
  source: source,
  purchasedAt: DateTime(2027, 1, 1),
  expiresAt: expiresAt,
  willRenew: willRenew,
  inTrial: inTrial,
  inGracePeriod: inGracePeriod,
  revoked: revoked,
);
