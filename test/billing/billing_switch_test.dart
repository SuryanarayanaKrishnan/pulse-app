import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase_platform_interface/in_app_purchase_platform_interface.dart';
import 'package:pulse/core/billing/billing_config.dart';
import 'package:pulse/core/billing/products.dart';
import 'package:pulse/core/billing/store_entitlement_service.dart';
import 'package:pulse/core/entitlement/entitlement.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeStorePlatform store;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    store = FakeStorePlatform(
      products: [
        fakeProduct(PlusProducts.monthly, price: 'AED 19.99', rawPrice: 19.99),
        fakeProduct(PlusProducts.yearly),
      ],
    );
    InAppPurchasePlatform.instance = store;
  });

  ProviderContainer container(BillingMode mode) {
    final c = ProviderContainer(
      overrides: [
        billingModeProvider.overrideWithValue(mode),
        storePlatformProvider.overrideWithValue(() => store),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('a build without the define is the beta (mock) billing', () {
    expect(compiledBillingMode, BillingMode.mock);
  });

  group('billing off (default)', () {
    test('uses the beta service and its placeholder offers', () async {
      store.failOnUse = true;
      final c = container(BillingMode.mock);
      expect(c.read(entitlementServiceProvider), isA<MockEntitlementService>());
      final offers = await c.read(plusOffersProvider.future);
      expect(offers, plusOffers);
      expect(offers.every((o) => !o.fromStore), isTrue);
    });

    test(
      'loading, buying, restoring and cancelling never touch the store',
      () async {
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
        await n.purchase(plusOffers.last);
        expect(c.read(entitlementProvider).isPlus, isTrue);
        await n.restore();
        expect(c.read(entitlementProvider).isPlus, isTrue);
        await n.cancel();
        expect(c.read(entitlementProvider).isPlus, isFalse);
        expect(store.calls, 0);
      },
    );

    test('a beta Plus flag saved before this change still loads', () async {
      SharedPreferences.setMockInitialValues({
        'entitlement_plan': 'plus',
        'entitlement_offer': 'plus-yearly',
        'entitlement_since': '2026-12-17T10:00:00.000',
      });
      final e = await MockEntitlementService(delay: Duration.zero).load();
      expect(e.isPlus, isTrue);
      expect(e.offerId, 'plus-yearly');
      expect(e.mock, isTrue);
      expect(e.source, EntitlementSource.mock);
    });
  });

  group('billing on (store build)', () {
    test('uses the store service', () {
      final c = container(BillingMode.store);
      expect(
        c.read(entitlementServiceProvider),
        isA<StoreEntitlementService>(),
      );
    });

    test('creating the store service touches nothing', () {
      StoreEntitlementService(platform: () => store);
      expect(store.calls, 0);
    });

    test(
      'offers come from the store, yearly first, with store prices',
      () async {
        final c = container(BillingMode.store);
        final offers = await c.read(plusOffersProvider.future);
        expect(offers.map((o) => o.id), PlusProducts.ordered);
        expect(offers.first.priceLabel, 'AED 149.00');
        expect(offers.first.period, 'year');
        expect(offers.last.priceLabel, 'AED 19.99');
        expect(offers.last.rawPrice, 19.99);
        expect(offers.every((o) => o.fromStore), isTrue);
      },
    );

    test('shows the store currency as the store formats it (India)', () async {
      store.products = [
        fakeProduct(
          PlusProducts.yearly,
          price: '₹999.00',
          rawPrice: 999,
          currencyCode: 'INR',
        ),
      ];
      final offers = await StoreEntitlementService(platform: () => store)
          .offers();
      expect(offers.single.priceLabel, '₹999.00');
      expect(offers.single.currencyCode, 'INR');
    });

    test('a product missing from the store is left out', () async {
      store.products = [fakeProduct(PlusProducts.monthly)];
      final offers = await StoreEntitlementService(platform: () => store)
          .offers();
      expect(offers.map((o) => o.id), [PlusProducts.monthly]);
    });

    test('no offers when the store is unavailable', () async {
      store.available = false;
      final offers = await StoreEntitlementService(platform: () => store)
          .offers();
      expect(offers, isEmpty);
    });

    test('starts on free until the store says otherwise', () async {
      final e = await StoreEntitlementService(platform: () => store).load();
      expect(e.isPlus, isFalse);
    });
  });

  group('product ids', () {
    test('an id that is not a Plus product fails loudly', () {
      expect(
        () => PlusProducts.title('pulse_plus_weekly'),
        throwsArgumentError,
      );
      expect(
        () => PlusProducts.period('pulse_plus_weekly'),
        throwsArgumentError,
      );
    });

    test('store offers carry no placeholder AED price', () async {
      final offers = await StoreEntitlementService(platform: () => store)
          .offers();
      expect(offers, isNotEmpty);
      expect(offers.every((o) => o.priceAed == null), isTrue);
    });
  });
}
