// Subscription lifecycle (#654) and the offline cache rules the store
// service relies on: trial, renewals, grace, cancel, refund, expiry,
// monthly/yearly switches, restarts and the clock.
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase_platform_interface/in_app_purchase_platform_interface.dart';
import 'package:pulse/core/billing/billing_config.dart';
import 'package:pulse/core/billing/billing_contracts.dart';
import 'package:pulse/core/billing/products.dart';
import 'package:pulse/core/billing/store_entitlement_service.dart';
import 'package:pulse/core/billing/subscription_state.dart';
import 'package:pulse/core/entitlement/entitlement.dart';
import 'package:pulse/core/entitlement/mail_access.dart';
import 'package:pulse/data/local/database.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeStorePlatform store;
  late FakeVerifier verifier;
  late MemoryEntitlementCache cache;
  late DateTime clock;

  StoreEntitlementService service() {
    final s = StoreEntitlementService(
      platform: () => store,
      verifier: verifier,
      cache: cache,
      now: () => clock,
      restoreQuietPeriod: const Duration(milliseconds: 20),
    );
    addTearDown(s.dispose);
    return s;
  }

  /// The store holds [p] (what a restore returns), verified as [v].
  void storeHolds(PurchaseDetails? p, [VerifiedPurchase? v]) {
    store.restorable = [?p];
    if (p != null) verifier.byId[p.purchaseID!] = () => v;
  }

  /// A renewal, refund or other change arriving on the stream.
  Future<void> storeSends(
    StoreEntitlementService s,
    PurchaseDetails p,
    VerifiedPurchase v,
  ) async {
    verifier.byId[p.purchaseID!] = () => v;
    store.emit([p]);
    await s.settled();
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    clock = DateTime(2027, 1, 10, 12);
    store = FakeStorePlatform(
      products: [
        fakeProduct(PlusProducts.monthly, price: 'AED 19.99', rawPrice: 19.99),
        fakeProduct(PlusProducts.yearly),
      ],
    );
    verifier = FakeVerifier();
    cache = MemoryEntitlementCache();
  });

  group('states from store data', () {
    final now = DateTime(2027, 1, 10);
    final later = DateTime(2027, 2, 10);
    final earlier = DateTime(2027, 1, 1);

    final cases = <(String, VerifiedPurchase, SubscriptionState)>[
      (
        'trial',
        verified(PlusProducts.yearly, inTrial: true, expiresAt: later),
        SubscriptionState.trial,
      ),
      (
        'active',
        verified(PlusProducts.yearly, expiresAt: later),
        SubscriptionState.active,
      ),
      (
        'cancelled, paid period',
        verified(PlusProducts.yearly, willRenew: false, expiresAt: later),
        SubscriptionState.cancelledButActive,
      ),
      (
        'cancelled during the trial',
        verified(
          PlusProducts.yearly,
          inTrial: true,
          willRenew: false,
          expiresAt: later,
        ),
        SubscriptionState.cancelledButActive,
      ),
      (
        'billing problem (grace)',
        verified(PlusProducts.yearly, inGracePeriod: true, expiresAt: later),
        SubscriptionState.gracePeriod,
      ),
      (
        'grace past the period end still holds',
        verified(PlusProducts.yearly, inGracePeriod: true, expiresAt: earlier),
        SubscriptionState.gracePeriod,
      ),
      (
        'expired',
        verified(PlusProducts.yearly, expiresAt: earlier),
        SubscriptionState.expired,
      ),
      (
        'expired exactly at the end',
        verified(PlusProducts.yearly, expiresAt: now),
        SubscriptionState.expired,
      ),
      (
        'refunded mid-period',
        verified(PlusProducts.yearly, revoked: true, expiresAt: later),
        SubscriptionState.revoked,
      ),
      (
        'refund beats grace',
        verified(
          PlusProducts.yearly,
          revoked: true,
          inGracePeriod: true,
          expiresAt: later,
        ),
        SubscriptionState.revoked,
      ),
    ];
    for (final (name, purchase, state) in cases) {
      test(name, () {
        final status = statusOfPurchase(purchase, now);
        expect(status.state, state);
        final e = entitlementOfPurchase(purchase, now);
        expect(e.isPlus, state.isPlus);
        if (e.isPlus) {
          expect(e.mock, isFalse);
          expect(e.offerId, PlusProducts.yearly);
          expect(statusOfEntitlement(e).state, state);
        }
      });
    }

    test('a cancelled trial says the trial end date', () {
      final s = statusOfPurchase(
        verified(
          PlusProducts.yearly,
          inTrial: true,
          willRenew: false,
          expiresAt: later,
        ),
        now,
      );
      expect(s.inTrial, isTrue);
      expect(s.endsAt, later);
    });

    test('free and the beta flag', () {
      expect(
        statusOfEntitlement(const Entitlement.free()).state,
        SubscriptionState.expired,
      );
      expect(
        statusOfEntitlement(const Entitlement(Plan.plus)).state,
        SubscriptionState.active,
      );
    });
  });

  group('offline cache', () {
    CachedEntitlement cached({
      String productId = PlusProducts.yearly,
      DateTime? verifiedAt,
      DateTime? expiresAt,
    }) => CachedEntitlement(
      productId: productId,
      source: EntitlementSource.appStore,
      lastVerifiedAt: verifiedAt ?? DateTime(2027, 1, 1),
      expiresAt: expiresAt,
      willRenew: true,
    );

    final end = DateTime(2027, 2, 1);

    test('before the end: Plus', () {
      expect(
        entitlementOfCache(
          cached(expiresAt: end),
          DateTime(2027, 1, 31),
        )?.isPlus,
        isTrue,
      );
    });

    test('up to 3 days past the end (offline): still Plus', () {
      final justInside = end
          .add(offlineGrace)
          .subtract(const Duration(seconds: 1));
      expect(entitlementOfCache(cached(expiresAt: end), justInside), isNotNull);
    });

    test('3 days past the end: no longer trusted', () {
      expect(
        entitlementOfCache(cached(expiresAt: end), end.add(offlineGrace)),
        isNull,
      );
    });

    test('no end date: trusted only for the offline grace after the last '
        'check (#651)', () {
      final c = cached(productId: PlusProducts.monthly);
      final lastCheck = DateTime(2027, 1, 1);
      expect(
        entitlementOfCache(
          c,
          lastCheck.add(offlineGrace).subtract(const Duration(minutes: 1)),
        ),
        isNotNull,
      );
      expect(entitlementOfCache(c, lastCheck.add(offlineGrace)), isNull);
    });

    test('clock set back by more than a plan length: not trusted', () {
      final c = cached(
        verifiedAt: DateTime(2027, 1, 10),
        expiresAt: DateTime(2028, 1, 10),
      );
      expect(
        entitlementOfCache(
          c,
          DateTime(2027, 1, 10).subtract(const Duration(days: 367)),
        ),
        isNull,
      );
    });

    test('clock a little behind (time zones, a fixed clock): still Plus', () {
      final c = cached(
        verifiedAt: DateTime(2027, 1, 10),
        expiresAt: DateTime(2028, 1, 10),
      );
      expect(entitlementOfCache(c, DateTime(2027, 1, 9)), isNotNull);
    });

    test('monthly tolerates only a month of clock rollback', () {
      final c = cached(
        productId: PlusProducts.monthly,
        verifiedAt: DateTime(2027, 3, 10),
        expiresAt: DateTime(2027, 4, 10),
      );
      expect(entitlementOfCache(c, DateTime(2027, 2, 20)), isNotNull);
      expect(entitlementOfCache(c, DateTime(2027, 1, 20)), isNull);
    });
  });

  group('start, restart, reinstall', () {
    final end = DateTime(2028, 1, 10);
    final p = fakePurchase(PlusProducts.yearly, pendingComplete: false);

    test('restart: a new service over the same cache is Plus at once, and '
        'stays Plus when the store confirms', () async {
      storeHolds(p, verified(PlusProducts.yearly, expiresAt: end));
      final first = service();
      await first.load();
      await first.settled();
      expect(first.current.isPlus, isTrue);

      final second = service();
      final e = await second.load();
      expect(e.isPlus, isTrue);
      expect(e.offerId, PlusProducts.yearly);
      expect(e.mock, isFalse);
      await second.settled();
      expect(second.current.isPlus, isTrue);
    });

    test('offline start keeps the cached plan (store unreachable)', () async {
      await cache.write(
        CachedEntitlement(
          productId: PlusProducts.yearly,
          source: EntitlementSource.play,
          lastVerifiedAt: DateTime(2027, 1, 1),
          expiresAt: end,
          willRenew: true,
        ),
      );
      store.restoreError = StateError('offline');
      final s = service();
      expect((await s.load()).isPlus, isTrue);
      await s.settled();
      expect(s.current.isPlus, isTrue);
      expect(await cache.read(), isNotNull);
    });

    test(
      'expired past the offline grace: free at once, cache cleared',
      () async {
        await cache.write(
          CachedEntitlement(
            productId: PlusProducts.monthly,
            source: EntitlementSource.play,
            lastVerifiedAt: DateTime(2026, 11, 1),
            expiresAt: DateTime(2026, 12, 1),
          ),
        );
        store.restoreError = StateError('offline');
        final s = service();
        expect((await s.load()).isPlus, isFalse);
        expect(await cache.read(), isNull);
      },
    );

    test('reinstall / new phone: empty cache, the store restore brings Plus '
        'back', () async {
      storeHolds(p, verified(PlusProducts.yearly, expiresAt: end));
      final s = service();
      final changes = <Entitlement>[];
      s.changes.listen(changes.add);
      expect((await s.load()).isPlus, isFalse);
      await s.settled();
      await pumpEventQueue();
      expect(s.current.isPlus, isTrue);
      expect(changes.single.offerId, PlusProducts.yearly);
      expect((await cache.read())?.expiresAt, end);
    });

    test('a successful restore with nothing active means expired: free and '
        'the cache is cleared', () async {
      await cache.write(
        CachedEntitlement(
          productId: PlusProducts.yearly,
          source: EntitlementSource.play,
          lastVerifiedAt: DateTime(2027, 1, 1),
          expiresAt: end,
        ),
      );
      storeHolds(null); // Play answers with an empty list
      final s = service();
      expect((await s.load()).isPlus, isTrue);
      await s.settled();
      expect(s.current.isPlus, isFalse);
      expect(await cache.read(), isNull);
    });

    test('a store that answers but sends nothing on the stream (quiet '
        'period) also means nothing active', () async {
      store.restorable = null; // sends nothing at all
      await cache.write(
        CachedEntitlement(
          productId: PlusProducts.yearly,
          source: EntitlementSource.appStore,
          lastVerifiedAt: DateTime(2027, 1, 1),
          expiresAt: end,
        ),
      );
      final s = service();
      await s.load();
      await s.settled();
      expect(s.current.isPlus, isFalse);
    });

    test(
      'the Restore button: Plus when the store has it, free when not',
      () async {
        storeHolds(p, verified(PlusProducts.yearly, expiresAt: end));
        final s = service();
        expect((await s.restore()).isPlus, isTrue);
        storeHolds(null);
        expect((await s.restore()).isPlus, isFalse);
      },
    );

    test('the Restore button offline keeps the plan and the cache', () async {
      storeHolds(p, verified(PlusProducts.yearly, expiresAt: end));
      final s = service();
      await s.restore();
      store.restoreError = StateError('offline');
      expect((await s.restore()).isPlus, isTrue);
      expect(await cache.read(), isNotNull);
    });

    test('a restore that lists a pending purchase unlocks nothing', () async {
      // Play lists a payment still waiting as pending.
      store.onRestore = () => store.emit([
        fakePurchase(PlusProducts.yearly, status: PurchaseStatus.pending),
      ]);
      final s = service();
      expect((await s.restore()).isPlus, isFalse);
      expect(s.hasPendingPurchase, isTrue);
    });

    test('concurrent refreshes share one store call', () async {
      storeHolds(p, verified(PlusProducts.yearly, expiresAt: end));
      final s = service();
      final results = await Future.wait([s.refresh(), s.restore(), s.cancel()]);
      expect(results.every((e) => e.isPlus), isTrue);
      expect(store.restores, 1);
    });
  });

  group('when the store is asked again', () {
    final end = DateTime(2028, 1, 10);
    final p = fakePurchase(PlusProducts.yearly, pendingComplete: false);

    test('on resume only after more than 12 hours', () async {
      storeHolds(p, verified(PlusProducts.yearly, expiresAt: end));
      final s = service();
      await s.load();
      await s.settled();
      expect(store.restores, 1);

      clock = clock.add(const Duration(hours: 11));
      await s.refreshIfStale();
      expect(store.restores, 1);

      clock = clock.add(const Duration(hours: 2));
      await s.refreshIfStale();
      expect(store.restores, 2);
    });

    test('every stream event counts as a check', () async {
      storeHolds(p, verified(PlusProducts.yearly, expiresAt: end));
      final s = service();
      await s.load();
      await s.settled();
      clock = clock.add(const Duration(hours: 20));
      await storeSends(
        s,
        fakePurchase(PlusProducts.yearly, status: PurchaseStatus.restored),
        verified(PlusProducts.yearly, expiresAt: end),
      );
      expect(s.lastCheckAt, clock);
      await s.refreshIfStale();
      expect(store.restores, 1);
    });

    test('the app coming back asks the store only after 12 hours '
        '(controller hook)', () async {
      storeHolds(p, verified(PlusProducts.yearly, expiresAt: end));
      final c = ProviderContainer(
        overrides: [
          billingModeProvider.overrideWithValue(BillingMode.store),
          storePlatformProvider.overrideWithValue(() => store),
          purchaseVerifierProvider.overrideWithValue(verifier),
          entitlementCacheProvider.overrideWithValue(cache),
          billingClockProvider.overrideWithValue(() => clock),
        ],
      );
      addTearDown(c.dispose);
      final n = c.read(entitlementProvider.notifier);
      await n.loaded();
      final s = c.read(entitlementServiceProvider) as StoreEntitlementService;
      await s.settled();
      expect(store.restores, 1); // on start
      expect(c.read(entitlementProvider).isPlus, isTrue);

      final binding = TestWidgetsFlutterBinding.instance;
      Future<void> backgroundAndResume() async {
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          binding.handleAppLifecycleStateChanged(state);
        }
        await pumpEventQueue();
        await s.settled();
        await pumpEventQueue();
      }

      clock = clock.add(const Duration(hours: 3));
      await backgroundAndResume();
      expect(store.restores, 1);

      // Away for a day; meanwhile the subscription ended.
      clock = clock.add(const Duration(hours: 24));
      storeHolds(null);
      await backgroundAndResume();
      expect(store.restores, 2);
      expect(c.read(entitlementProvider).isPlus, isFalse);
    });
  });

  group('transitions', () {
    final trialEnd = DateTime(2027, 1, 17);
    final yearEnd = DateTime(2028, 1, 17);

    test('trial -> active on the first renewal', () async {
      final s = service();
      await s.offers();
      await storeSends(
        s,
        fakePurchase(PlusProducts.yearly),
        verified(PlusProducts.yearly, inTrial: true, expiresAt: trialEnd),
      );
      expect(s.status.state, SubscriptionState.trial);
      clock = DateTime(2027, 1, 17, 1);
      await storeSends(
        s,
        fakePurchase(
          PlusProducts.yearly,
          id: 'renewal-1',
          status: PurchaseStatus.restored,
        ),
        verified(PlusProducts.yearly, expiresAt: yearEnd),
      );
      expect(s.status.state, SubscriptionState.active);
      expect(s.current.expiresAt, yearEnd);
      expect((await cache.read())?.expiresAt, yearEnd);
    });

    test('cancel during the trial keeps Plus until the trial ends, then '
        'free', () async {
      final p = fakePurchase(PlusProducts.yearly, pendingComplete: false);
      storeHolds(
        p,
        verified(
          PlusProducts.yearly,
          inTrial: true,
          willRenew: false,
          expiresAt: trialEnd,
        ),
      );
      final s = service();
      await s.load();
      await s.settled();
      expect(s.current.isPlus, isTrue);
      expect(s.status.state, SubscriptionState.cancelledButActive);
      expect(s.status.endsAt, trialEnd);
      expect(s.status.inTrial, isTrue);

      // The in-app cancel only reads the plan again.
      expect((await s.cancel()).isPlus, isTrue);

      // Trial over: the store no longer lists it.
      clock = DateTime(2027, 1, 17, 9);
      storeHolds(null);
      expect((await s.refresh()).isPlus, isFalse);
      expect(s.status.state, SubscriptionState.expired);
    });

    test('cancelled trial past its end while the store still lists it: '
        'free', () async {
      final s = service();
      await s.offers();
      await storeSends(
        s,
        fakePurchase(PlusProducts.yearly),
        verified(
          PlusProducts.yearly,
          inTrial: true,
          willRenew: false,
          expiresAt: trialEnd,
        ),
      );
      clock = DateTime(2027, 1, 18);
      await storeSends(
        s,
        fakePurchase(PlusProducts.yearly, status: PurchaseStatus.restored),
        verified(
          PlusProducts.yearly,
          inTrial: true,
          willRenew: false,
          expiresAt: trialEnd,
        ),
      );
      expect(s.current.isPlus, isFalse);
      expect(await cache.read(), isNull);
    });

    test('grace period, then recover', () async {
      final s = service();
      await s.offers();
      await storeSends(
        s,
        fakePurchase(PlusProducts.monthly),
        verified(PlusProducts.monthly, expiresAt: DateTime(2027, 1, 20)),
      );
      clock = DateTime(2027, 1, 21);
      await storeSends(
        s,
        fakePurchase(PlusProducts.monthly, status: PurchaseStatus.restored),
        verified(
          PlusProducts.monthly,
          inGracePeriod: true,
          expiresAt: DateTime(2027, 1, 20),
        ),
      );
      expect(s.current.isPlus, isTrue);
      expect(s.status.state, SubscriptionState.gracePeriod);
      expect(s.current.inGracePeriod, isTrue);

      await storeSends(
        s,
        fakePurchase(
          PlusProducts.monthly,
          id: 'renewal-paid',
          status: PurchaseStatus.restored,
        ),
        verified(PlusProducts.monthly, expiresAt: DateTime(2027, 2, 20)),
      );
      expect(s.status.state, SubscriptionState.active);
      expect(s.current.inGracePeriod, isFalse);
      expect(s.current.expiresAt, DateTime(2027, 2, 20));
    });

    test('grace period, then expire', () async {
      final s = service();
      await s.offers();
      await storeSends(
        s,
        fakePurchase(PlusProducts.monthly),
        verified(
          PlusProducts.monthly,
          inGracePeriod: true,
          expiresAt: DateTime(2027, 1, 9),
        ),
      );
      expect(s.current.isPlus, isTrue);
      clock = DateTime(2027, 2, 10);
      await storeSends(
        s,
        fakePurchase(PlusProducts.monthly, status: PurchaseStatus.restored),
        verified(PlusProducts.monthly, expiresAt: DateTime(2027, 1, 9)),
      );
      expect(s.current.isPlus, isFalse);
      expect(s.status.state, SubscriptionState.expired);
      expect(await cache.read(), isNull);
    });

    test('refund mid-period: free immediately, cache cleared', () async {
      final s = service();
      await s.offers();
      await storeSends(
        s,
        fakePurchase(PlusProducts.yearly),
        verified(PlusProducts.yearly, expiresAt: yearEnd),
      );
      expect(s.current.isPlus, isTrue);
      clock = DateTime(2027, 4, 1);
      await storeSends(
        s,
        fakePurchase(PlusProducts.yearly, status: PurchaseStatus.restored),
        verified(PlusProducts.yearly, revoked: true, expiresAt: yearEnd),
      );
      expect(s.current.isPlus, isFalse);
      expect(s.status.state, SubscriptionState.revoked);
      expect(await cache.read(), isNull);
      // A restart doesn't bring it back from a stale cache.
      storeHolds(null);
      final again = service();
      expect((await again.load()).isPlus, isFalse);
    });

    test('refund found by a restore round: free, state revoked', () async {
      final p = fakePurchase(PlusProducts.yearly, pendingComplete: false);
      storeHolds(p, verified(PlusProducts.yearly, expiresAt: yearEnd));
      final s = service();
      await s.restore();
      storeHolds(
        p,
        verified(PlusProducts.yearly, revoked: true, expiresAt: yearEnd),
      );
      expect((await s.restore()).isPlus, isFalse);
      expect(s.status.state, SubscriptionState.revoked);
    });

    test('monthly -> yearly: Pulse follows the new plan', () async {
      final s = service();
      await s.offers();
      await storeSends(
        s,
        fakePurchase(PlusProducts.monthly),
        verified(PlusProducts.monthly, expiresAt: DateTime(2027, 2, 10)),
      );
      store.onBuy = (_) => store.emit([fakePurchase(PlusProducts.yearly)]);
      verifier.answer(
        PlusProducts.yearly,
        () => verified(PlusProducts.yearly, expiresAt: yearEnd),
      );
      final e = await s.purchase(
        const PlusOffer(PlusProducts.yearly, 'Yearly', 0, 'year'),
      );
      expect(e.offerId, PlusProducts.yearly);
      expect((await cache.read())?.productId, PlusProducts.yearly);

      // The old monthly ends (or is refunded after the switch): no change.
      await storeSends(
        s,
        fakePurchase(PlusProducts.monthly, status: PurchaseStatus.restored),
        verified(
          PlusProducts.monthly,
          revoked: true,
          expiresAt: DateTime(2027, 2, 10),
        ),
      );
      expect(s.current.offerId, PlusProducts.yearly);
      expect(s.current.isPlus, isTrue);

      // A restore that lists only the yearly agrees.
      storeHolds(
        fakePurchase(PlusProducts.yearly, pendingComplete: false),
        verified(PlusProducts.yearly, expiresAt: yearEnd),
      );
      expect((await s.restore()).offerId, PlusProducts.yearly);
    });

    test('yearly -> monthly at renewal: Pulse follows the new plan', () async {
      final s = service();
      await s.offers();
      await storeSends(
        s,
        fakePurchase(PlusProducts.yearly),
        verified(PlusProducts.yearly, expiresAt: DateTime(2027, 3, 1)),
      );
      // At the year's end the store renews into monthly (deferred switch).
      clock = DateTime(2027, 3, 1, 1);
      await storeSends(
        s,
        fakePurchase(
          PlusProducts.monthly,
          id: 'switched',
          status: PurchaseStatus.restored,
        ),
        verified(PlusProducts.monthly, expiresAt: DateTime(2027, 4, 1)),
      );
      expect(s.current.offerId, PlusProducts.monthly);
      expect(s.current.isPlus, isTrue);
    });

    test('a restore listing both plans keeps the longer one', () async {
      store.restorable = [
        fakePurchase(PlusProducts.monthly, pendingComplete: false),
        fakePurchase(PlusProducts.yearly, pendingComplete: false),
      ];
      verifier
        ..answer(
          PlusProducts.monthly,
          () => verified(PlusProducts.monthly, expiresAt: DateTime(2027, 2, 1)),
        )
        ..answer(
          PlusProducts.yearly,
          () => verified(PlusProducts.yearly, expiresAt: yearEnd),
        );
      expect((await service().restore()).offerId, PlusProducts.yearly);
    });

    test('re-subscribe after expiry works like a new purchase', () async {
      final s = service();
      await s.offers();
      await storeSends(
        s,
        fakePurchase(PlusProducts.monthly, status: PurchaseStatus.restored),
        verified(PlusProducts.monthly, expiresAt: DateTime(2027, 1, 1)),
      );
      expect(s.current.isPlus, isFalse);
      store.onBuy = (_) =>
          store.emit([fakePurchase(PlusProducts.monthly, id: 'again')]);
      verifier.byId['again'] = () =>
          verified(PlusProducts.monthly, expiresAt: DateTime(2027, 2, 10));
      final e = await s.purchase(
        const PlusOffer(PlusProducts.monthly, 'Monthly', 0, 'month'),
      );
      expect(e.isPlus, isTrue);
      expect(store.completedCount('again'), 1);
    });
  });

  group('expiry and refunds never delete data', () {
    test('database row counts are equal before and after expiry', () async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final db = PulseDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              id: 'acc-1',
              type: 'card',
              name: 'Test card',
              last4: const Value('0000'),
            ),
          );

      Future<Map<String, int>> counts() async => {
        for (final t in db.allTables)
          t.actualTableName:
              (await db
                      .customSelect(
                        'SELECT COUNT(*) AS c FROM ${t.actualTableName}',
                      )
                      .getSingle())
                  .read<int>('c'),
      };

      final c = ProviderContainer(
        overrides: [
          billingModeProvider.overrideWithValue(BillingMode.store),
          storePlatformProvider.overrideWithValue(() => store),
          purchaseVerifierProvider.overrideWithValue(verifier),
          entitlementCacheProvider.overrideWithValue(cache),
          billingClockProvider.overrideWithValue(() => clock),
        ],
      );
      addTearDown(c.dispose);
      final n = c.read(entitlementProvider.notifier);
      await n.loaded();
      final s = c.read(entitlementServiceProvider) as StoreEntitlementService;
      verifier.answer(
        PlusProducts.yearly,
        () => verified(PlusProducts.yearly, expiresAt: DateTime(2027, 6, 1)),
      );
      store.emit([fakePurchase(PlusProducts.yearly)]);
      await s.settled();
      await pumpEventQueue();
      expect(c.read(entitlementProvider).isPlus, isTrue);
      expect(MailGate.current.anySender, isTrue);

      final before = await counts();
      expect(before['accounts'], 1);

      // The plan ends and the store says so.
      verifier.answer(
        PlusProducts.yearly,
        () => verified(PlusProducts.yearly, expiresAt: DateTime(2027, 1, 1)),
      );
      store.emit([
        fakePurchase(PlusProducts.yearly, status: PurchaseStatus.restored),
      ]);
      await s.settled();
      await pumpEventQueue();
      expect(c.read(entitlementProvider).isPlus, isFalse);
      // #576's downgrade path: new Pro-only reading stops.
      expect(MailGate.current.anySender, isFalse);

      expect(await counts(), before);

      // A refund changes only the plan too.
      verifier.answer(
        PlusProducts.yearly,
        () => verified(
          PlusProducts.yearly,
          revoked: true,
          expiresAt: DateTime(2027, 6, 1),
        ),
      );
      store.emit([fakePurchase(PlusProducts.yearly, id: 'refunded')]);
      await s.settled();
      expect(c.read(entitlementProvider).isPlus, isFalse);
      expect(await counts(), before);
    });

    test('billing code has no access to the database or backups', () {
      final dir = Directory('lib/core/billing');
      final files = [
        ...dir.listSync().whereType<File>().where(
          (f) => f.path.endsWith('.dart'),
        ),
        File('lib/core/entitlement/entitlement.dart'),
      ];
      expect(files, isNotEmpty);
      for (final f in files) {
        final imports = f.readAsLinesSync().where(
          (l) => l.trimLeft().startsWith('import '),
        );
        for (final line in imports) {
          expect(
            line,
            isNot(
              anyOf(
                contains('package:drift'),
                contains('package:sqlite'),
                contains('data/local'),
                contains('/backup/'),
                contains('path_provider'),
                contains('dart:io'),
              ),
            ),
            reason: '${f.path} must not reach app data',
          );
        }
      }
    });
  });
}
