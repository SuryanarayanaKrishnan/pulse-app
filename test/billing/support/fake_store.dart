import 'dart:async';

import 'package:in_app_purchase_platform_interface/in_app_purchase_platform_interface.dart';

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

  void _touch() {
    calls++;
    if (failOnUse) throw StateError('The store was touched');
  }

  /// Pushes purchase updates as the store would.
  void emit(List<PurchaseDetails> update) => purchases.add(update);

  @override
  Stream<List<PurchaseDetails>> get purchaseStream {
    _touch();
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
    bought.add(purchaseParam);
    return buyStarts;
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {
    _touch();
    completed.add(purchase);
  }

  @override
  Future<void> restorePurchases({String? applicationUserName}) async {
    _touch();
    restores++;
    onRestore?.call();
  }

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
