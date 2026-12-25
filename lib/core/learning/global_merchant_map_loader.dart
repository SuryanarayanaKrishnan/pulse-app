/// Loads the global merchant map from the app bundle, and stores a refreshed
/// copy (see `docs/LEARNING.md`).
library;

import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import '../../capture/kv_store.dart';
import '../env/env.dart';
import '../remote_config/signed_content.dart';
import 'global_merchant_map.dart';

/// Loads the bundled map and any refreshed copy stored on this phone.
///
/// A refreshed copy is a `{payload, signature}` envelope checked by
/// [verifier]: release builds accept only the key built into the app and
/// check the saved copy again on every start (docs/SIGNED_CONTENT.md).
class GlobalMerchantMapLoader {
  GlobalMerchantMapLoader({
    this.assetPath = 'assets/merchant_map.json',
    AssetBundle? bundle,
    this.kv,
    SignedContentVerifier? verifier,
  }) : _bundle = bundle ?? rootBundle,
       verifier =
           verifier ?? SignedContentVerifier(publicKeyB64: Env.configPublicKey);

  final String assetPath;
  final AssetBundle _bundle;
  final KvStore? kv;
  final SignedContentVerifier verifier;

  static const refreshedKey = 'learning.map.refreshed';
  static const refreshedSigKey = 'learning.map.refreshed.sig';

  /// The best map available: the bundled one, or a stored refreshed one with
  /// a higher version. Never throws; an unreadable asset gives
  /// [GlobalMerchantMap.empty] (categorisation just loses this step).
  Future<GlobalMerchantMap> load() async {
    var map = GlobalMerchantMap.empty;
    try {
      map = GlobalMerchantMap.parse(await _bundle.loadString(assetPath));
    } on Object {
      // Fall through with the empty map.
    }
    final kv = this.kv;
    if (kv != null) {
      try {
        final stored = await kv.read(refreshedKey);
        if (stored != null) {
          final payload = Map<String, Object?>.from(jsonDecode(stored) as Map);
          final sig = await kv.read(refreshedSigKey);
          if (await verifier.storedCopyIsTrusted(payload, sig)) {
            map = GlobalMerchantMap.newer(
              map,
              GlobalMerchantMap.fromJson(payload),
            );
          }
        }
      } on Object {
        // A bad stored copy is ignored.
      }
    }
    return map;
  }

  /// Offers a downloaded map: a signed `{payload, signature}` envelope, or
  /// (development mode only) the bare map. Stored only if its signature
  /// checks out, it is valid and it is newer than [current]. Returns whether
  /// it was accepted.
  Future<bool> offerRefreshed(String json, GlobalMerchantMap current) async {
    final kv = this.kv;
    if (kv == null) return false;
    try {
      final decoded = jsonDecode(json);
      if (decoded is! Map) return false;
      final data = Map<String, Object?>.from(decoded);
      final SignedPayload? opened;
      if (data.containsKey('payload')) {
        opened = await verifier.open(data);
      } else {
        opened = verifier.mode == SignedContentMode.development
            ? SignedPayload(data, null)
            : null;
      }
      if (opened == null) return false;
      final candidate = GlobalMerchantMap.fromJson(opened.payload);
      if (candidate.version <= current.version || candidate.length == 0)
        return false;
      await kv.write(refreshedKey, jsonEncode(opened.payload));
      final sig = opened.signature;
      if (sig == null) {
        await kv.remove(refreshedSigKey);
      } else {
        await kv.write(refreshedSigKey, sig);
      }
      return true;
    } on Object {
      return false;
    }
  }
}
