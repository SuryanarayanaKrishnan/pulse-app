import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/billing/billing_contracts.dart';
import 'package:pulse/core/billing/products.dart';
import 'package:pulse/core/billing/secure_entitlement_cache.dart';
import 'package:pulse/core/entitlement/entitlement.dart';

/// A keystore whose every call fails, like a locked or broken Keychain.
class _BrokenStorage extends FlutterSecureStorage {
  const _BrokenStorage();
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) => throw Exception('keystore locked');

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) => throw Exception('keystore locked');

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) => throw Exception('keystore locked');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const key = SecureEntitlementCache.storageKey;
  late Map<String, String> keystore;
  late SecureEntitlementCache cache;

  final verified = DateTime.utc(2027, 1, 10, 9);
  final yearly = CachedEntitlement(
    productId: PlusProducts.yearly,
    source: EntitlementSource.appStore,
    lastVerifiedAt: verified,
    expiresAt: DateTime.utc(2028, 1, 10, 9),
    willRenew: true,
    inTrial: true,
  );

  void seed(Map<String, String> values) {
    keystore = values;
    FlutterSecureStorage.setMockInitialValues(keystore);
    cache = SecureEntitlementCache(storage: const FlutterSecureStorage());
  }

  setUp(() => seed({}));

  Map<String, Object?> stored() =>
      jsonDecode(keystore[key]!) as Map<String, Object?>;

  group('read / write / clear', () {
    test('round trip keeps every field', () async {
      await cache.write(yearly);
      final back = await cache.read();
      expect(back, isNotNull);
      expect(back!.productId, PlusProducts.yearly);
      expect(back.source, EntitlementSource.appStore);
      expect(back.lastVerifiedAt, verified);
      expect(back.expiresAt, DateTime.utc(2028, 1, 10, 9));
      expect(back.willRenew, isTrue);
      expect(back.inTrial, isTrue);
      expect(back.inGracePeriod, isFalse);
    });

    test('a cache written before the plan was renamed Pro still reads '
        '(#709)', () async {
      await cache.write(yearly);
      final old = stored()..['productId'] = 'pulse_plus_yearly';
      seed({key: jsonEncode(old)});
      final back = (await cache.read())!;
      expect(back.productId, PlusProducts.yearly);
      expect(usableEntitlement(back, verified)?.isPlus, isTrue);
    });

    test('Play, no expiry and the billing grace flag round trip', () async {
      await cache.write(
        CachedEntitlement(
          productId: PlusProducts.monthly,
          source: EntitlementSource.play,
          lastVerifiedAt: verified,
          inGracePeriod: true,
        ),
      );
      final back = (await cache.read())!;
      expect(back.source, EntitlementSource.play);
      expect(back.expiresAt, isNull);
      expect(back.inGracePeriod, isTrue);
      expect(back.willRenew, isFalse);
    });

    test('one namespaced, versioned entry with UTC dates', () async {
      await cache.write(
        CachedEntitlement(
          productId: PlusProducts.yearly,
          source: EntitlementSource.appStore,
          // A local time is stored as UTC.
          lastVerifiedAt: DateTime.utc(2027, 1, 10, 9).toLocal(),
          expiresAt: DateTime.utc(2028, 1, 10, 9),
        ),
      );
      expect(keystore.keys, [key]);
      expect(key, 'pulse.billing.entitlement.v1');
      final j = stored();
      expect(j['v'], SecureEntitlementCache.formatVersion);
      expect(j['lastVerifiedAt'], '2027-01-10T09:00:00.000Z');
      expect(j['expiresAt'], '2028-01-10T09:00:00.000Z');
      expect(j['source'], 'appStore');
    });

    test('a later write replaces the earlier one', () async {
      await cache.write(yearly);
      await cache.write(
        CachedEntitlement(
          productId: PlusProducts.monthly,
          source: EntitlementSource.play,
          lastVerifiedAt: verified.add(const Duration(days: 1)),
        ),
      );
      expect((await cache.read())!.productId, PlusProducts.monthly);
      expect(keystore.length, 1);
    });

    test('clear removes it and leaves other keystore entries alone', () async {
      seed({'pulse.backup.datakey.v1': 'abc'});
      await cache.write(yearly);
      await cache.clear();
      expect(await cache.read(), isNull);
      expect(keystore, {'pulse.backup.datakey.v1': 'abc'});
      await cache.clear(); // clearing nothing is fine
    });

    test('missing is null', () async {
      expect(await cache.read(), isNull);
      seed({key: ''});
      expect(await cache.read(), isNull);
    });

    test('a value left by an earlier install on iOS is read back', () async {
      // The Keychain keeps it after the app is deleted and reinstalled.
      seed({key: SecureEntitlementCache.encode(yearly)});
      expect((await cache.read())!.productId, PlusProducts.yearly);
    });

    test('the default storage uses this-device-only keystore options', () {
      final s = SecureEntitlementCache.defaultStorage;
      expect(
        s.iOptions.toMap()['accessibility'],
        KeychainAccessibility.first_unlock_this_device.name,
      );
      expect(s.iOptions.toMap()['synchronizable'], 'false');
      expect(s.aOptions.toMap()['migrateWithBackup'], 'false');
    });

    test('a keystore that throws reads null and never throws', () async {
      final broken = SecureEntitlementCache(storage: const _BrokenStorage());
      expect(await broken.read(), isNull);
      await broken.write(yearly);
      await broken.clear();
    });
  });

  group('damaged or foreign data reads as null', () {
    Map<String, Object?> good() =>
        jsonDecode(SecureEntitlementCache.encode(yearly))
            as Map<String, Object?>;

    Future<CachedEntitlement?> readRaw(String raw) async {
      seed({key: raw});
      return cache.read();
    }

    Future<CachedEntitlement?> readWith(
      void Function(Map<String, Object?>) edit,
    ) {
      final j = good();
      edit(j);
      return readRaw(jsonEncode(j));
    }

    test('corrupt JSON', () async {
      expect(await readRaw('{not json'), isNull);
      expect(await readRaw('null'), isNull);
      expect(await readRaw('[1,2]'), isNull);
      expect(await readRaw('"plus"'), isNull);
      expect(await readRaw(good().toString()), isNull);
    });

    test('wrong or missing version', () async {
      expect(await readWith((j) => j['v'] = 2), isNull);
      expect(await readWith((j) => j['v'] = 0), isNull);
      expect(await readWith((j) => j['v'] = '1'), isNull);
      expect(await readWith((j) => j.remove('v')), isNull);
    });

    test('missing or wrong-typed fields', () async {
      expect(await readWith((j) => j.remove('productId')), isNull);
      expect(await readWith((j) => j['productId'] = ''), isNull);
      expect(await readWith((j) => j['productId'] = 7), isNull);
      expect(await readWith((j) => j.remove('source')), isNull);
      expect(await readWith((j) => j['source'] = 'paypal'), isNull);
      expect(await readWith((j) => j.remove('lastVerifiedAt')), isNull);
      expect(await readWith((j) => j['lastVerifiedAt'] = 'yesterday'), isNull);
      expect(await readWith((j) => j['lastVerifiedAt'] = 1700000000), isNull);
      expect(await readWith((j) => j['expiresAt'] = 'soon'), isNull);
      expect(await readWith((j) => j['expiresAt'] = 5), isNull);
      expect(await readWith((j) => j['willRenew'] = 'true'), isNull);
      expect(await readWith((j) => j['inTrial'] = 1), isNull);
    });

    test('a mock (beta) source never counts as a store answer', () async {
      expect(await readWith((j) => j['source'] = 'mock'), isNull);
    });

    test('absent flags default to off', () async {
      final back = await readWith((j) {
        j.remove('willRenew');
        j.remove('inTrial');
        j.remove('inGracePeriod');
        j.remove('expiresAt');
      });
      expect(back, isNotNull);
      expect(back!.willRenew, isFalse);
      expect(back.inTrial, isFalse);
      expect(back.inGracePeriod, isFalse);
      expect(back.expiresAt, isNull);
    });
  });

  group('usableEntitlement', () {
    const grace = Duration(days: 3);
    final expires = DateTime.utc(2028, 1, 10, 9);

    test('returns a real (not mock) Plus built from the cache', () {
      final e = usableEntitlement(
        yearly,
        verified.add(const Duration(days: 1)),
      );
      expect(e, isNotNull);
      expect(e!.plan, Plan.plus);
      expect(e.isPlus, isTrue);
      expect(e.mock, isFalse);
      expect(e.source, EntitlementSource.appStore);
      expect(e.expiresAt, expires);
      expect(e.willRenew, isTrue);
      expect(e.inTrial, isTrue);
      expect(e.inGracePeriod, isFalse);
      expect(e.offerId, PlusProducts.yearly);
    });

    test('before expiry keeps Plus', () {
      expect(
        usableEntitlement(yearly, expires.subtract(const Duration(minutes: 1))),
        isNotNull,
      );
    });

    test('offline inside the grace after expiry keeps Plus', () {
      expect(
        usableEntitlement(yearly, expires.add(const Duration(days: 1))),
        isNotNull,
      );
      expect(
        usableEntitlement(
          yearly,
          expires.add(grace).subtract(const Duration(milliseconds: 1)),
        ),
        isNotNull,
      );
    });

    test('exactly at the end of the grace drops Plus', () {
      expect(usableEntitlement(yearly, expires.add(grace)), isNull);
    });

    test('past the grace drops Plus', () {
      expect(
        usableEntitlement(yearly, expires.add(const Duration(days: 4))),
        isNull,
      );
      expect(
        usableEntitlement(yearly, expires.add(const Duration(days: 400))),
        isNull,
      );
    });

    test('the grace length is a parameter', () {
      final now = expires.add(const Duration(days: 5));
      expect(usableEntitlement(yearly, now), isNull);
      expect(
        usableEntitlement(yearly, now, offlineGrace: const Duration(days: 7)),
        isNotNull,
      );
      expect(
        usableEntitlement(yearly, expires, offlineGrace: Duration.zero),
        isNull,
      );
      expect(
        usableEntitlement(
          yearly,
          expires.subtract(const Duration(seconds: 1)),
          offlineGrace: Duration.zero,
        ),
        isNotNull,
      );
      expect(
        usableEntitlement(
          yearly,
          verified,
          offlineGrace: const Duration(days: -1),
        ),
        isNull,
      );
    });

    test('the store billing grace keeps the offline grace too', () {
      final c = CachedEntitlement(
        productId: PlusProducts.monthly,
        source: EntitlementSource.play,
        lastVerifiedAt: verified,
        expiresAt: verified.add(const Duration(days: 5)),
        inGracePeriod: true,
      );
      final e = usableEntitlement(c, verified.add(const Duration(days: 7)));
      expect(e, isNotNull);
      expect(e!.inGracePeriod, isTrue);
      expect(
        usableEntitlement(c, verified.add(const Duration(days: 8))),
        isNull,
      );
    });

    group('expired (cancelled, no renewal coming)', () {
      final cancelled = CachedEntitlement(
        productId: PlusProducts.yearly,
        source: EntitlementSource.appStore,
        lastVerifiedAt: verified,
        expiresAt: expires,
      );

      test('keeps Plus until the paid period ends', () {
        expect(
          usableEntitlement(
            cancelled,
            expires.subtract(const Duration(seconds: 1)),
          ),
          isNotNull,
        );
      });

      test('drops Plus at expiry, with no offline grace', () {
        expect(usableEntitlement(cancelled, expires), isNull);
        expect(
          usableEntitlement(cancelled, expires.add(const Duration(days: 1))),
          isNull,
        );
      });

      test('a cache that was already expired when written drops Plus', () {
        final stale = CachedEntitlement(
          productId: PlusProducts.monthly,
          source: EntitlementSource.play,
          lastVerifiedAt: verified,
          expiresAt: verified.subtract(const Duration(days: 1)),
          willRenew: true,
        );
        expect(usableEntitlement(stale, verified), isNull);
      });

      test(
        'an ended period still in the store\'s billing retry keeps the grace',
        () {
          final retrying = CachedEntitlement(
            productId: PlusProducts.monthly,
            source: EntitlementSource.play,
            lastVerifiedAt: verified,
            expiresAt: verified.subtract(const Duration(days: 1)),
            willRenew: true,
            inGracePeriod: true,
          );
          expect(usableEntitlement(retrying, verified), isNotNull);
          expect(
            usableEntitlement(retrying, verified.add(const Duration(days: 2))),
            isNull,
          );
        },
      );
    });

    group('clock set back', () {
      test('a last check later than now by more than a year drops Plus', () {
        final now = verified.subtract(const Duration(days: 367));
        expect(usableEntitlement(yearly, now), isNull);
      });

      test('exactly one plan length back is still accepted', () {
        expect(
          usableEntitlement(
            yearly,
            verified.subtract(const Duration(days: 366)),
          ),
          isNotNull,
        );
      });

      test('monthly: more than 31 days back drops Plus', () {
        final m = CachedEntitlement(
          productId: PlusProducts.monthly,
          source: EntitlementSource.play,
          lastVerifiedAt: verified,
          expiresAt: verified.add(const Duration(days: 30)),
          willRenew: true,
        );
        expect(
          usableEntitlement(m, verified.subtract(const Duration(days: 31))),
          isNotNull,
        );
        expect(
          usableEntitlement(
            m,
            verified.subtract(const Duration(days: 31, seconds: 1)),
          ),
          isNull,
        );
      });

      test('setting the clock back after expiry by years cannot revive it', () {
        // Verified Jan 2027, expired Jan 2028; the person sets the phone to
        // 2020 to get Plus back offline.
        expect(usableEntitlement(yearly, DateTime.utc(2020, 1, 1)), isNull);
      });
    });

    group('absurd expiry', () {
      test('more than a year plus 31 days past the last check drops Plus', () {
        final c = CachedEntitlement(
          productId: PlusProducts.yearly,
          source: EntitlementSource.appStore,
          lastVerifiedAt: verified,
          expiresAt: verified.add(const Duration(days: 366 + 31, seconds: 1)),
          willRenew: true,
        );
        expect(usableEntitlement(c, verified), isNull);
      });

      test('exactly a year plus 31 days is accepted', () {
        final c = CachedEntitlement(
          productId: PlusProducts.yearly,
          source: EntitlementSource.appStore,
          lastVerifiedAt: verified,
          expiresAt: verified.add(const Duration(days: 366 + 31)),
          willRenew: true,
        );
        expect(usableEntitlement(c, verified), isNotNull);
      });

      test('monthly: a year-long expiry drops Plus', () {
        final c = CachedEntitlement(
          productId: PlusProducts.monthly,
          source: EntitlementSource.appStore,
          lastVerifiedAt: verified,
          expiresAt: verified.add(const Duration(days: 365)),
          willRenew: true,
        );
        expect(usableEntitlement(c, verified), isNull);
        final ok = CachedEntitlement(
          productId: PlusProducts.monthly,
          source: EntitlementSource.appStore,
          lastVerifiedAt: verified,
          expiresAt: verified.add(const Duration(days: 62)),
          willRenew: true,
        );
        expect(usableEntitlement(ok, verified), isNotNull);
      });

      test('far-future dates in an edited cache drop Plus', () {
        final c = CachedEntitlement(
          productId: PlusProducts.yearly,
          source: EntitlementSource.appStore,
          lastVerifiedAt: DateTime.utc(2099, 1, 1),
          expiresAt: DateTime.utc(2099, 12, 1),
          willRenew: true,
        );
        expect(usableEntitlement(c, verified), isNull);
      });
    });

    group('no expiry known', () {
      final c = CachedEntitlement(
        productId: PlusProducts.yearly,
        source: EntitlementSource.play,
        lastVerifiedAt: verified,
        willRenew: true,
      );
      test('trusted only for the offline grace after the last check', () {
        expect(
          usableEntitlement(c, verified.add(const Duration(days: 2))),
          isNotNull,
        );
        expect(usableEntitlement(c, verified.add(grace)), isNull);
        expect(
          usableEntitlement(c, verified.add(const Duration(days: 30))),
          isNull,
        );
      });
    });

    test('an unknown product or a mock source never unlocks Plus', () {
      final unknown = CachedEntitlement(
        productId: 'some_other_app_pro',
        source: EntitlementSource.appStore,
        lastVerifiedAt: verified,
        expiresAt: expires,
        willRenew: true,
      );
      expect(usableEntitlement(unknown, verified), isNull);
      final mock = CachedEntitlement(
        productId: PlusProducts.yearly,
        source: EntitlementSource.mock,
        lastVerifiedAt: verified,
        expiresAt: expires,
        willRenew: true,
      );
      expect(usableEntitlement(mock, verified), isNull);
    });

    test('time zones do not matter: local and UTC are the same instant', () {
      final local = expires
          .add(grace)
          .subtract(const Duration(seconds: 1))
          .toLocal();
      expect(usableEntitlement(yearly, local), isNotNull);
      expect(usableEntitlement(yearly, expires.add(grace).toLocal()), isNull);
    });

    test('survives a write and read through the keystore', () async {
      await cache.write(yearly);
      final back = (await cache.read())!;
      expect(
        usableEntitlement(back, expires.add(const Duration(days: 2))),
        isNotNull,
      );
      expect(usableEntitlement(back, expires.add(grace)), isNull);
    });
  });
}
