import '../billing_contracts.dart';

/// Why a purchase was not trusted. Logged by reason only: never the
/// purchase data, which can hold an order id or account token.
enum VerifyRejection {
  /// The purchase isn't in a purchased or restored state (cancelled, error).
  notPurchased,

  /// Payment is still waiting (Ask to Buy, Play pending payment).
  pending,

  /// The verification data is missing or isn't what the store sends.
  malformed,

  /// Google Play: the signature doesn't match the purchase JSON and the key.
  badSignature,

  /// Google Play: no licence public key compiled in, so nothing can unlock.
  noPublicKey,

  /// Signed for another app (bundle id or package name differs).
  wrongApp,

  /// Not one of the Plus products.
  unknownProduct,

  /// Not an auto-renewable subscription.
  notSubscription,

  /// The signed data names a different product or transaction than the
  /// purchase the plugin reported.
  mismatch,

  /// iOS: a StoreKit test environment this build doesn't accept.
  environmentNotAllowed,

  /// iOS: StoreKit didn't list the transaction as verified.
  notVerifiedByStore,

  /// A purchase type this verifier doesn't know (StoreKit 1 receipt, other
  /// platform).
  unsupported,
}

/// The result of a pure check: a [VerifiedPurchase] or a [VerifyRejection].
class VerifyOutcome {
  const VerifyOutcome.verified(VerifiedPurchase this.purchase)
    : rejection = null;
  const VerifyOutcome.rejected(VerifyRejection this.rejection)
    : purchase = null;

  final VerifiedPurchase? purchase;
  final VerifyRejection? rejection;

  bool get isVerified => purchase != null;

  @override
  String toString() => isVerified
      ? 'VerifyOutcome.verified(${purchase!.productId})'
      : 'VerifyOutcome.rejected(${rejection!.name})';
}

/// Whether a verified purchase gives Plus at [now].
///
/// A [VerifiedPurchase] proves the store record is genuine; it can still be
/// revoked (refunded) or past its paid period. Such purchases are still
/// completed with the store (finishing an old renewal is correct), but
/// they don't unlock Plus.
extension VerifiedPurchaseEntitles on VerifiedPurchase {
  bool entitlesAt(DateTime now) {
    if (revoked) return false;
    final end = expiresAt;
    return end == null || end.isAfter(now);
  }
}
