import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/billing/billing_config.dart';
import 'package:pulse/core/billing/products.dart';
import 'package:pulse/main.dart' as app;

import 'qa/qa_driver.dart';

/// Pulse Plus bought through StoreKit on an iPhone simulator, with no App
/// Store account (#655). Run by .github/workflows/ios-billing.yml; guide in
/// docs/BILLING.md ("iOS StoreKit test").
///
/// Needs a store build (`--dart-define=PULSE_BILLING=store`) and the local
/// StoreKit configuration ios/Runner/Pulse.storekit applied to the
/// simulator. Without either it FAILS: it never passes by skipping.
///
/// Covered here: the store answers with both products at the prices in
/// Pulse.storekit; the paywall shows both offers with the store's price and
/// the free week; Continue on yearly starts the purchase and the App Store
/// sheet comes up. NOT covered here (the system sheet can't be tapped from a
/// Flutter test, and SKTestSession needs a native XCTest): confirming the
/// sheet, "You have Plus" after a real purchase, restore after reinstall,
/// expiry. docs/BILLING.md lists what covers those, and what can only be
/// tested once the store accounts exist.
///
/// The paywall's store widgets are built in #652
/// (lib/features/plus/plus_store_paywall.dart); the keys below are the
/// contract this test relies on, named as that screen names them.
abstract final class BillingKeys {
  /// The store paywall itself (not the beta paywall).
  static const paywall = Key('store_paywall');

  /// One tile per store product, holding the store's own price string.
  static Key offer(String productId) => Key('store_offer_$productId');

  /// The free-trial sentence ("Free for 7 days, then ..."), shown only when
  /// the store says the person is eligible.
  static const introOffer = Key('store_intro_offer');

  /// Starts the purchase of the selected offer.
  static const continueButton = Key('store_continue');

  /// Plan details, shown once the person has Plus ("You have Plus").
  static const active = Key('store_plan');

  /// Purchase states shown on the paywall.
  static const pending = Key('store_pending');
  static const error = Key('store_failed');

  static const restore = Key('store_restore');
  static const manage = Key('store_manage');
}

/// Placeholder prices in ios/Runner/Pulse.storekit (storefront United Arab
/// Emirates). test/billing/products_match_test.dart checks they match the
/// file, so a change there can't silently break this test.
const storekitYearlyPrice = '149.99';
const storekitMonthlyPrice = '19.99';
const storekitCurrency = 'AED';

const _expectedPrice = {
  PlusProducts.yearly: storekitYearlyPrice,
  PlusProducts.monthly: storekitMonthlyPrice,
};

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('Pulse Plus through StoreKit (local configuration)', (t) async {
    final semantics = t.ensureSemantics();
    final qa = Qa(t);
    await qa.init();
    final results = <String, String>{};

    /// Runs one step and prints `BILLING_RESULT <id> PASS|FAIL`. A failed
    /// step fails the test; the steps after it are printed as NOT_RUN.
    Future<void> step(String id, Future<void> Function() body) async {
      if (results.values.any((r) => r.startsWith('FAIL'))) {
        results[id] = 'NOT_RUN';
        // ignore: avoid_print
        print('BILLING_RESULT $id NOT_RUN');
        return;
      }
      try {
        await body().timeout(
          const Duration(minutes: 4),
          onTimeout: () => throw TestFailure('Stuck. Saw: ${qa.screen}'),
        );
        results[id] = 'PASS';
      } on Object catch (e) {
        results[id] = 'FAIL ${'$e'.split('\n').take(6).join(' ')}';
        await qa.shot('FAILED_$id');
      }
      // ignore: avoid_print
      print('BILLING_RESULT $id ${results[id]}');
    }

    await step('store_build', () async {
      expect(
        compiledBillingMode,
        BillingMode.store,
        reason:
            'This test needs a store build: run it with '
            '--dart-define=PULSE_BILLING=store.',
      );
    });

    await step('storekit_products', () async {
      final store = InAppPurchase.instance;
      expect(
        await store.isAvailable(),
        isTrue,
        reason: 'StoreKit says the App Store is not available.',
      );
      final res = await store.queryProductDetails(PlusProducts.all);
      if (res.notFoundIDs.isNotEmpty || res.productDetails.isEmpty) {
        throw TestFailure(
          'StoreKit configuration ios/Runner/Pulse.storekit is NOT applied to '
          'this simulator: the App Store did not know ${res.notFoundIDs} '
          '(error: ${res.error?.message}). The test cannot prove anything '
          'without it, so it fails. See docs/BILLING.md, "iOS StoreKit test".',
        );
      }
      final byId = {for (final p in res.productDetails) p.id: p};
      expect(byId.keys.toSet(), PlusProducts.all);
      for (final id in PlusProducts.ordered) {
        final p = byId[id]!;
        qa.note('$id: price "${p.price}" raw ${p.rawPrice} ${p.currencyCode}');
        expect(p.currencyCode, storekitCurrency, reason: '$id currency');
        expect(
          p.rawPrice,
          closeTo(double.parse(_expectedPrice[id]!), 0.001),
          reason: '$id price',
        );
        expect(p.price, contains(_expectedPrice[id]), reason: '$id label');
      }
    });

    await step('open_paywall', () async {
      unawaited(app.main());
      // A new install: the welcome page, then the demo (as journeys_test).
      final welcome = find.byKey(const Key('welcome_demo'));
      if (await qa.waitFor(
        welcome,
        max: const Duration(seconds: 60),
        tappable: true,
      )) {
        await qa.tap(welcome, 'Look around the demo (welcome)');
      }
      final firstScreen = find.byKey(const Key('demo_start'));
      final home = find.byKey(const Key('quick_add'));
      if (!await qa.waitFor(firstScreen, max: const Duration(seconds: 30))) {
        await qa.see(home, 'the first screen', max: const Duration(seconds: 5));
      }
      await qa.answerPrompts();
      await qa.go('/plus');
      await qa.see(
        find.byKey(BillingKeys.paywall),
        'the store paywall (Key(\'store_paywall\'), #652)',
        max: const Duration(seconds: 15),
      );
      await qa.shot('paywall');
    });

    await step('paywall_store_offers', () async {
      for (final id in PlusProducts.ordered) {
        final tile = find.byKey(BillingKeys.offer(id));
        if (!await qa.scrollTo(tile)) {
          throw TestFailure(
            'No offer tile for $id (Key(\'store_offer_$id\'), #652). '
            'Saw: ${qa.screen}',
          );
        }
        final priceText = find.descendant(
          of: tile,
          matching: find.textContaining(_expectedPrice[id]!),
        );
        await qa.see(
          priceText,
          'the store price ${_expectedPrice[id]} for $id',
          max: const Duration(seconds: 5),
        );
      }
      // The beta's test-checkout line must not show in a store build.
      expect(
        find.textContaining('billing is a test').evaluate(),
        isEmpty,
        reason: 'The store paywall still shows the beta test-checkout line.',
      );
      // A fresh simulator has never had the free week, so it is eligible.
      final intro = find.byKey(BillingKeys.introOffer);
      if (!await qa.scrollTo(intro)) {
        throw TestFailure(
          'No free-week sentence (Key(\'store_intro_offer\')) though this '
          'simulator is eligible. Saw: ${qa.screen}',
        );
      }
      await qa.see(
        find.descendant(
          of: intro,
          matching: find.textContaining('7'),
          matchRoot: true,
        ),
        'the 7-day free trial in the intro sentence',
        max: const Duration(seconds: 5),
      );
      await qa.shot('offers');
    });

    await step('buy_yearly_starts_purchase', () async {
      // The App Store sheet is drawn by iOS over the app, which makes the
      // app inactive: that is how this test sees the sheet come up.
      final states = <AppLifecycleState>[];
      final listener = AppLifecycleListener(onStateChange: states.add);
      try {
        await qa.tap(
          find.byKey(BillingKeys.offer(PlusProducts.yearly)),
          'the yearly offer',
        );
        await qa.tap(find.byKey(BillingKeys.continueButton), 'Continue');
        final sheetUp = await qa.until(
          () => states.contains(AppLifecycleState.inactive),
          max: const Duration(seconds: 30),
        );
        await qa.shot('purchase_sheet');
        expect(
          find.byKey(BillingKeys.error).evaluate(),
          isEmpty,
          reason: 'The paywall showed a purchase error. Saw: ${qa.screen}',
        );
        expect(
          sheetUp,
          isTrue,
          reason:
              'Continue did not bring up the App Store sheet (the app never '
              'went inactive). States: $states. Saw: ${qa.screen}',
        );
      } finally {
        listener.dispose();
      }
    });

    // Confirming the system sheet needs a person or SKTestSession, so this
    // is reported, never assumed. If a later setup confirms it (see
    // docs/BILLING.md), "You have Plus" must follow.
    if (results['buy_yearly_starts_purchase'] == 'PASS') {
      final confirmed = await qa.waitFor(
        find.byKey(BillingKeys.active),
        max: const Duration(seconds: 20),
      );
      final r = confirmed
          ? 'PASS'
          : 'NOT_COVERED the App Store sheet was not confirmed (no SKTestSession)';
      // ignore: avoid_print
      print('BILLING_RESULT purchase_confirmed $r');
      if (confirmed) await qa.shot('you_have_plus');
    }

    // ignore: avoid_print
    print(
      'BILLING_SUMMARY ${results.values.where((r) => r == 'PASS').length}'
      '/${results.length} steps passed',
    );
    semantics.dispose();
    qa.dispose();
    final failed = {
      for (final e in results.entries)
        if (e.value != 'PASS') e.key: e.value,
    };
    expect(failed, isEmpty, reason: 'Billing steps that did not pass');
  });
}
