// Purchase flow for store billing (#650): every outcome, completion exactly
// once, one purchase at a time, restarts, and the Play purchase parameters.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:in_app_purchase_platform_interface/in_app_purchase_platform_interface.dart';
import 'package:pulse/core/billing/billing_config.dart';
import 'package:pulse/core/billing/billing_contracts.dart';
import 'package:pulse/core/billing/products.dart';
import 'package:pulse/core/billing/store_entitlement_service.dart';
import 'package:pulse/core/entitlement/entitlement.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeStorePlatform store;
  late FakeVerifier verifier;
  late MemoryEntitlementCache cache;
  late DateTime clock;
  final yearlyEnd = DateTime(2028, 1, 10);
  final monthlyEnd = DateTime(2027, 2, 10);

  StoreEntitlementService service({
    Duration purchaseTimeout = const Duration(minutes: 10),
  }) {
    final s = StoreEntitlementService(
      platform: () => store,
      verifier: verifier,
      cache: cache,
      now: () => clock,
      purchaseTimeout: purchaseTimeout,
      restoreQuietPeriod: const Duration(milliseconds: 20),
    );
    addTearDown(s.dispose);
    return s;
  }

  const yearlyOffer = PlusOffer(PlusProducts.yearly, 'Yearly', null, 'year');
  const monthlyOffer = PlusOffer(
    PlusProducts.monthly,
    'Monthly',
    null,
    'month',
  );

  /// The store answers a buy with [status] on the stream.
  void answerBuys(PurchaseStatus status, {IAPError? error}) {
    store.onBuy = (param) => scheduleMicrotask(
      () => store.emit([
        fakePurchase(
          param.productDetails.id,
          status: status,
          error: error,
          pendingComplete: status != PurchaseStatus.canceled,
        ),
      ]),
    );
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
    verifier = FakeVerifier()
      ..answer(
        PlusProducts.yearly,
        () => verified(PlusProducts.yearly, expiresAt: yearlyEnd),
      )
      ..answer(
        PlusProducts.monthly,
        () => verified(PlusProducts.monthly, expiresAt: monthlyEnd),
      );
    cache = MemoryEntitlementCache();
  });

  group('success', () {
    test('buys the store product from offers, unlocks, caches and '
        'completes once', () async {
      answerBuys(PurchaseStatus.purchased);
      final s = service();
      final changes = <Entitlement>[];
      s.changes.listen(changes.add);

      final e = await s.purchase(yearlyOffer);

      expect(e.isPlus, isTrue);
      expect(e.offerId, PlusProducts.yearly);
      expect(e.mock, isFalse);
      expect(e.expiresAt, yearlyEnd);
      expect(store.bought.single.productDetails.id, PlusProducts.yearly);
      expect(store.bought.single.productDetails.price, 'AED 149.00');
      expect(store.completedCount('order-${PlusProducts.yearly}'), 1);
      final c = await cache.read();
      expect(c?.productId, PlusProducts.yearly);
      expect(c?.lastVerifiedAt, clock);
      expect(c?.expiresAt, yearlyEnd);
      await s.settled();
      expect(changes.last.isPlus, isTrue);
    });

    test('monthly works the same way', () async {
      answerBuys(PurchaseStatus.purchased);
      final e = await service().purchase(monthlyOffer);
      expect(e.offerId, PlusProducts.monthly);
      expect(store.completed.single.productID, PlusProducts.monthly);
    });

    test('the intro offer (trial) is what the store reports', () async {
      verifier.answer(
        PlusProducts.yearly,
        () => verified(
          PlusProducts.yearly,
          inTrial: true,
          expiresAt: DateTime(2027, 1, 17),
        ),
      );
      answerBuys(PurchaseStatus.purchased);
      final e = await service().purchase(yearlyOffer);
      expect(e.isPlus, isTrue);
      expect(e.inTrial, isTrue);
      expect(e.expiresAt, DateTime(2027, 1, 17));
    });

    test('subscribes to the stream on first use, once', () async {
      final s = service();
      expect(store.streamReads, 0);
      await s.offers();
      expect(store.streamReads, 1);
      answerBuys(PurchaseStatus.purchased);
      await s.purchase(yearlyOffer);
      await s.restore();
      expect(store.streamReads, 1);
    });
  });

  group('outcomes that unlock nothing', () {
    test('cancel throws PurchaseCancelled, stays free, completes nothing '
        'the store did not ask for', () async {
      answerBuys(PurchaseStatus.canceled);
      final s = service();
      await expectLater(
        s.purchase(yearlyOffer),
        throwsA(isA<PurchaseCancelled>()),
      );
      expect(s.current.isPlus, isFalse);
      expect(store.completed, isEmpty);
      expect(await cache.read(), isNull);
    });

    test('error throws PurchaseFailed in plain words, finishes the failed '
        'transaction, and a retry starts a new buy', () async {
      answerBuys(
        PurchaseStatus.error,
        error: IAPError(
          source: 'app_store',
          code: 'purchase_error',
          message: 'BillingResponse.error',
        ),
      );
      final s = service();
      Object? thrown;
      try {
        await s.purchase(yearlyOffer);
      } catch (e) {
        thrown = e;
      }
      expect(thrown, isA<PurchaseFailed>());
      final message = (thrown! as PurchaseFailed).message;
      expect(message, isNot(contains('BillingResponse')));
      expect(message, contains('try again'));
      expect(s.current.isPlus, isFalse);
      // iOS needs failed transactions finished.
      expect(store.completed.single.status, PurchaseStatus.error);

      answerBuys(PurchaseStatus.purchased);
      final e = await s.purchase(yearlyOffer);
      expect(e.isPlus, isTrue);
      expect(store.bought, hasLength(2));
    });

    test('a network error says so', () async {
      answerBuys(
        PurchaseStatus.error,
        error: IAPError(
          source: 'google_play',
          code: 'purchase_error',
          message: 'BillingResponse.networkError',
        ),
      );
      await expectLater(
        service().purchase(yearlyOffer),
        throwsA(
          isA<PurchaseFailed>().having(
            (f) => f.message,
            'message',
            contains('connection'),
          ),
        ),
      );
    });

    test(
      'a plan the store does not list fails without opening the store',
      () async {
        store.products = [fakeProduct(PlusProducts.monthly)];
        await expectLater(
          service().purchase(yearlyOffer),
          throwsA(isA<PurchaseFailed>()),
        );
        expect(store.bought, isEmpty);
      },
    );

    test('a beta offer id is never sold in a store build', () async {
      await expectLater(
        service().purchase(plusOffers.last),
        throwsA(isA<PurchaseFailed>()),
      );
      expect(store.bought, isEmpty);
    });

    test('a buy call that throws becomes PurchaseFailed', () async {
      store.buyError = StateError('storekit_duplicate_product_object');
      await expectLater(
        service().purchase(yearlyOffer),
        throwsA(isA<PurchaseFailed>()),
      );
    });
  });

  group('pending', () {
    test('pending, then success later through changes', () async {
      answerBuys(PurchaseStatus.pending);
      final s = service();
      final changes = <Entitlement>[];
      s.changes.listen(changes.add);

      await expectLater(
        s.purchase(yearlyOffer),
        throwsA(isA<PurchasePending>()),
      );
      expect(s.current.isPlus, isFalse);
      expect(s.hasPendingPurchase, isTrue);
      expect(store.completed, isEmpty);

      store.emit([fakePurchase(PlusProducts.yearly)]);
      await s.settled();
      await pumpEventQueue();
      expect(s.current.isPlus, isTrue);
      expect(s.hasPendingPurchase, isFalse);
      expect(changes.single.isPlus, isTrue);
      expect(store.completedCount('order-${PlusProducts.yearly}'), 1);
    });

    test('pending, then failure later: nothing unlocks', () async {
      answerBuys(PurchaseStatus.pending);
      final s = service();
      await expectLater(
        s.purchase(yearlyOffer),
        throwsA(isA<PurchasePending>()),
      );
      store.emit([
        fakePurchase(
          PlusProducts.yearly,
          status: PurchaseStatus.error,
          error: IAPError(source: 'app_store', code: 'x', message: 'declined'),
        ),
      ]);
      await s.settled();
      expect(s.current.isPlus, isFalse);
      expect(s.hasPendingPurchase, isFalse);
      expect(await cache.read(), isNull);
      expect(store.completed.single.status, PurchaseStatus.error);
    });

    test('no answer within the time limit reads as pending; the later '
        'answer still unlocks', () async {
      final s = service(purchaseTimeout: const Duration(milliseconds: 30));
      await expectLater(
        s.purchase(yearlyOffer),
        throwsA(isA<PurchasePending>()),
      );
      // A new purchase may start after the timeout.
      answerBuys(PurchaseStatus.purchased);
      store.emit([fakePurchase(PlusProducts.yearly)]);
      await s.settled();
      expect(s.current.isPlus, isTrue);
    });
  });

  group('already owned', () {
    test('Play refuses to start (already owned): treated as restore', () async {
      store
        ..buyStarts = false
        ..restorable = [
          fakePurchase(PlusProducts.yearly, pendingComplete: false),
        ];
      final e = await service().purchase(yearlyOffer);
      expect(e.isPlus, isTrue);
      expect(e.offerId, PlusProducts.yearly);
      expect(store.restores, 1);
      expect(store.completed, isEmpty);
    });

    test(
      'an already-owned error on the stream is treated as restore',
      () async {
        answerBuys(
          PurchaseStatus.error,
          error: IAPError(
            source: 'google_play',
            code: 'purchase_error',
            message: 'BillingResponse.itemAlreadyOwned',
          ),
        );
        store.restorable = [
          fakePurchase(PlusProducts.yearly, pendingComplete: false),
        ];
        final e = await service().purchase(yearlyOffer);
        expect(e.isPlus, isTrue);
        expect(store.restores, 1);
      },
    );

    test('refused to start and nothing owned: a plain failure', () async {
      store
        ..buyStarts = false
        ..restorable = [];
      await expectLater(
        service().purchase(yearlyOffer),
        throwsA(isA<PurchaseFailed>()),
      );
    });

    test(
      'App Store: buying an owned plan returns the owned transaction',
      () async {
        store.onBuy = (_) => scheduleMicrotask(
          () => store.emit([
            fakePurchase(PlusProducts.yearly, pendingComplete: false),
          ]),
        );
        final e = await service().purchase(yearlyOffer);
        expect(e.isPlus, isTrue);
        expect(store.completed, isEmpty);
      },
    );
  });

  group('one purchase at a time', () {
    test('a double tap joins the running purchase: one buy', () async {
      final s = service();
      final a = s.purchase(yearlyOffer);
      final b = s.purchase(yearlyOffer);
      await pumpEventQueue();
      expect(store.bought, hasLength(1));
      store.emit([fakePurchase(PlusProducts.yearly)]);
      final results = await Future.wait([a, b]);
      expect(results.every((e) => e.isPlus), isTrue);
      expect(store.bought, hasLength(1));
      expect(store.completed, hasLength(1));
    });

    test('the other plan while one runs is refused, no second buy', () async {
      final s = service();
      final a = s.purchase(yearlyOffer);
      await expectLater(
        s.purchase(monthlyOffer),
        throwsA(isA<PurchaseFailed>()),
      );
      await pumpEventQueue();
      expect(store.bought.single.productDetails.id, PlusProducts.yearly);
      store.emit([fakePurchase(PlusProducts.yearly)]);
      expect((await a).offerId, PlusProducts.yearly);
    });
  });

  group('completes exactly once', () {
    test('the same purchase delivered twice is completed once', () async {
      answerBuys(PurchaseStatus.purchased);
      final s = service();
      await s.purchase(yearlyOffer);
      store.emit([fakePurchase(PlusProducts.yearly)]);
      store.emit([
        fakePurchase(PlusProducts.yearly, status: PurchaseStatus.restored),
      ]);
      await s.settled();
      expect(store.completedCount('order-${PlusProducts.yearly}'), 1);
    });

    test('a purchase delivered twice at once is completed once', () async {
      final s = service();
      await s.offers();
      final p = fakePurchase(PlusProducts.yearly);
      store.emit([p, p]);
      await s.settled();
      expect(store.completed, hasLength(1));
    });

    test('a failed completion is retried on the next delivery', () async {
      store.completeErrorOnce = StateError('network');
      answerBuys(PurchaseStatus.purchased);
      final s = service();
      final e = await s.purchase(yearlyOffer);
      expect(e.isPlus, isTrue);
      expect(store.completed, isEmpty);
      // The store re-delivers what wasn't acknowledged (Play: on the next
      // restore; iOS: unfinished transactions on start).
      store.emit([fakePurchase(PlusProducts.yearly)]);
      await s.settled();
      expect(store.completedCount('order-${PlusProducts.yearly}'), 1);
    });

    test(
      'nothing the store did not mark for completion is completed',
      () async {
        final s = service();
        await s.offers();
        store.emit([fakePurchase(PlusProducts.yearly, pendingComplete: false)]);
        await s.settled();
        expect(s.current.isPlus, isTrue);
        expect(store.completed, isEmpty);
      },
    );
  });

  group('unverified purchases', () {
    test('never unlock and are never completed', () async {
      verifier.byProduct.clear(); // trusts nothing
      answerBuys(PurchaseStatus.purchased);
      final s = service();
      await expectLater(
        s.purchase(yearlyOffer),
        throwsA(isA<PurchaseFailed>()),
      );
      store.emit([
        fakePurchase(PlusProducts.yearly, status: PurchaseStatus.restored),
      ]);
      await s.settled();
      expect(s.current.isPlus, isFalse);
      expect(store.completed, isEmpty);
      expect(await cache.read(), isNull);
    });

    test('a verifier that throws counts as unverified', () async {
      verifier.throwError = StateError('bad signature');
      answerBuys(PurchaseStatus.purchased);
      final s = service();
      await expectLater(
        s.purchase(yearlyOffer),
        throwsA(isA<PurchaseFailed>()),
      );
      expect(store.completed, isEmpty);
      expect(s.current.isPlus, isFalse);
    });

    test('unknown products on the stream are ignored', () async {
      final s = service();
      await s.offers();
      store.emit([fakePurchase('someone_elses_product')]);
      await s.settled();
      expect(verifier.asked, isEmpty);
      expect(store.completed, isEmpty);
      expect(s.current.isPlus, isFalse);
    });

    test('the stand-in verifier trusts nothing in a release build', () async {
      const release = DebugPassThroughVerifier(releaseMode: true);
      expect(await release.verify(fakePurchase(PlusProducts.yearly)), isNull);
      final s = StoreEntitlementService(
        platform: () => store,
        verifier: release,
        cache: cache,
        restoreQuietPeriod: const Duration(milliseconds: 20),
      );
      addTearDown(s.dispose);
      answerBuys(PurchaseStatus.purchased);
      await expectLater(
        s.purchase(yearlyOffer),
        throwsA(isA<PurchaseFailed>()),
      );
      expect(store.completed, isEmpty);
    });

    test('the stand-in verifier in debug accepts only Plus products', () async {
      const debug = DebugPassThroughVerifier(releaseMode: false);
      final v = await debug.verify(
        fakePurchase(PlusProducts.yearly, source: 'google_play'),
      );
      expect(v?.productId, PlusProducts.yearly);
      expect(v?.source, EntitlementSource.play);
      expect(v?.purchasedAt, DateTime(2027, 1, 1));
      expect(await debug.verify(fakePurchase('other')), isNull);
    });
  });

  group('app restart mid-purchase', () {
    test('a purchase that finishes while the app is closed unlocks on the '
        'next start, completed once', () async {
      final first = service();
      final pending = first.purchase(yearlyOffer);
      await pumpEventQueue();
      expect(store.bought, hasLength(1));
      final outcome = expectLater(pending, throwsA(isA<PurchasePending>()));
      await first.dispose(); // app killed before the store answered
      await outcome;

      // Next start: the store re-delivers the unfinished purchase.
      store.onRestore = () => store.emit([fakePurchase(PlusProducts.yearly)]);
      final second = service();
      final loaded = await second.load();
      expect(loaded.isPlus, isFalse); // nothing cached yet
      await second.settled();
      expect(second.current.isPlus, isTrue);
      expect(store.completedCount('order-${PlusProducts.yearly}'), 1);
      expect((await cache.read())?.productId, PlusProducts.yearly);
    });

    test('a purchase that finished before the restart loads from the '
        'cache with no store call needed', () async {
      answerBuys(PurchaseStatus.purchased);
      await service().purchase(yearlyOffer);
      store.restoreError = StateError('offline');
      final again = service();
      final e = await again.load();
      expect(e.isPlus, isTrue);
      await again.settled();
      expect(again.current.isPlus, isTrue);
      expect(store.completed, hasLength(1));
    });
  });

  group('controller', () {
    ProviderContainer storeContainer() {
      final c = ProviderContainer(
        overrides: [
          billingModeProvider.overrideWithValue(BillingMode.store),
          storePlatformProvider.overrideWithValue(() => store),
          purchaseVerifierProvider.overrideWithValue(verifier),
          entitlementCacheProvider.overrideWithValue(cache),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    for (final (name, status, type) in [
      ('cancel', PurchaseStatus.canceled, isA<PurchaseCancelled>()),
      ('pending', PurchaseStatus.pending, isA<PurchasePending>()),
      ('error', PurchaseStatus.error, isA<PurchaseFailed>()),
    ]) {
      test('purchase rethrows on $name and keeps the plan', () async {
        answerBuys(
          status,
          error: status == PurchaseStatus.error
              ? IAPError(source: 'app_store', code: 'x', message: 'x')
              : null,
        );
        final c = storeContainer();
        final n = c.read(entitlementProvider.notifier);
        await n.loaded();
        await expectLater(n.purchase(yearlyOffer), throwsA(type));
        expect(c.read(entitlementProvider).isPlus, isFalse);
      });
    }

    test('a store purchase reaches the controller', () async {
      answerBuys(PurchaseStatus.purchased);
      final c = storeContainer();
      final n = c.read(entitlementProvider.notifier);
      await n.loaded();
      await n.purchase(yearlyOffer);
      expect(c.read(entitlementProvider).isPlus, isTrue);
      expect(c.read(entitlementProvider).mock, isFalse);
    });

    test('the store build wires the verifier and the cache', () {
      final c = storeContainer();
      final s = c.read(entitlementServiceProvider) as StoreEntitlementService;
      expect(s.verifier, same(verifier));
      expect(s.cache, same(cache));
    });

    test('mock mode: the beta checkout never throws and never touches the '
        'store', () async {
      store.failOnUse = true;
      final c = ProviderContainer(
        overrides: [
          billingModeProvider.overrideWithValue(BillingMode.mock),
          storePlatformProvider.overrideWithValue(() => store),
          entitlementServiceProvider.overrideWithValue(
            MockEntitlementService(delay: Duration.zero),
          ),
        ],
      );
      addTearDown(c.dispose);
      final n = c.read(entitlementProvider.notifier);
      await n.loaded();
      await n.purchase(plusOffers.first);
      expect(c.read(entitlementProvider).isPlus, isTrue);
      expect(c.read(entitlementProvider).mock, isTrue);
      expect(store.calls, 0);
    });
  });

  group('Google Play purchase parameters', () {
    PricingPhaseWrapper phase(int micros, String label, String period) =>
        PricingPhaseWrapper(
          billingCycleCount: micros == 0 ? 1 : 0,
          billingPeriod: period,
          formattedPrice: label,
          priceAmountMicros: micros,
          priceCurrencyCode: 'AED',
          recurrenceMode: micros == 0
              ? RecurrenceMode.finiteRecurring
              : RecurrenceMode.infiniteRecurring,
        );

    List<GooglePlayProductDetails> playProduct(
      String id, {
      bool trial = false,
      bool trialFirst = true,
    }) {
      final base = SubscriptionOfferDetailsWrapper(
        basePlanId: '$id-base',
        offerTags: const [],
        offerIdToken: 'token-$id-base',
        pricingPhases: [
          phase(
            id == PlusProducts.yearly ? 149000000 : 19990000,
            id == PlusProducts.yearly ? 'AED 149.00' : 'AED 19.99',
            id == PlusProducts.yearly ? 'P1Y' : 'P1M',
          ),
        ],
      );
      final intro = SubscriptionOfferDetailsWrapper(
        basePlanId: '$id-base',
        offerId: 'free-trial',
        offerTags: const [],
        offerIdToken: 'token-$id-trial',
        pricingPhases: [
          phase(0, 'Free', 'P1W'),
          phase(149000000, 'AED 149.00', 'P1Y'),
        ],
      );
      return GooglePlayProductDetails.fromProductDetails(
        ProductDetailsWrapper(
          description: id,
          name: id,
          productId: id,
          productType: ProductType.subs,
          title: id,
          subscriptionOfferDetails: [
            if (trial && trialFirst) intro,
            base,
            if (trial && !trialFirst) intro,
          ],
        ),
      );
    }

    GooglePlayPurchaseDetails playPurchase(String id) =>
        GooglePlayPurchaseDetails.fromPurchase(
          PurchaseWrapper(
            orderId: 'GPA.1',
            packageName: 'app.pulse',
            purchaseTime: 0,
            purchaseToken: 'purchase-token',
            signature: 'sig',
            products: [id],
            isAutoRenewing: true,
            originalJson: '{}',
            isAcknowledged: true,
            purchaseState: PurchaseStateWrapper.purchased,
          ),
        ).single;

    const adapter = StorePurchaseAdapter();

    test('the paywall shows the base plan price, not the trial', () {
      final entries = playProduct(PlusProducts.yearly, trial: true);
      expect(entries.first.price, 'Free'); // Play lists the trial first here
      expect(adapter.forDisplay(entries).price, 'AED 149.00');
    });

    test('the buy uses the free-trial offer when Play lists one', () {
      for (final trialFirst in [true, false]) {
        final entries = playProduct(
          PlusProducts.yearly,
          trial: true,
          trialFirst: trialFirst,
        );
        final param = adapter.param(
          adapter.forPurchase(entries),
        ) as GooglePlayPurchaseParam;
        expect(param.offerToken, 'token-${PlusProducts.yearly}-trial');
        expect(param.changeSubscriptionParam, isNull);
      }
    });

    test('no trial listed (not eligible): the base plan', () {
      final entries = playProduct(PlusProducts.yearly);
      final param = adapter.param(
        adapter.forPurchase(entries),
      ) as GooglePlayPurchaseParam;
      expect(param.offerToken, 'token-${PlusProducts.yearly}-base');
    });

    test('monthly to yearly replaces the old subscription, starting now', () {
      final yearly = adapter.forPurchase(playProduct(PlusProducts.yearly));
      final param = adapter.param(
        yearly,
        current: playPurchase(PlusProducts.monthly),
      ) as GooglePlayPurchaseParam;
      final change = param.changeSubscriptionParam!;
      expect(change.oldPurchaseDetails.productID, PlusProducts.monthly);
      expect(change.replacementMode, ReplacementMode.withTimeProration);
    });

    test('yearly to monthly waits for the paid year to end', () {
      final monthly = adapter.forPurchase(playProduct(PlusProducts.monthly));
      final param = adapter.param(
        monthly,
        current: playPurchase(PlusProducts.yearly),
      ) as GooglePlayPurchaseParam;
      expect(
        param.changeSubscriptionParam!.replacementMode,
        ReplacementMode.deferred,
      );
    });

    test('buying the plan already held is no switch', () {
      final yearly = adapter.forPurchase(playProduct(PlusProducts.yearly));
      final param = adapter.param(
        yearly,
        current: playPurchase(PlusProducts.yearly),
      ) as GooglePlayPurchaseParam;
      expect(param.changeSubscriptionParam, isNull);
    });

    test('App Store and the fake get a plain purchase param', () {
      final param = adapter.param(
        fakeProduct(PlusProducts.yearly),
        current: fakePurchase(PlusProducts.monthly),
      );
      expect(param, isNot(isA<GooglePlayPurchaseParam>()));
      expect(param.productDetails.id, PlusProducts.yearly);
    });

    test('the service passes the held Play purchase when switching', () async {
      store.products = [
        ...playProduct(PlusProducts.monthly),
        ...playProduct(PlusProducts.yearly, trial: true),
      ];
      final s = service();
      final offers = await s.offers();
      expect(offers.first.priceLabel, 'AED 149.00');
      final held = playPurchase(PlusProducts.monthly)
        ..status = PurchaseStatus.purchased;
      store.emit([held]);
      await s.settled();
      expect(s.current.offerId, PlusProducts.monthly);

      final buying = s.purchase(yearlyOffer);
      await pumpEventQueue();
      final param = store.bought.single as GooglePlayPurchaseParam;
      expect(param.offerToken, 'token-${PlusProducts.yearly}-trial');
      expect(param.changeSubscriptionParam?.oldPurchaseDetails, same(held));
      store.emit([fakePurchase(PlusProducts.yearly)]);
      expect((await buying).offerId, PlusProducts.yearly);
    });
  });
}
