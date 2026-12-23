import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:in_app_purchase_platform_interface/in_app_purchase_platform_interface.dart';
import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart';
import 'package:in_app_purchase_storekit/store_kit_2_wrappers.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'billing_contracts.dart';
import 'verify/apple_transaction_check.dart';
import 'verify/play_purchase_check.dart';
import 'verify/rsa_pkcs1.dart';
import 'verify/verify_outcome.dart';

export 'verify/apple_transaction_check.dart'
    show AppleEnvironmentPolicy, checkAppleTransaction, decodeAppleJwsPayload;
export 'verify/play_purchase_check.dart'
    show checkPlayPurchase, estimatePlayExpiry;
export 'verify/rsa_pkcs1.dart'
    show RsaPublicKey, constantTimeEquals, verifyPkcs1Sha1;
export 'verify/verify_outcome.dart';

/// The app id the stores sign purchases for, unless the platform says
/// otherwise (iOS bundle id and Android application id are both this).
const defaultPulseAppId = 'com.pulse.pulse';

/// The Play licence public key compiled into a store build:
/// `--dart-define=PLAY_LICENSE_PUBLIC_KEY=<base64>` (Play Console > the app >
/// Monetization setup > Licensing). Public by design, but it only exists
/// once the app is made in Play Console. Empty means Play purchases never
/// unlock.
const compiledPlayLicenseKey = String.fromEnvironment(
  'PLAY_LICENSE_PUBLIC_KEY',
);

/// StoreKit 2 transactions StoreKit itself verified, by transaction id,
/// with their signed JWS. StoreKit drops transactions whose Apple signature
/// fails from `Transaction.unfinished` and `Transaction.currentEntitlements`,
/// and the plugin passes on only `.verified` results from both.
typedef AppleVerifiedTransactions = Future<Map<String, String>> Function();

Future<Map<String, String>> storeKitVerifiedTransactions() async {
  final out = <String, String>{};
  final lists = await Future.wait([
    SK2Transaction.unfinishedTransactions(),
    SK2Transaction.currentEntitlements(),
  ]);
  for (final list in lists) {
    for (final t in list) {
      final jws = t.receiptData;
      if (jws != null && jws.isNotEmpty) out[t.id] = jws;
    }
  }
  return out;
}

Future<String> _platformAppId() async {
  try {
    final id = (await PackageInfo.fromPlatform()).packageName;
    return id.isEmpty ? defaultPulseAppId : id;
  } catch (_) {
    return defaultPulseAppId;
  }
}

/// Checks App Store and Google Play purchases on the phone (#653).
///
/// **iOS (StoreKit 2).** The plugin gives an `SK2PurchaseDetails` whose
/// `serverVerificationData` is the transaction's JWS. StoreKit checks
/// Apple's signature on the phone, but the plugin's purchase call passes a
/// just-bought transaction on as purchased even when StoreKit marked it
/// unverified. So this verifier does not trust the purchase's own data: it
/// looks the transaction id up in StoreKit's verified lists
/// ([AppleVerifiedTransactions]) and checks that verified JWS: bundle id,
/// product, environment, expiry, revocation and trial. Apple's x5c chain is
/// not re-checked in Dart (no package in the app can do it robustly);
/// StoreKit's check is relied on. StoreKit 1 receipts are not accepted.
///
/// **Android (Google Play).** RSA PKCS#1 v1.5 with SHA-1 over the exact
/// purchase JSON, against the Play licence key, then package name, product,
/// purchase token and purchase state. `expiresAt` is an estimate (see
/// [estimatePlayExpiry]).
///
/// Returns null for anything it can't trust; null never unlocks Plus and is
/// never acknowledged. A non-null result can still be revoked or expired:
/// check [VerifiedPurchaseEntitles.entitlesAt].
class StorePurchaseVerifier implements PurchaseVerifier {
  StorePurchaseVerifier({
    Future<String> Function()? appId,
    String playLicenseKey = compiledPlayLicenseKey,
    AppleVerifiedTransactions? appleVerifiedTransactions,
    this.allowSandbox = true,
    bool? releaseBuild,
    DateTime Function()? clock,
    this.onRejected,
  }) : _appIdOf = appId ?? _platformAppId,
       _playKeyText = playLicenseKey,
       _appleVerified =
           appleVerifiedTransactions ?? storeKitVerifiedTransactions,
       releaseBuild = releaseBuild ?? kReleaseMode,
       _clock = clock ?? DateTime.now;

  /// Accept App Store `Sandbox` purchases in a release build. Keep true:
  /// TestFlight and App Review buy in the sandbox with release builds, and
  /// only testers the developer creates can use the sandbox. Debug and
  /// profile builds always accept it.
  final bool allowSandbox;

  /// Release builds refuse `Xcode` (local StoreKit file) transactions.
  final bool releaseBuild;

  /// Told why a purchase was refused (reason only, no purchase data).
  final void Function(VerifyRejection reason)? onRejected;

  final Future<String> Function() _appIdOf;
  final String _playKeyText;
  final AppleVerifiedTransactions _appleVerified;
  final DateTime Function() _clock;

  String? _appId;
  bool _keyParsed = false;
  RsaPublicKey? _playKey;
  static bool _loggedNoKey = false;

  /// The reason the last [verify] returned null; null after a success.
  VerifyRejection? lastRejection;

  AppleEnvironmentPolicy get _environment => AppleEnvironmentPolicy(
    releaseBuild: releaseBuild,
    allowSandbox: allowSandbox,
  );

  Future<String> _resolveAppId() async => _appId ??= await _appIdOf();

  RsaPublicKey? get _key {
    if (!_keyParsed) {
      _keyParsed = true;
      _playKey = RsaPublicKey.fromBase64Spki(_playKeyText);
      if (_playKey == null && !_loggedNoKey) {
        _loggedNoKey = true;
        debugPrint(
          _playKeyText.trim().isEmpty
              ? 'Billing: no PLAY_LICENSE_PUBLIC_KEY in this build; '
                    'Google Play purchases will not unlock Plus.'
              : 'Billing: PLAY_LICENSE_PUBLIC_KEY is not a valid RSA key; '
                    'Google Play purchases will not unlock Plus.',
        );
      }
    }
    return _playKey;
  }

  @override
  Future<VerifiedPurchase?> verify(PurchaseDetails purchase) async {
    final VerifyOutcome outcome;
    try {
      outcome = await check(purchase);
    } catch (e) {
      // A store lookup failing is not proof: refuse, and let the next
      // store query try again.
      return _reject(VerifyRejection.notVerifiedByStore);
    }
    if (outcome.purchase case final p?) {
      lastRejection = null;
      return p;
    }
    return _reject(outcome.rejection!);
  }

  VerifiedPurchase? _reject(VerifyRejection reason) {
    lastRejection = reason;
    onRejected?.call(reason);
    if (!releaseBuild) debugPrint('Billing: purchase refused (${reason.name})');
    return null;
  }

  /// [verify] with the reason kept. Exposed for tests and diagnostics.
  Future<VerifyOutcome> check(PurchaseDetails purchase) async {
    switch (purchase.status) {
      case PurchaseStatus.purchased:
      case PurchaseStatus.restored:
        break;
      case PurchaseStatus.pending:
        return const VerifyOutcome.rejected(VerifyRejection.pending);
      case PurchaseStatus.error:
      case PurchaseStatus.canceled:
        return const VerifyOutcome.rejected(VerifyRejection.notPurchased);
    }
    if (purchase is SK2PurchaseDetails) return _checkApple(purchase);
    if (purchase is GooglePlayPurchaseDetails) return _checkPlay(purchase);
    return const VerifyOutcome.rejected(VerifyRejection.unsupported);
  }

  Future<VerifyOutcome> _checkApple(SK2PurchaseDetails purchase) async {
    final id = purchase.purchaseID;
    if (id == null || id.isEmpty) {
      return const VerifyOutcome.rejected(VerifyRejection.malformed);
    }
    final ownPayload = decodeAppleJwsPayload(
      purchase.verificationData.serverVerificationData,
    );
    if (ownPayload == null) {
      return const VerifyOutcome.rejected(VerifyRejection.malformed);
    }
    final verifiedJws = (await _appleVerified())[id];
    if (verifiedJws == null) {
      return const VerifyOutcome.rejected(VerifyRejection.notVerifiedByStore);
    }
    final payload = decodeAppleJwsPayload(verifiedJws);
    if (payload == null) {
      return const VerifyOutcome.rejected(VerifyRejection.malformed);
    }
    return checkAppleTransaction(
      payload,
      bundleId: await _resolveAppId(),
      environment: _environment,
      expectedProductId: purchase.productID,
      expectedTransactionId: id,
    );
  }

  Future<VerifyOutcome> _checkPlay(GooglePlayPurchaseDetails purchase) async {
    final wrapper = purchase.billingClientPurchase;
    switch (wrapper.purchaseState) {
      case PurchaseStateWrapper.purchased:
        break;
      case PurchaseStateWrapper.pending:
        return const VerifyOutcome.rejected(VerifyRejection.pending);
      case PurchaseStateWrapper.unspecified_state:
        return const VerifyOutcome.rejected(VerifyRejection.notPurchased);
    }
    return checkPlayPurchase(
      originalJson: purchase.verificationData.localVerificationData,
      signature: wrapper.signature,
      key: _key,
      packageName: await _resolveAppId(),
      now: _clock(),
      productId: purchase.productID,
      purchaseToken: purchase.verificationData.serverVerificationData,
    );
  }

  @visibleForTesting
  static void resetLogOnce() => _loggedNoKey = false;
}

/// The verifier a store build uses. Building it touches no store.
final purchaseVerifierProvider = Provider<PurchaseVerifier>(
  (ref) => StorePurchaseVerifier(),
);
