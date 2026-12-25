import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/billing/products.dart';

import '../../qa/harness.dart';
import 'support/fake_plus_service.dart';

/// Goldens for the Plus paywall (#652). Refresh on purpose with:
///   flutter test test/features/plus/plus_paywall_golden_test.dart --update-goldens
///
/// The beta (mock billing) paywall must look exactly as it did before store
/// billing existed: its two masters were taken before the store paywall was
/// added. The store ones are the light, dark and large-text pictures for the
/// review, with synthetic AED and INR prices (no price is decided yet).
void main() {
  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';
    testWidgets('mock paywall golden $mode', (tester) async {
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/plus',
        dark: dark,
        size: const Size(393, 1400),
        dpr: 1,
      );
      try {
        await app.settle(6);
        final errors = app.errors.drain();
        app.errors.uninstall();
        expect(errors, isEmpty);
        await expectLater(
          find.byType(WidgetsApp),
          matchesGoldenFile('goldens/paywall_mock_$mode.png'),
        );
      } finally {
        await shutDown(tester);
      }
    });
  }

  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);
  final shots = <(String, FakePlusService Function(), bool, double, double)>[
    ('store_offers_light', FakePlusService.new, false, 1, 1720),
    ('store_offers_dark', FakePlusService.new, true, 1, 1720),
    ('store_offers_large_text', FakePlusService.new, false, 2, 3300),
    (
      'store_offers_inr_light',
      () => FakePlusService(offers: inrOffers),
      false,
      1,
      1720,
    ),
    (
      'store_plus_light',
      () => FakePlusService(current: plusFrom(PlusProducts.yearly)),
      false,
      1,
      1500,
    ),
    (
      'store_plus_dark',
      () => FakePlusService(current: plusFrom(PlusProducts.yearly)),
      true,
      1,
      1500,
    ),
    (
      'store_grace_light',
      () => FakePlusService(
        current: plusFrom(PlusProducts.yearly, inGracePeriod: true),
      ),
      false,
      1,
      1600,
    ),
    (
      'store_trial_large_text',
      () => FakePlusService(
        current: plusFrom(PlusProducts.yearly, inTrial: true),
      ),
      false,
      2,
      3100,
    ),
  ];
  for (final (name, service, dark, scale, height) in shots) {
    testWidgets('store paywall golden $name', (tester) async {
      final h = await launchStore(
        tester,
        service: service(),
        dark: dark,
        textScale: scale,
        size: Size(393, height),
      );
      try {
        await h.settle(6);
        final errors = h.errors();
        h.app.errors.uninstall();
        expect(errors, isEmpty);
        await expectLater(
          find.byType(WidgetsApp),
          matchesGoldenFile('goldens/paywall_$name.png'),
        );
      } finally {
        await shutDown(tester);
      }
    }, variant: ios);
  }
}
