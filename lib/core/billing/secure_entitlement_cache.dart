import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../entitlement/entitlement.dart';
import 'billing_contracts.dart';
import 'products.dart';

/// The last verified store answer, kept in the platform keystore (#651).
///
/// Only a store build writes it (store mode); the beta's mock Plus flag stays
/// in shared preferences exactly as before.
///
/// Where it lives:
/// * iOS: the Keychain, `first_unlock_this_device`, not synchronizable. It
///   survives deleting and reinstalling the app on the same phone, is never
///   synced to iCloud Keychain and is never restored onto another phone from
///   an iCloud or computer backup.
/// * Android: Keystore-wrapped AES-GCM, `migrateWithBackup: false`. Android
///   wipes it on uninstall; Play returns active purchases on the next query.
///   Android Auto Backup never copies it (see `res/xml/backup_rules.xml`).
///
/// It is never part of Pulse's own encrypted backup or the key-value mirror
/// (`lib/backup/backup_exclusions.dart`): Plus follows the store account,
/// not the backup.
///
/// A cache is only a hint: [usableEntitlement] decides whether it may still
/// unlock Plus, and the store's own answer replaces it whenever the store
/// can be reached.
class SecureEntitlementCache implements EntitlementCache {
  SecureEntitlementCache({FlutterSecureStorage? storage})
    : _storage = storage ?? defaultStorage;

  /// Same keystore options as the backup key and statement passwords.
  static const defaultStorage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
    aOptions: AndroidOptions(migrateWithBackup: false),
  );

  /// The single keystore entry. Starts with `pulse.` so "Reset everything"
  /// removes it with the rest (the next start asks the store again).
  static const storageKey = 'pulse.billing.entitlement.v1';

  /// Bump when the stored shape changes; a reader ignores any other number
  /// (and the store is asked again).
  static const formatVersion = 1;

  final FlutterSecureStorage _storage;

  @override
  Future<CachedEntitlement?> read() async {
    try {
      return decode(await _storage.read(key: storageKey));
    } catch (e) {
      debugPrint('Pro cache not readable: $e');
      return null;
    }
  }

  /// Never throws: a cache that could not be saved only means the store is
  /// asked again on the next start.
  @override
  Future<void> write(CachedEntitlement value) async {
    try {
      await _storage.write(key: storageKey, value: encode(value));
    } catch (e) {
      debugPrint('Pro cache not saved: $e');
    }
  }

  @override
  Future<void> clear() async {
    try {
      await _storage.delete(key: storageKey);
    } catch (e) {
      debugPrint('Pro cache not cleared: $e');
    }
  }

  /// The stored JSON. Dates are UTC ISO-8601.
  @visibleForTesting
  static String encode(CachedEntitlement c) => jsonEncode({
    'v': formatVersion,
    'productId': c.productId,
    'source': c.source.name,
    'lastVerifiedAt': c.lastVerifiedAt.toUtc().toIso8601String(),
    'expiresAt': c.expiresAt?.toUtc().toIso8601String(),
    'willRenew': c.willRenew,
    'inTrial': c.inTrial,
    'inGracePeriod': c.inGracePeriod,
  });

  /// Reads [encode]'s JSON. Anything missing, damaged, of another version,
  /// from the beta (`mock`) or of an unknown source is null, never an error.
  @visibleForTesting
  static CachedEntitlement? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final j = jsonDecode(raw);
      if (j is! Map<String, dynamic>) return null;
      if (j['v'] != formatVersion) return null;
      final rawId = j['productId'];
      if (rawId is! String || rawId.isEmpty) return null;
      // The plan was called Plus before it became Pro (#709).
      final productId = legacyProductIds[rawId] ?? rawId;
      final sourceName = j['source'];
      final source = EntitlementSource.values
          .where((s) => s.name == sourceName)
          .firstOrNull;
      if (source == null || source == EntitlementSource.mock) return null;
      final verifiedRaw = j['lastVerifiedAt'];
      if (verifiedRaw is! String) return null;
      final lastVerifiedAt = DateTime.tryParse(verifiedRaw);
      if (lastVerifiedAt == null) return null;
      final expiresRaw = j['expiresAt'];
      DateTime? expiresAt;
      if (expiresRaw != null) {
        if (expiresRaw is! String) return null;
        expiresAt = DateTime.tryParse(expiresRaw);
        if (expiresAt == null) return null;
      }
      bool flag(String k) {
        final v = j[k];
        if (v == null) return false;
        if (v is! bool) throw const FormatException('not a flag');
        return v;
      }

      return CachedEntitlement(
        productId: productId,
        source: source,
        lastVerifiedAt: lastVerifiedAt.toUtc(),
        expiresAt: expiresAt?.toUtc(),
        willRenew: flag('willRenew'),
        inTrial: flag('inTrial'),
        inGracePeriod: flag('inGracePeriod'),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Store ids from before the plan was renamed Pro (#709), mapped to today's.
/// No store build sold them, but a cache written by a test build still reads.
const legacyProductIds = {
  'pulse_plus_yearly': PlusProducts.yearly,
  'pulse_plus_monthly': PlusProducts.monthly,
};

/// How long one paid period of [productId] can be, generously rounded up
/// (a month is at most 31 days, a year at most 366).
Duration planLength(String productId) => productId == PlusProducts.monthly
    ? const Duration(days: 31)
    : const Duration(days: 366);

/// Slack on top of [planLength] for the furthest a store may put the end of
/// a period past the moment it was checked (a free trial before a monthly
/// period, a billing retry, a store's own rounding).
const _expirySlack = Duration(days: 31);

/// Whether the cached store answer [c] may still unlock Plus at [now], with
/// no store to ask (offline, store not answering yet). Null means it may not.
///
/// * A renewing subscription (or one in the store's billing grace) keeps
///   Plus until [CachedEntitlement.expiresAt] plus [offlineGrace]: it most
///   likely renewed, and the store is asked again as soon as it can be.
/// * One the person cancelled (`willRenew` false) ends exactly at
///   `expiresAt`: there is no renewal to wait for.
/// * A period that had already ended when the store was asked counts only
///   while the store was retrying the payment (`inGracePeriod`).
/// * Without an `expiresAt` the cache is trusted only for [offlineGrace]
///   after it was last verified.
/// * Clock checks: a `lastVerifiedAt` later than [now] by more than one plan
///   length means the clock was set back (or the entry was edited), and an
///   `expiresAt` more than one plan length plus 31 days past
///   `lastVerifiedAt` can't come from a store; either rejects the cache.
/// * Only known Plus products from the App Store or Google Play count.
Entitlement? usableEntitlement(
  CachedEntitlement c,
  DateTime now, {
  Duration offlineGrace = const Duration(days: 3),
}) {
  if (c.source == EntitlementSource.mock) return null;
  if (!PlusProducts.all.contains(c.productId)) return null;
  if (offlineGrace.isNegative) return null;
  final length = planLength(c.productId);
  final verified = c.lastVerifiedAt;
  if (verified.difference(now) > length) return null;

  final expires = c.expiresAt;
  final DateTime end;
  if (expires == null) {
    end = verified.add(offlineGrace);
  } else {
    if (expires.difference(verified) > length + _expirySlack) return null;
    // The store had already seen the period end when it was asked, and was
    // not retrying a payment: nothing was left to keep.
    if (expires.isBefore(verified) && !c.inGracePeriod) return null;
    end = (c.willRenew || c.inGracePeriod)
        ? expires.add(offlineGrace)
        : expires;
  }
  if (!now.isBefore(end)) return null;

  return Entitlement(
    Plan.plus,
    mock: false,
    source: c.source,
    expiresAt: expires,
    willRenew: c.willRenew,
    inTrial: c.inTrial,
    inGracePeriod: c.inGracePeriod,
    offerId: c.productId,
  );
}
