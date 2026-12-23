import 'package:in_app_purchase_platform_interface/in_app_purchase_platform_interface.dart';

import '../entitlement/entitlement.dart';

/// Shared types for the billing pieces (#648). Each piece implements one of
/// these; [StoreEntitlementService] wires them together.

// ---------------------------------------------------------------------------
// Purchase outcomes (#650). `EntitlementController.purchase` rethrows these
// so the paywall can show the right state.

/// The person closed the store sheet. Not an error: no banner.
class PurchaseCancelled implements Exception {
  const PurchaseCancelled();
}

/// The store accepted the order but payment is waiting (Ask to Buy, a slow
/// card, a Play pending payment). Plus unlocks later through `changes`.
class PurchasePending implements Exception {
  const PurchasePending();
}

/// The purchase failed. [message] is plain words for the person.
class PurchaseFailed implements Exception {
  const PurchaseFailed(this.message);
  final String message;
  @override
  String toString() => 'PurchaseFailed: $message';
}

// ---------------------------------------------------------------------------
// Verification (#653).

/// What a checked purchase proves. Only a [VerifiedPurchase] may unlock Plus.
class VerifiedPurchase {
  const VerifiedPurchase({
    required this.productId,
    required this.source,
    this.purchasedAt,
    this.expiresAt,
    this.willRenew = true,
    this.inTrial = false,
    this.inGracePeriod = false,
    this.revoked = false,
  });

  final String productId;
  final EntitlementSource source;
  final DateTime? purchasedAt;
  final DateTime? expiresAt;
  final bool willRenew;
  final bool inTrial;
  final bool inGracePeriod;

  /// Refunded or revoked by the store.
  final bool revoked;
}

abstract class PurchaseVerifier {
  /// Checks [purchase]. Returns null when it can't be trusted (bad signature,
  /// wrong app, unknown product); a null result never unlocks Plus and is
  /// never acknowledged.
  Future<VerifiedPurchase?> verify(PurchaseDetails purchase);
}

// ---------------------------------------------------------------------------
// Cache (#651).

/// The last verified store answer, kept on the phone.
class CachedEntitlement {
  const CachedEntitlement({
    required this.productId,
    required this.source,
    required this.lastVerifiedAt,
    this.expiresAt,
    this.willRenew = false,
    this.inTrial = false,
    this.inGracePeriod = false,
  });

  final String productId;
  final EntitlementSource source;
  final DateTime lastVerifiedAt;
  final DateTime? expiresAt;
  final bool willRenew;
  final bool inTrial;
  final bool inGracePeriod;
}

abstract class EntitlementCache {
  Future<CachedEntitlement?> read();
  Future<void> write(CachedEntitlement value);
  Future<void> clear();
}

/// Keeps nothing past the app's life. The default until #651's secure cache.
class MemoryEntitlementCache implements EntitlementCache {
  CachedEntitlement? _value;
  @override
  Future<CachedEntitlement?> read() async => _value;
  @override
  Future<void> write(CachedEntitlement value) async => _value = value;
  @override
  Future<void> clear() async => _value = null;
}
