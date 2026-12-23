import 'dart:convert';

import '../../entitlement/entitlement.dart';
import '../billing_contracts.dart';
import '../products.dart';
import 'verify_outcome.dart';

/// Which App Store environments a build accepts.
///
/// * `Production`: always.
/// * `Sandbox`: TestFlight builds, App Review and sandbox testers. These are
///   release builds, so a release build must accept Sandbox or App Review
///   can't buy Plus and the app is rejected. Only accounts the developer
///   creates in App Store Connect can buy in the sandbox, so this doesn't
///   open Plus to the public. Controlled by [allowSandbox].
/// * `Xcode`: a local StoreKit configuration file run from Xcode. Signed by
///   a local test certificate, so only debug and profile builds accept it.
class AppleEnvironmentPolicy {
  const AppleEnvironmentPolicy({
    required this.releaseBuild,
    this.allowSandbox = true,
  });

  final bool releaseBuild;
  final bool allowSandbox;

  bool accepts(String environment) => switch (environment) {
    'Production' => true,
    'Sandbox' => allowSandbox || !releaseBuild,
    'Xcode' => !releaseBuild,
    _ => false,
  };
}

/// Decodes the payload of a StoreKit 2 signed transaction (compact JWS).
///
/// Only decodes: Apple's ES256 signature and x5c chain are checked by
/// StoreKit on the phone before it reports a transaction as verified (see
/// `StorePurchaseVerifier`). Returns null when it isn't a JWS whose header
/// says ES256 with an x5c chain and whose payload is a JSON object.
Map<String, Object?>? decodeAppleJwsPayload(String jws) {
  final parts = jws.trim().split('.');
  if (parts.length != 3 || parts.any((p) => p.isEmpty)) return null;
  final header = _decodeSegment(parts[0]);
  if (header == null) return null;
  if (header['alg'] != 'ES256') return null;
  final x5c = header['x5c'];
  if (x5c is! List || x5c.isEmpty) return null;
  return _decodeSegment(parts[1]);
}

Map<String, Object?>? _decodeSegment(String segment) {
  try {
    final bytes = base64Url.decode(base64Url.normalize(segment));
    final value = jsonDecode(utf8.decode(bytes));
    return value is Map<String, Object?> ? value : null;
  } on FormatException {
    return null;
  }
}

/// Checks a decoded StoreKit 2 transaction (`JWSTransactionDecodedPayload`)
/// for this app. Pure: no StoreKit or network calls.
///
/// [expectedProductId] and [expectedTransactionId] are what the plugin
/// reported for the purchase; when given they must match the signed data.
VerifyOutcome checkAppleTransaction(
  Map<String, Object?> payload, {
  required String bundleId,
  required AppleEnvironmentPolicy environment,
  String? expectedProductId,
  String? expectedTransactionId,
}) {
  final bundle = payload['bundleId'];
  final productId = payload['productId'];
  final transactionId = payload['transactionId'];
  final env = payload['environment'];
  if (bundle is! String || productId is! String || env is! String) {
    return const VerifyOutcome.rejected(VerifyRejection.malformed);
  }
  if (bundle != bundleId) {
    return const VerifyOutcome.rejected(VerifyRejection.wrongApp);
  }
  if (!PlusProducts.all.contains(productId)) {
    return const VerifyOutcome.rejected(VerifyRejection.unknownProduct);
  }
  final type = payload['type'];
  if (type != null && type != 'Auto-Renewable Subscription') {
    return const VerifyOutcome.rejected(VerifyRejection.notSubscription);
  }
  if (expectedProductId != null && expectedProductId != productId) {
    return const VerifyOutcome.rejected(VerifyRejection.mismatch);
  }
  if (expectedTransactionId != null &&
      _asId(transactionId) != expectedTransactionId) {
    return const VerifyOutcome.rejected(VerifyRejection.mismatch);
  }
  if (!environment.accepts(env)) {
    return const VerifyOutcome.rejected(VerifyRejection.environmentNotAllowed);
  }

  final expiresMs = payload['expiresDate'];
  // An auto-renewable subscription always carries an expiry.
  if (expiresMs is! num) {
    return const VerifyOutcome.rejected(VerifyRejection.malformed);
  }
  final purchaseMs = payload['purchaseDate'];
  final revokedMs = payload['revocationDate'];

  // offerType 1 is an introductory offer; our only one is a free trial.
  // offerDiscountType (FREE_TRIAL, PAY_AS_YOU_GO, PAY_UP_FRONT) arrived in
  // 2024; when it is missing, an introductory offer here is the trial.
  final offerType = payload['offerType'];
  final discount = payload['offerDiscountType'];
  final inTrial =
      offerType == 1 && (discount == null || discount == 'FREE_TRIAL');

  return VerifyOutcome.verified(
    VerifiedPurchase(
      productId: productId,
      source: EntitlementSource.appStore,
      purchasedAt: purchaseMs is num ? _utc(purchaseMs) : null,
      expiresAt: _utc(expiresMs),
      // Whether it renews lives in the renewal info, not the transaction;
      // the subscription status read (#654) refines it.
      willRenew: revokedMs == null,
      inTrial: inTrial,
      revoked: revokedMs != null,
    ),
  );
}

String? _asId(Object? v) => switch (v) {
  final String s => s,
  final num n => n.toInt().toString(),
  _ => null,
};

DateTime _utc(num ms) =>
    DateTime.fromMillisecondsSinceEpoch(ms.toInt(), isUtc: true);
