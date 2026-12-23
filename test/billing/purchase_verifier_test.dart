import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:in_app_purchase_platform_interface/in_app_purchase_platform_interface.dart';
import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart';
import 'package:pulse/core/billing/billing_contracts.dart';
import 'package:pulse/core/billing/products.dart';
import 'package:pulse/core/billing/purchase_verifier_impl.dart';
import 'package:pulse/core/billing/secure_entitlement_cache.dart';
import 'package:pulse/core/billing/store_entitlement_service.dart';
import 'package:pulse/core/entitlement/entitlement.dart';

// Fixtures: see test/billing/fixtures/README.md. Every key and purchase is
// a throwaway made for these tests.
const _fx = 'test/billing/fixtures';
String _read(String path) => File('$_fx/$path').readAsStringSync();
String _json(String name) => _read('play/$name.json');
String _sig(String name) => _read('play/$name.sig').trim();

final _testKeyText = _read('TEST_ONLY_play_public_key.b64').trim();
final _otherKeyText = _read('TEST_ONLY_other_public_key.b64').trim();
final _testKey = RsaPublicKey.fromBase64Spki(_testKeyText)!;
final _otherKey = RsaPublicKey.fromBase64Spki(_otherKeyText)!;

/// 2025-12-23T00:00:00Z, the purchase time in every Play fixture.
final _bought = DateTime.utc(2025, 12, 23);
const _pkg = 'com.pulse.pulse';

Map<String, Object?> _applePayload([Map<String, Object?> changes = const {}]) {
  final base = jsonDecode(
    _read('apple/transaction_yearly_trial.json'),
  ) as Map<String, Object?>;
  final out = {...base, ...changes};
  out.removeWhere((_, v) => v == _remove);
  return out;
}

/// Marks a field to drop in [_applePayload].
const _remove = Object();

String _b64url(Object json) =>
    base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');

/// An unsigned compact JWS shaped like StoreKit's. StoreKit checks Apple's
/// signature on the phone; these tests cover what happens after.
String _jws(
  Map<String, Object?> payload, {
  Map<String, Object?> header = const {
    'alg': 'ES256',
    'x5c': ['TEST-ONLY-LEAF', 'TEST-ONLY-INTERMEDIATE', 'TEST-ONLY-ROOT'],
  },
}) => '${_b64url(header)}.${_b64url(payload)}.VEVTVC1PTkxZLVNJR05BVFVSRQ';

const _prod = AppleEnvironmentPolicy(releaseBuild: true);

VerifyOutcome _apple(
  Map<String, Object?> payload, {
  AppleEnvironmentPolicy env = _prod,
  String bundle = _pkg,
  String? product,
  String? transaction,
}) => checkAppleTransaction(
  payload,
  bundleId: bundle,
  environment: env,
  expectedProductId: product,
  expectedTransactionId: transaction,
);

VerifyOutcome _play(
  String json,
  String sig, {
  RsaPublicKey? key,
  bool noKey = false,
  String pkg = _pkg,
  DateTime? now,
  String? product,
  String? token,
}) => checkPlayPurchase(
  originalJson: json,
  signature: sig,
  key: noKey ? null : (key ?? _testKey),
  packageName: pkg,
  now: now ?? DateTime.utc(2026, 1, 10),
  productId: product,
  purchaseToken: token,
);

SK2PurchaseDetails _sk2({
  String? id = '2000000812345678',
  String productId = PlusProducts.yearly,
  String? jws,
  PurchaseStatus status = PurchaseStatus.purchased,
}) => SK2PurchaseDetails(
  productID: productId,
  purchaseID: id,
  verificationData: PurchaseVerificationData(
    localVerificationData: '{}',
    serverVerificationData: jws ?? _jws(_applePayload()),
    source: 'app_store',
  ),
  transactionDate: '1766448000000',
  status: status,
);

GooglePlayPurchaseDetails _gp(
  String name, {
  String? json,
  String? sig,
  PurchaseStateWrapper state = PurchaseStateWrapper.purchased,
  PurchaseStatus status = PurchaseStatus.purchased,
  String productId = PlusProducts.yearly,
}) {
  final body = json ?? _json(name);
  final decoded = jsonDecode(_json(name));
  final token = decoded is Map ? decoded['purchaseToken'] as String? : null;
  final wrapper = PurchaseWrapper(
    orderId: 'GPA.TEST',
    packageName: _pkg,
    purchaseTime: _bought.millisecondsSinceEpoch,
    purchaseToken: token ?? '',
    signature: sig ?? _sig(name),
    products: [productId],
    isAutoRenewing: true,
    originalJson: body,
    isAcknowledged: false,
    purchaseState: state,
  );
  return GooglePlayPurchaseDetails(
    purchaseID: 'GPA.TEST',
    productID: productId,
    verificationData: PurchaseVerificationData(
      localVerificationData: body,
      serverVerificationData: token ?? '',
      source: 'google_play',
    ),
    transactionDate: '${_bought.millisecondsSinceEpoch}',
    billingClientPurchase: wrapper,
    status: status,
  );
}

void main() {
  // The verifier logs refusals in debug builds; keep test output readable.
  final savedDebugPrint = debugPrint;
  setUpAll(() => debugPrint = (String? m, {int? wrapWidth}) {});
  tearDownAll(() => debugPrint = savedDebugPrint);

  group('RSA PKCS#1 v1.5 SHA-1 (Google Play signature)', () {
    final valid = utf8.encode(_json('valid_yearly'));
    List<int> sig(String s) => base64.decode(s);

    test('accepts the signature made by the matching key', () {
      expect(verifyPkcs1Sha1(_testKey, valid, sig(_sig('valid_yearly'))), true);
    });

    test('every signed fixture verifies against the test key', () {
      for (final f in Directory('$_fx/play').listSync()) {
        if (!f.path.endsWith('.json')) continue;
        final name = f.uri.pathSegments.last.replaceAll('.json', '');
        expect(
          verifyPkcs1Sha1(_testKey, utf8.encode(_json(name)), sig(_sig(name))),
          true,
          reason: name,
        );
      }
    });

    test('refuses a signature from another key', () {
      final other = sig(_read('play/valid_yearly.other_key.sig').trim());
      expect(verifyPkcs1Sha1(_testKey, valid, other), false);
      // ...which the other key does accept, so the fixture itself is sound.
      expect(verifyPkcs1Sha1(_otherKey, valid, other), true);
    });

    test('refuses SHA-256 signatures (Play signs with SHA-1)', () {
      final s256 = sig(_read('play/valid_yearly.sha256.sig').trim());
      expect(verifyPkcs1Sha1(_testKey, valid, s256), false);
    });

    test('refuses any change to the signed bytes', () {
      final good = sig(_sig('valid_yearly'));
      final text = _json('valid_yearly');
      for (final tampered in [
        text.replaceFirst('pulse_plus_yearly', 'pulse_plus_monthly'),
        text.replaceFirst('"autoRenewing":true', '"autoRenewing":false'),
        '$text ',
        text.replaceFirst('{', '{ '),
      ]) {
        expect(verifyPkcs1Sha1(_testKey, utf8.encode(tampered), good), false);
      }
    });

    test('refuses wrong-length, flipped and out-of-range signatures', () {
      final good = sig(_sig('valid_yearly'));
      expect(verifyPkcs1Sha1(_testKey, valid, good.sublist(1)), false);
      expect(verifyPkcs1Sha1(_testKey, valid, [0, ...good]), false);
      final flipped = [...good]..[100] ^= 0x01;
      expect(verifyPkcs1Sha1(_testKey, valid, flipped), false);
      expect(
        verifyPkcs1Sha1(_testKey, valid, List.filled(good.length, 0xff)),
        false,
      );
      expect(
        verifyPkcs1Sha1(_testKey, valid, List.filled(good.length, 0)),
        false,
      );
    });

    test('constant-time compare', () {
      expect(constantTimeEquals([1, 2, 3], [1, 2, 3]), true);
      expect(constantTimeEquals([1, 2, 3], [1, 2, 4]), false);
      expect(constantTimeEquals([1, 2], [1, 2, 3]), false);
    });
  });

  group('Play licence key parsing', () {
    test('reads a 2048-bit SubjectPublicKeyInfo', () {
      expect(_testKey.modulus.bitLength, 2048);
      expect(_testKey.exponent, BigInt.from(65537));
    });

    test('tolerates PEM armour and line breaks', () {
      final chunks = RegExp('.{1,64}')
          .allMatches(_testKeyText)
          .map((m) => m[0]);
      final pem =
          '-----BEGIN PUBLIC KEY-----\n${chunks.join('\n')}\n-----END PUBLIC KEY-----\n';
      expect(RsaPublicKey.fromBase64Spki(pem)?.modulus, _testKey.modulus);
    });

    test('refuses empty, junk, truncated and short keys', () {
      expect(RsaPublicKey.fromBase64Spki(''), isNull);
      expect(RsaPublicKey.fromBase64Spki('   '), isNull);
      expect(RsaPublicKey.fromBase64Spki('not base64 at all!'), isNull);
      expect(RsaPublicKey.fromBase64Spki(base64.encode([1, 2, 3])), isNull);
      final der = base64.decode(_testKeyText);
      expect(
        RsaPublicKey.fromBase64Spki(base64.encode(der.sublist(0, 100))),
        isNull,
      );
      expect(RsaPublicKey.fromBase64Spki(base64.encode([...der, 0])), isNull);
      final short = _read('TEST_ONLY_1024bit_public_key.b64').trim();
      expect(RsaPublicKey.fromBase64Spki(short), isNull);
      expect(RsaPublicKey.fromBase64Spki(short, minBits: 1024), isNotNull);
    });
  });

  group('Google Play purchase check', () {
    test('valid yearly purchase', () {
      final r = _play(_json('valid_yearly'), _sig('valid_yearly'));
      expect(r.isVerified, true, reason: '$r');
      final p = r.purchase!;
      expect(p.productId, PlusProducts.yearly);
      expect(p.source, EntitlementSource.play);
      expect(p.purchasedAt, _bought);
      expect(p.expiresAt, DateTime.utc(2026, 12, 23));
      expect(p.willRenew, true);
      expect(p.inTrial, false);
      expect(p.revoked, false);
      expect(p.entitlesAt(DateTime.utc(2026, 1, 10)), true);
    });

    test('cancelled monthly: still verified, will not renew', () {
      final r = _play(
        _json('valid_monthly_cancelled'),
        _sig('valid_monthly_cancelled'),
        product: PlusProducts.monthly,
      );
      expect(r.purchase!.willRenew, false);
      expect(r.purchase!.expiresAt, DateTime.utc(2026, 1, 23));
    });

    test('reads the productIds array form', () {
      final r = _play(_json('product_ids_array'), _sig('product_ids_array'));
      expect(r.purchase?.productId, PlusProducts.yearly);
    });

    test('bad signature (another key)', () {
      final r = _play(
        _json('valid_yearly'),
        _read('play/valid_yearly.other_key.sig').trim(),
      );
      expect(r.rejection, VerifyRejection.badSignature);
    });

    test('tampered JSON', () {
      final tampered = _json('valid_yearly')
          .replaceFirst('com.pulse.pulse', 'com.pulse.pulsf');
      expect(
        _play(tampered, _sig('valid_yearly')).rejection,
        VerifyRejection.badSignature,
      );
      final monthly = _json('valid_yearly')
          .replaceFirst('pulse_plus_yearly', 'pulse_plus_monthly');
      expect(
        _play(monthly, _sig('valid_yearly')).rejection,
        VerifyRejection.badSignature,
      );
    });

    test('signature that is not base64, or empty', () {
      expect(
        _play(_json('valid_yearly'), '***').rejection,
        VerifyRejection.badSignature,
      );
      expect(
        _play(_json('valid_yearly'), '').rejection,
        VerifyRejection.malformed,
      );
      expect(
        _play('', _sig('valid_yearly')).rejection,
        VerifyRejection.malformed,
      );
    });

    test('signed for another app', () {
      expect(
        _play(_json('wrong_package'), _sig('wrong_package')).rejection,
        VerifyRejection.wrongApp,
      );
      expect(
        _play(
          _json('valid_yearly'),
          _sig('valid_yearly'),
          pkg: 'com.pulse.pulse.dev',
        ).rejection,
        VerifyRejection.wrongApp,
      );
    });

    test('unknown product', () {
      expect(
        _play(_json('unknown_product'), _sig('unknown_product')).rejection,
        VerifyRejection.unknownProduct,
      );
    });

    test('pending payment', () {
      expect(
        _play(_json('pending'), _sig('pending')).rejection,
        VerifyRejection.pending,
      );
    });

    test('any other purchase state', () {
      expect(
        _play(_json('refunded_state'), _sig('refunded_state')).rejection,
        VerifyRejection.notPurchased,
      );
    });

    test('signed but malformed', () {
      expect(
        _play(_json('no_token'), _sig('no_token')).rejection,
        VerifyRejection.malformed,
      );
      expect(
        _play(_json('not_an_object'), _sig('not_an_object')).rejection,
        VerifyRejection.malformed,
      );
    });

    test('plugin data must match the signed JSON', () {
      expect(
        _play(
          _json('valid_yearly'),
          _sig('valid_yearly'),
          product: PlusProducts.monthly,
        ).rejection,
        VerifyRejection.mismatch,
      );
      expect(
        _play(
          _json('valid_yearly'),
          _sig('valid_yearly'),
          token: 'another-token',
        ).rejection,
        VerifyRejection.mismatch,
      );
      expect(
        _play(
          _json('valid_yearly'),
          _sig('valid_yearly'),
          token: 'test-token-yearly',
          product: PlusProducts.yearly,
        ).isVerified,
        true,
      );
    });

    test('no licence key: never verified', () {
      expect(
        _play(
          _json('valid_yearly'),
          _sig('valid_yearly'),
          noKey: true,
        ).rejection,
        VerifyRejection.noPublicKey,
      );
    });
  });

  group('Play expiry estimate', () {
    test('yearly: next anniversary after now', () {
      DateTime at(DateTime now) =>
          estimatePlayExpiry(_bought, PlusProducts.yearly, now);
      expect(
        at(DateTime.utc(2025, 12, 23, 0, 0, 1)),
        DateTime.utc(2026, 12, 23),
      );
      expect(at(DateTime.utc(2026, 12, 22)), DateTime.utc(2026, 12, 23));
      expect(at(DateTime.utc(2027, 6, 1)), DateTime.utc(2027, 12, 23));
      expect(at(DateTime.utc(2030, 12, 24)), DateTime.utc(2031, 12, 23));
    });

    test('a boundary reached exactly rolls to the next one', () {
      expect(
        estimatePlayExpiry(
          _bought,
          PlusProducts.yearly,
          DateTime.utc(2026, 12, 23),
        ),
        DateTime.utc(2027, 12, 23),
      );
    });

    test('monthly from the 31st falls back to the month end', () {
      final start = DateTime.utc(2026, 1, 31, 9, 30);
      DateTime at(DateTime now) =>
          estimatePlayExpiry(start, PlusProducts.monthly, now);
      expect(at(DateTime.utc(2026, 2, 10)), DateTime.utc(2026, 2, 28, 9, 30));
      expect(at(DateTime.utc(2026, 3, 1)), DateTime.utc(2026, 3, 31, 9, 30));
      expect(
        at(DateTime.utc(2026, 4, 30, 10)),
        DateTime.utc(2026, 5, 31, 9, 30),
      );
      expect(at(DateTime.utc(2028, 2, 1)), DateTime.utc(2028, 2, 29, 9, 30));
    });

    test('clock before the purchase gives the first period', () {
      expect(
        estimatePlayExpiry(
          _bought,
          PlusProducts.monthly,
          DateTime.utc(2025, 1, 1),
        ),
        DateTime.utc(2026, 1, 23),
      );
    });

    test('always after now', () {
      var now = DateTime.utc(2025, 12, 23);
      for (var i = 0; i < 800; i++) {
        now = now.add(const Duration(days: 1, hours: 7));
        for (final id in PlusProducts.all) {
          final end = estimatePlayExpiry(_bought, id, now);
          expect(end.isAfter(now), true, reason: '$id $now');
          final step = id == PlusProducts.monthly ? 32 : 367;
          expect(end.difference(now).inDays <= step, true, reason: '$id $now');
        }
      }
    });
  });

  group('App Store transaction check', () {
    test('valid trial purchase', () {
      final r = _apple(_applePayload());
      expect(r.isVerified, true, reason: '$r');
      final p = r.purchase!;
      expect(p.productId, PlusProducts.yearly);
      expect(p.source, EntitlementSource.appStore);
      expect(p.purchasedAt, DateTime.utc(2025, 12, 23));
      expect(p.expiresAt, DateTime.utc(2025, 12, 30));
      expect(p.inTrial, true);
      expect(p.revoked, false);
      expect(p.willRenew, true);
      expect(p.entitlesAt(DateTime.utc(2025, 12, 29)), true);
    });

    test('trial only for an introductory free trial', () {
      bool trial(Map<String, Object?> c) =>
          _apple(_applePayload(c)).purchase!.inTrial;
      expect(
        trial({'offerType': _remove, 'offerDiscountType': _remove}),
        false,
      );
      expect(trial({'offerDiscountType': 'PAY_AS_YOU_GO'}), false);
      expect(trial({'offerDiscountType': 'PAY_UP_FRONT'}), false);
      expect(trial({'offerType': 2}), false);
      expect(trial({'offerType': 3}), false);
      expect(trial({'offerDiscountType': _remove}), true);
    });

    test('wrong bundle id', () {
      expect(
        _apple(_applePayload({'bundleId': 'com.example.other'})).rejection,
        VerifyRejection.wrongApp,
      );
      expect(
        _apple(_applePayload(), bundle: 'com.pulse.pulse.dev').rejection,
        VerifyRejection.wrongApp,
      );
    });

    test('unknown product', () {
      expect(
        _apple(_applePayload({'productId': 'pulse_plus_lifetime'})).rejection,
        VerifyRejection.unknownProduct,
      );
    });

    test('not an auto-renewable subscription', () {
      expect(
        _apple(_applePayload({'type': 'Non-Consumable'})).rejection,
        VerifyRejection.notSubscription,
      );
    });

    test('revoked (refunded): verified but gives no Plus', () {
      final p = _apple(
        _applePayload({'revocationDate': 1766534400000, 'revocationReason': 0}),
      ).purchase!;
      expect(p.revoked, true);
      expect(p.willRenew, false);
      expect(p.entitlesAt(DateTime.utc(2025, 12, 24)), false);
    });

    test('expired: verified but gives no Plus', () {
      final p = _apple(_applePayload()).purchase!;
      expect(p.entitlesAt(DateTime.utc(2025, 12, 30)), false);
      expect(p.entitlesAt(DateTime.utc(2026, 3, 1)), false);
    });

    test('missing fields', () {
      for (final f in ['bundleId', 'productId', 'environment', 'expiresDate']) {
        expect(
          _apple(_applePayload({f: _remove})).rejection,
          VerifyRejection.malformed,
          reason: f,
        );
      }
    });

    test('plugin data must match the signed transaction', () {
      expect(
        _apple(_applePayload(), product: PlusProducts.monthly).rejection,
        VerifyRejection.mismatch,
      );
      expect(
        _apple(_applePayload(), transaction: '1').rejection,
        VerifyRejection.mismatch,
      );
      expect(
        _apple(_applePayload(), transaction: '2000000812345678').isVerified,
        true,
      );
      // Some encoders write the id as a number.
      expect(
        _apple(
          _applePayload({'transactionId': 2000000812345678}),
          transaction: '2000000812345678',
        ).isVerified,
        true,
      );
    });

    group('environments', () {
      bool ok(String env, AppleEnvironmentPolicy policy) =>
          _apple(_applePayload({'environment': env}), env: policy).isVerified;
      const release = AppleEnvironmentPolicy(releaseBuild: true);
      const releaseNoSandbox = AppleEnvironmentPolicy(
        releaseBuild: true,
        allowSandbox: false,
      );
      const debug = AppleEnvironmentPolicy(releaseBuild: false);
      const debugNoSandbox = AppleEnvironmentPolicy(
        releaseBuild: false,
        allowSandbox: false,
      );

      test('Production everywhere', () {
        for (final p in [release, releaseNoSandbox, debug, debugNoSandbox]) {
          expect(ok('Production', p), true);
        }
      });

      test('Sandbox: release only when allowed (TestFlight, App Review)', () {
        expect(ok('Sandbox', release), true);
        expect(ok('Sandbox', releaseNoSandbox), false);
        expect(
          _apple(
            _applePayload({'environment': 'Sandbox'}),
            env: releaseNoSandbox,
          ).rejection,
          VerifyRejection.environmentNotAllowed,
        );
        expect(ok('Sandbox', debug), true);
        expect(ok('Sandbox', debugNoSandbox), true);
      });

      test('Xcode (local StoreKit file): debug and profile only', () {
        expect(ok('Xcode', release), false);
        expect(ok('Xcode', releaseNoSandbox), false);
        expect(ok('Xcode', debug), true);
        expect(ok('Xcode', debugNoSandbox), true);
      });

      test('unknown environments never', () {
        for (final p in [release, debug]) {
          expect(ok('LocalTesting', p), false);
          expect(ok('production', p), false);
          expect(ok('', p), false);
        }
      });
    });
  });

  group('JWS decoding', () {
    test('decodes StoreKit-shaped JWS', () {
      expect(
        decodeAppleJwsPayload(_jws(_applePayload()))?['productId'],
        PlusProducts.yearly,
      );
    });

    test('refuses anything else', () {
      final good = _jws(_applePayload());
      final parts = good.split('.');
      expect(decodeAppleJwsPayload(''), isNull);
      expect(decodeAppleJwsPayload('a.b'), isNull);
      expect(decodeAppleJwsPayload('${parts[0]}.${parts[1]}.'), isNull);
      expect(decodeAppleJwsPayload('$good.x'), isNull);
      expect(decodeAppleJwsPayload('${parts[0]}.%%%.${parts[2]}'), isNull);
      expect(
        decodeAppleJwsPayload(
          _jws(
            _applePayload(),
            header: {
              'alg': 'none',
              'x5c': ['x'],
            },
          ),
        ),
        isNull,
      );
      expect(
        decodeAppleJwsPayload(_jws(_applePayload(), header: {'alg': 'ES256'})),
        isNull,
      );
      expect(
        decodeAppleJwsPayload(
          '${parts[0]}.${_b64url(['not', 'an', 'object'])}.${parts[2]}',
        ),
        isNull,
      );
    });
  });

  group('StorePurchaseVerifier', () {
    final verifiedJws = _jws(_applePayload());
    StorePurchaseVerifier apple({
      Map<String, String>? verified,
      bool release = false,
      bool allowSandbox = true,
      String appId = _pkg,
      List<VerifyRejection>? log,
      Object? lookupError,
    }) => StorePurchaseVerifier(
      appId: () async => appId,
      appleVerifiedTransactions: () async {
        if (lookupError != null) throw lookupError;
        return verified ?? {'2000000812345678': verifiedJws};
      },
      releaseBuild: release,
      allowSandbox: allowSandbox,
      onRejected: log?.add,
    );

    StorePurchaseVerifier play({String? key, List<VerifyRejection>? log}) =>
        StorePurchaseVerifier(
          appId: () async => _pkg,
          playLicenseKey: key ?? _testKeyText,
          appleVerifiedTransactions: () async =>
              throw StateError('StoreKit used on Android'),
          clock: () => DateTime.utc(2026, 1, 10),
          onRejected: log?.add,
        );

    group('iOS', () {
      test('purchase StoreKit verified', () async {
        final v = apple();
        final p = await v.verify(_sk2());
        expect(p?.productId, PlusProducts.yearly);
        expect(p?.source, EntitlementSource.appStore);
        expect(p?.inTrial, true);
        expect(v.lastRejection, isNull);
      });

      test('restored purchase', () async {
        expect(
          await apple().verify(_sk2(status: PurchaseStatus.restored)),
          isNotNull,
        );
      });

      test('transaction StoreKit did not verify never unlocks', () async {
        final log = <VerifyRejection>[];
        final v = apple(verified: {}, log: log);
        expect(await v.verify(_sk2()), isNull);
        expect(v.lastRejection, VerifyRejection.notVerifiedByStore);
        expect(log, [VerifyRejection.notVerifiedByStore]);
      });

      test(
        'decides on StoreKit\'s verified copy, not the purchase\'s',
        () async {
          // The purchase carries a JWS claiming a later expiry; StoreKit's
          // verified copy of the same transaction says otherwise.
          final forged = _jws(_applePayload({'expiresDate': 4102444800000}));
          final p = await apple().verify(_sk2(jws: forged));
          expect(p?.expiresAt, DateTime.utc(2025, 12, 30));

          final revoked = _jws(
            _applePayload({'revocationDate': 1766534400000}),
          );
          final r = await apple(verified: {'2000000812345678': revoked})
              .verify(_sk2());
          expect(r?.revoked, true);
        },
      );

      test('verified copy for a different product is refused', () async {
        final v = apple();
        expect(await v.verify(_sk2(productId: PlusProducts.monthly)), isNull);
        expect(v.lastRejection, VerifyRejection.mismatch);
      });

      test('pending, cancelled and failed', () async {
        final v = apple();
        expect(
          await v.verify(_sk2(status: PurchaseStatus.pending, id: null)),
          isNull,
        );
        expect(v.lastRejection, VerifyRejection.pending);
        expect(await v.verify(_sk2(status: PurchaseStatus.canceled)), isNull);
        expect(v.lastRejection, VerifyRejection.notPurchased);
        expect(await v.verify(_sk2(status: PurchaseStatus.error)), isNull);
        expect(v.lastRejection, VerifyRejection.notPurchased);
      });

      test('missing transaction id or JWS', () async {
        final v = apple();
        expect(await v.verify(_sk2(id: null)), isNull);
        expect(v.lastRejection, VerifyRejection.malformed);
        expect(await v.verify(_sk2(jws: '')), isNull);
        expect(v.lastRejection, VerifyRejection.malformed);
      });

      test('StoreKit lookup failing never unlocks', () async {
        final v = apple(lookupError: StateError('StoreKit unavailable'));
        expect(await v.verify(_sk2()), isNull);
        expect(v.lastRejection, VerifyRejection.notVerifiedByStore);
      });

      test('wrong bundle id at run time', () async {
        final v = apple(appId: 'com.pulse.pulse.dev');
        expect(await v.verify(_sk2()), isNull);
        expect(v.lastRejection, VerifyRejection.wrongApp);
      });

      test('reads the app id once', () async {
        var reads = 0;
        final v = StorePurchaseVerifier(
          appId: () async {
            reads++;
            return _pkg;
          },
          appleVerifiedTransactions: () async => {
            '2000000812345678': verifiedJws,
          },
        );
        await v.verify(_sk2());
        await v.verify(_sk2());
        expect(reads, 1);
      });

      test(
        'Sandbox in a release build: on by default, can be refused',
        () async {
          final sandbox = {
            '2000000812345678': _jws(_applePayload({'environment': 'Sandbox'})),
          };
          expect(
            await apple(verified: sandbox, release: true).verify(_sk2()),
            isNotNull,
          );
          final strict = apple(
            verified: sandbox,
            release: true,
            allowSandbox: false,
          );
          expect(await strict.verify(_sk2()), isNull);
          expect(strict.lastRejection, VerifyRejection.environmentNotAllowed);
        },
      );

      test('Xcode transactions: debug only', () async {
        final xcode = {
          '2000000812345678': _jws(_applePayload({'environment': 'Xcode'})),
        };
        expect(await apple(verified: xcode).verify(_sk2()), isNotNull);
        expect(
          await apple(verified: xcode, release: true).verify(_sk2()),
          isNull,
        );
      });

      test('release flag follows the build by default', () {
        expect(StorePurchaseVerifier().releaseBuild, kReleaseMode);
        expect(StorePurchaseVerifier().allowSandbox, true);
      });
    });

    group('Android', () {
      setUp(StorePurchaseVerifier.resetLogOnce);

      test('valid purchase', () async {
        final v = play();
        final p = await v.verify(_gp('valid_yearly'));
        expect(p?.productId, PlusProducts.yearly);
        expect(p?.source, EntitlementSource.play);
        expect(p?.willRenew, true);
        expect(p?.expiresAt, DateTime.utc(2026, 12, 23));
        expect(v.lastRejection, isNull);
      });

      test('restored purchase', () async {
        expect(
          await play().verify(
            _gp('valid_yearly', status: PurchaseStatus.restored),
          ),
          isNotNull,
        );
      });

      test('bad signature never unlocks', () async {
        final log = <VerifyRejection>[];
        final v = play(log: log);
        final p = await v.verify(
          _gp(
            'valid_yearly',
            sig: _read('play/valid_yearly.other_key.sig').trim(),
          ),
        );
        expect(p, isNull);
        expect(log, [VerifyRejection.badSignature]);
      });

      test('tampered JSON never unlocks', () async {
        final v = play();
        final tampered = _json('valid_yearly')
            .replaceFirst('"autoRenewing":true', '"autoRenewing":false');
        expect(await v.verify(_gp('valid_yearly', json: tampered)), isNull);
        expect(v.lastRejection, VerifyRejection.badSignature);
      });

      test('wrong package, unknown product', () async {
        final v = play();
        expect(await v.verify(_gp('wrong_package')), isNull);
        expect(v.lastRejection, VerifyRejection.wrongApp);
        expect(
          await v.verify(
            _gp('unknown_product', productId: 'pulse_plus_lifetime'),
          ),
          isNull,
        );
        expect(v.lastRejection, VerifyRejection.unknownProduct);
      });

      test('pending: by the plugin state and by the signed JSON', () async {
        final v = play();
        expect(
          await v.verify(
            _gp(
              'valid_yearly',
              state: PurchaseStateWrapper.pending,
              status: PurchaseStatus.pending,
            ),
          ),
          isNull,
        );
        expect(v.lastRejection, VerifyRejection.pending);
        expect(
          await v.verify(
            _gp('valid_yearly', state: PurchaseStateWrapper.pending),
          ),
          isNull,
        );
        expect(v.lastRejection, VerifyRejection.pending);
        expect(await v.verify(_gp('pending')), isNull);
        expect(v.lastRejection, VerifyRejection.pending);
        expect(
          await v.verify(
            _gp('valid_yearly', state: PurchaseStateWrapper.unspecified_state),
          ),
          isNull,
        );
        expect(v.lastRejection, VerifyRejection.notPurchased);
      });

      test('empty key: never unlocks, logged once', () async {
        final logs = <String?>[];
        final saved = debugPrint;
        debugPrint = (String? m, {int? wrapWidth}) => logs.add(m);
        try {
          for (final v in [play(key: ''), play(key: '  ')]) {
            expect(await v.verify(_gp('valid_yearly')), isNull);
            expect(await v.verify(_gp('valid_yearly')), isNull);
            expect(v.lastRejection, VerifyRejection.noPublicKey);
          }
        } finally {
          debugPrint = saved;
        }
        final keyLogs = logs.where(
          (m) => m!.contains('PLAY_LICENSE_PUBLIC_KEY'),
        );
        expect(keyLogs, hasLength(1));
        expect(logs.any((m) => m!.contains('GPA.')), false);
      });

      test('key that is not an RSA key: never unlocks', () async {
        final v = play(key: 'bm90IGEga2V5');
        expect(await v.verify(_gp('valid_yearly')), isNull);
        expect(v.lastRejection, VerifyRejection.noPublicKey);
      });

      test('another app\'s key: never unlocks', () async {
        final v = play(key: _otherKeyText);
        expect(await v.verify(_gp('valid_yearly')), isNull);
        expect(v.lastRejection, VerifyRejection.badSignature);
      });

      test('no key compiled into test builds', () {
        expect(compiledPlayLicenseKey, isEmpty);
      });
    });

    test('other purchase types are refused', () async {
      final v = apple();
      final plain = PurchaseDetails(
        productID: PlusProducts.yearly,
        verificationData: PurchaseVerificationData(
          localVerificationData: '',
          serverVerificationData: '',
          source: 'app_store',
        ),
        transactionDate: null,
        status: PurchaseStatus.purchased,
      );
      expect(await v.verify(plain), isNull);
      expect(v.lastRejection, VerifyRejection.unsupported);
    });

    test('a store build checks purchases with this verifier and keeps the '
        'plan in the secure cache', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(purchaseVerifierProvider), isA<StorePurchaseVerifier>());
      expect(c.read(entitlementCacheProvider), isA<SecureEntitlementCache>());
    });
  });

  test('VerifiedPurchase.entitlesAt', () {
    final now = DateTime.utc(2026, 1, 1);
    const base = VerifiedPurchase(
      productId: PlusProducts.yearly,
      source: EntitlementSource.play,
    );
    expect(base.entitlesAt(now), true);
    expect(
      VerifiedPurchase(
        productId: PlusProducts.yearly,
        source: EntitlementSource.play,
        expiresAt: now,
      ).entitlesAt(now),
      false,
    );
    expect(
      const VerifiedPurchase(
        productId: PlusProducts.yearly,
        source: EntitlementSource.play,
        revoked: true,
      ).entitlesAt(now),
      false,
    );
  });
}
