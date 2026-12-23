import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/billing/products.dart';

/// The store set-up must match the code exactly (#655, #657): the iOS
/// StoreKit test configuration, the owner's runbook and the StoreKit
/// integration test all name the products in lib/core/billing/products.dart.
/// A store product id can never be reused once created, so a typo found
/// here saves a product.
void main() {
  const storekitPath = 'ios/Runner/Pulse.storekit';
  const runbookPath = 'docs/BILLING.md';
  const schemesDir = 'ios/Runner.xcodeproj/xcshareddata/xcschemes';
  const billingScheme = '$schemesDir/RunnerBilling.xcscheme';
  const shippingScheme = '$schemesDir/Runner.xcscheme';
  const storekitRef = '../Runner/Pulse.storekit';

  Map<String, dynamic> storekit() =>
      jsonDecode(File(storekitPath).readAsStringSync()) as Map<String, dynamic>;

  List<Map<String, dynamic>> subscriptions(Map<String, dynamic> sk) => [
    for (final g in sk['subscriptionGroups'] as List)
      for (final s in (g as Map)['subscriptions'] as List)
        (s as Map).cast<String, dynamic>(),
  ];

  group('ios/Runner/Pulse.storekit', () {
    test('is a StoreKit configuration Xcode can read', () {
      final sk = storekit();
      expect(sk['version'], {'major': 4, 'minor': 0});
      expect(sk['identifier'], isA<String>());
      expect(sk['settings'], isA<Map>());
    });

    test('has exactly the product ids in products.dart', () {
      final sk = storekit();
      final ids = [
        for (final s in subscriptions(sk)) s['productID'] as String,
        for (final p in sk['products'] as List) (p as Map)['productID'],
        for (final p in sk['nonRenewingSubscriptions'] as List)
          (p as Map)['productID'],
      ];
      expect(ids.toSet(), PlusProducts.all);
      expect(ids, hasLength(PlusProducts.all.length), reason: 'duplicates');
    });

    test('one subscription group named as in products.dart', () {
      final groups = storekit()['subscriptionGroups'] as List;
      expect(groups, hasLength(1));
      final g = groups.single as Map;
      expect(g['name'], PlusProducts.appleGroup);
      for (final s in subscriptions(storekit())) {
        expect(s['subscriptionGroupID'], g['id'], reason: s['productID']);
        expect(s['type'], 'RecurringSubscription', reason: s['productID']);
      }
    });

    test('periods match products.dart (year and month)', () {
      const iso = {'year': 'P1Y', 'month': 'P1M'};
      for (final s in subscriptions(storekit())) {
        final id = s['productID'] as String;
        expect(
          s['recurringSubscriptionPeriod'],
          iso[PlusProducts.period(id)],
          reason: id,
        );
      }
    });

    test('a 1-week free trial on yearly only', () {
      final byId = {
        for (final s in subscriptions(storekit())) s['productID']: s,
      };
      final intro = byId[PlusProducts.yearly]!['introductoryOffer'] as Map;
      expect(intro['paymentMode'], 'free');
      expect(intro['subscriptionPeriod'], 'P1W');
      expect(byId[PlusProducts.monthly]!['introductoryOffer'], isNull);
    });

    test('prices are marked as placeholders', () {
      for (final s in subscriptions(storekit())) {
        expect(s['referenceName'], contains('PLACEHOLDER'));
        for (final l in s['localizations'] as List) {
          expect((l as Map)['description'], contains('PLACEHOLDER'));
        }
      }
    });

    test('prices match what the StoreKit integration test expects', () {
      final src = File('integration_test/billing_storekit_test.dart')
          .readAsStringSync();
      String constant(String name) =>
          RegExp("const $name = '([^']+)';").firstMatch(src)!.group(1)!;
      final byId = {
        for (final s in subscriptions(storekit())) s['productID']: s,
      };
      expect(
        byId[PlusProducts.yearly]!['displayPrice'],
        constant('storekitYearlyPrice'),
      );
      expect(
        byId[PlusProducts.monthly]!['displayPrice'],
        constant('storekitMonthlyPrice'),
      );
      expect(storekit()['settings']['_storefront'], 'ARE');
      expect(constant('storekitCurrency'), 'AED');
    });
  });

  group('StoreKit test scheme', () {
    test('RunnerBilling points at Pulse.storekit; the file resolves', () {
      final s = File(billingScheme).readAsStringSync();
      final refs = RegExp(
        r'<StoreKitConfigurationFileReference\s+identifier\s*=\s*"([^"]+)"',
      ).allMatches(s).map((m) => m.group(1)).toList();
      expect(refs, isNotEmpty);
      expect(refs.toSet(), {storekitRef});
      // Xcode resolves the path from the .xcodeproj folder.
      final resolved = File(
        Uri.directory('${Directory.current.path}/ios/Runner.xcodeproj/')
            .resolve(storekitRef)
            .toFilePath(),
      );
      expect(resolved.existsSync(), isTrue, reason: resolved.path);
      expect(
        RegExp(
          r'<LaunchAction[\s\S]*StoreKitConfigurationFileReference[\s\S]*'
          r'</LaunchAction>',
        ).hasMatch(s),
        isTrue,
        reason: 'the Run (launch) action must carry it',
      );
    });

    test('the shipping scheme and app never carry the test file', () {
      expect(
        File(shippingScheme).readAsStringSync(),
        isNot(contains('StoreKitConfiguration')),
        reason: 'Runner.xcscheme is the shipping scheme',
      );
      // Not in the Xcode project at all, so it can't be copied into the app.
      expect(
        File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync(),
        isNot(contains('.storekit')),
      );
    });

    test('RunnerBilling is Runner plus the StoreKit file, nothing else', () {
      final billing = File(billingScheme).readAsStringSync().replaceAll(
        RegExp(
          r'[ \t]*<StoreKitConfigurationFileReference[\s\S]*?'
          r'</StoreKitConfigurationFileReference>\r?\n',
        ),
        '',
      );
      expect(
        billing,
        File(shippingScheme).readAsStringSync(),
        reason:
            'Runner.xcscheme changed: copy it to RunnerBilling.xcscheme and '
            'add the StoreKitConfigurationFileReference back (docs/BILLING.md).',
      );
    });
  });

  group('docs/BILLING.md', () {
    test('names exactly the product ids in products.dart', () {
      final doc = File(runbookPath).readAsStringSync();
      final named = RegExp(r'`(pulse_plus_[a-z0-9_]+)`')
          .allMatches(doc)
          .map((m) => m.group(1)!)
          .toSet();
      expect(named, PlusProducts.all);
    });

    test('names the subscription group', () {
      expect(
        File(runbookPath).readAsStringSync(),
        contains('`${PlusProducts.appleGroup}`'),
      );
    });

    test('has no prices yet (undecided)', () {
      final doc = File(runbookPath).readAsStringSync();
      // The only amounts allowed are the store fees and the test file's
      // marked placeholders.
      final amounts = RegExp(r'(AED|INR|₹|Rs\.?)\s?\d')
          .allMatches(doc)
          .map((m) => m.group(0))
          .toList();
      expect(amounts, isEmpty, reason: 'no UAE or India prices in the runbook');
    });
  });
}
