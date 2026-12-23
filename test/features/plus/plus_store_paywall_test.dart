import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/billing/billing_config.dart';
import 'package:pulse/core/billing/billing_contracts.dart';
import 'package:pulse/core/billing/billing_links.dart';
import 'package:pulse/core/billing/products.dart';
import 'package:pulse/core/entitlement/entitlement.dart';
import 'package:pulse/core/theme/tokens.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/features/plus/plus_store_paywall.dart';

import '../../qa/harness.dart';
import 'support/fake_plus_service.dart';

final ios = TargetPlatformVariant.only(TargetPlatform.iOS);
final android = TargetPlatformVariant.only(TargetPlatform.android);

double _luminance(Color c) => c.computeLuminance();
double _contrast(Color a, Color b) {
  final la = _luminance(a), lb = _luminance(b);
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  // -------------------------------------------------------------------------
  group('sums and words', () {
    test(
      'yearly per-month line comes from the store price, in its currency',
      () {
        expect(perMonthLabel(aedOffers[1]), 'AED 12.42');
        expect(perMonthLabel(inrOffers[0]), '₹83.25');
        // A store label that leads with a symbol keeps the symbol.
        expect(
          perMonthLabel(
            storeOffer(
              PlusProducts.yearly,
              label: r'$29.99',
              raw: 29.99,
              currency: 'USD',
            ),
          ),
          r'$2.50',
        );
        // A word symbol from intl ("Riyal") is written the store's way.
        expect(formatStoreAmount(10, 'SAR'), 'SAR 10.00');
      },
    );

    test('no per-month line without a store number or currency', () {
      expect(
        perMonthLabel(
          const PlusOffer('pulse_plus_yearly', 'Yearly', 0, 'year'),
        ),
        isNull,
      );
      expect(
        perMonthLabel(
          const PlusOffer(
            'pulse_plus_yearly',
            'Yearly',
            0,
            'year',
            priceLabel: 'AED 149.00',
            rawPrice: 0,
            currencyCode: 'AED',
          ),
        ),
        isNull,
      );
    });

    test('saving is computed from both store prices and rounded down', () {
      // 149 / (19.99 * 12) = 0.6211 -> 37.89% -> 37
      expect(yearlySavingPercent(aedOffers[1], aedOffers[0]), 37);
      // 999 / (129 * 12) = 0.6453 -> 35.47% -> 35
      expect(yearlySavingPercent(inrOffers[0], inrOffers[1]), 35);
    });

    test('no saving claim across currencies, when yearly costs more, or when '
        'a price is missing', () {
      expect(yearlySavingPercent(aedOffers[1], inrOffers[1]), isNull);
      final dear = storeOffer(
        PlusProducts.yearly,
        label: 'AED 300.00',
        raw: 300,
        currency: 'AED',
      );
      expect(yearlySavingPercent(dear, aedOffers[0]), isNull);
      final even = storeOffer(
        PlusProducts.yearly,
        label: 'AED 239.88',
        raw: 239.88,
        currency: 'AED',
      );
      expect(yearlySavingPercent(even, aedOffers[0]), isNull);
      expect(yearlySavingPercent(plusOffers.last, plusOffers.first), isNull);
    });

    test('offers are ordered yearly first', () {
      expect(orderedStoreOffers(aedOffers).map((o) => o.id), [
        PlusProducts.yearly,
        PlusProducts.monthly,
      ]);
    });

    test('Settings line in a store build', () {
      expect(plusStatusLine(const Entitlement.free()), 'Free');
      expect(
        plusStatusLine(plusFrom(PlusProducts.yearly)),
        'Plus · renews 3 Jan',
      );
      expect(
        plusStatusLine(plusFrom(PlusProducts.yearly, willRenew: false)),
        'Plus · ends 3 Jan',
      );
      expect(
        plusStatusLine(plusFrom(PlusProducts.yearly, inTrial: true)),
        'Plus trial · renews 3 Jan',
      );
      expect(
        plusStatusLine(plusFrom(PlusProducts.yearly, inGracePeriod: true)),
        'Plus · payment problem',
      );
    });

    test('store name and manage links per platform', () {
      expect(storeName(TargetPlatform.iOS), 'App Store');
      expect(storeName(TargetPlatform.android), 'Google Play');
      expect(
        manageSubscriptionUri(platform: TargetPlatform.iOS).toString(),
        'https://apps.apple.com/account/subscriptions',
      );
      expect(
        manageSubscriptionUri(
          platform: TargetPlatform.android,
          packageName: 'com.example.app',
          productId: PlusProducts.yearly,
        ).toString(),
        'https://play.google.com/store/account/subscriptions?package=com.example.app&sku=pulse_plus_yearly',
      );
      expect(
        manageSubscriptionUri(platform: TargetPlatform.android).toString(),
        'https://play.google.com/store/account/subscriptions',
      );
    });

    test('links: only absolute https addresses count', () {
      expect(const BillingLinks().incomplete, isTrue);
      expect(
        const BillingLinks(privacy: 'http://x.com', terms: 'nope').incomplete,
        isTrue,
      );
      expect(testLinks.incomplete, isFalse);
      // Nothing is compiled into a test build.
      expect(const BillingLinks.fromEnvironment().incomplete, isTrue);
    });

    test('notice text keeps AA contrast on its tint, light and dark', () {
      for (final c in [PulseColors.light, PulseColors.dark]) {
        for (final tone in [c.warning, c.negative, c.positive, c.calm]) {
          final tint = Color.alphaBlend(
            tone.withValues(alpha: c.isDark ? 0.18 : 0.12),
            c.bg,
          );
          expect(_contrast(c.textPrimary, tint), greaterThanOrEqualTo(4.5));
        }
        expect(
          _contrast(c.textSecondary, c.surface),
          greaterThanOrEqualTo(4.5),
        );
        expect(_contrast(c.accent, c.surface), greaterThanOrEqualTo(4.5));
      }
    });
  });

  // -------------------------------------------------------------------------
  group('mock mode (the beta) is unchanged', () {
    testWidgets('mock paywall shows the AED test prices and the beta line', (
      tester,
    ) async {
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/plus',
        size: const Size(393, 1400),
        dpr: 1,
      );
      try {
        expect(find.text('AED 19 / month'), findsOneWidget);
        expect(find.text('AED 149 / year'), findsOneWidget);
        expect(find.text('Two months free'), findsOneWidget);
        expect(
          find.text(
            'Friends and family beta: billing is a test. Nothing is charged.',
          ),
          findsOneWidget,
        );
        expect(find.byType(PlusStorePaywall), findsNothing);
        expect(find.text('Restore purchases'), findsNothing);
        expect(app.errors.drain(), isEmpty);
      } finally {
        app.errors.uninstall();
        await shutDown(tester);
      }
    });

    testWidgets('mock Settings row keeps its words', (tester) async {
      await withStore(
        tester,
        mode: BillingMode.mock,
        location: '/settings',
        service: FakePlusService(current: plusFrom(PlusProducts.yearly)),
        (h) async {
          await tester.scrollUntilVisible(
            find.text('Pulse Plus'),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.text('On (test billing)'), findsOneWidget);
          expect(find.textContaining('renews'), findsNothing);
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  group('store offers', () {
    testWidgets(
      'AED: store price exactly, yearly first and selected, per-month '
      'and saving computed',
      (tester) async {
        await withStore(tester, (h) async {
          expect(find.byType(PlusStorePaywall), findsOneWidget);
          expect(find.text('AED 149.00'), findsOneWidget);
          expect(find.text('AED 19.99'), findsOneWidget);
          expect(find.text('AED 12.42 a month'), findsOneWidget);
          expect(find.text('Save 37% on monthly'), findsOneWidget);
          // No typed-in amounts or beta claims.
          expect(find.text('Two months free'), findsNothing);
          expect(find.textContaining('AED 149 /'), findsNothing);
          expect(find.textContaining('Friends and family'), findsNothing);
          final y = tester.getTopLeft(
            find.byKey(const Key('store_offer_pulse_plus_yearly')),
          );
          final m = tester.getTopLeft(
            find.byKey(const Key('store_offer_pulse_plus_monthly')),
          );
          expect(y.dy, lessThan(m.dy));
          expect(
            tester.getSemantics(
              find.byKey(const Key('store_offer_pulse_plus_yearly')),
            ),
            matchesSemantics(
              isButton: true,
              isSelected: true,
              hasSelectedState: true,
              isInMutuallyExclusiveGroup: true,
              hasTapAction: true,
              label: 'Yearly, AED 149.00 a year, AED 12.42 a month, save 37%',
            ),
          );
          // Continue buys yearly.
          await h.tapKey('store_continue');
          expect(h.service.bought.single.id, PlusProducts.yearly);
        });
      },
    );

    testWidgets('INR: picking monthly buys monthly', (tester) async {
      await withStore(tester, service: FakePlusService(offers: inrOffers), (
        h,
      ) async {
        expect(find.text('₹999.00'), findsOneWidget);
        expect(find.text('₹129.00'), findsOneWidget);
        expect(find.text('₹83.25 a month'), findsOneWidget);
        expect(find.text('Save 35% on monthly'), findsOneWidget);
        await h.tapKey('store_offer_pulse_plus_monthly');
        await h.tapKey('store_continue');
        expect(h.service.bought.single.id, PlusProducts.monthly);
      });
    });

    testWidgets('one store offer: no saving line, still sold', (tester) async {
      await withStore(
        tester,
        service: FakePlusService(offers: [aedOffers[1]]),
        (h) async {
          expect(find.byKey(const Key('store_saving')), findsNothing);
          expect(find.text('AED 12.42 a month'), findsOneWidget);
          await h.tapKey('store_continue');
          expect(h.service.bought.single.id, PlusProducts.yearly);
        },
      );
    });

    testWidgets('intro offer line shows only when the store fills note', (
      tester,
    ) async {
      final withIntro = [
        storeOffer(
          PlusProducts.yearly,
          label: 'AED 149.00',
          raw: 149,
          currency: 'AED',
          note: 'Free for 7 days, then AED 149.00 a year',
        ),
        aedOffers[0],
      ];
      await withStore(tester, service: FakePlusService(offers: withIntro), (
        h,
      ) async {
        expect(
          find.text('Free for 7 days, then AED 149.00 a year'),
          findsOneWidget,
        );
      });
      await withStore(tester, (h) async {
        expect(
          find.byKey(const Key('store_offer_note_pulse_plus_yearly')),
          findsNothing,
        );
        expect(find.textContaining('Free for 7'), findsNothing);
      });
    });

    testWidgets('loading, then prices', (tester) async {
      final s = FakePlusService()..offersGate = Completer<void>();
      await withStore(tester, service: s, (h) async {
        expect(find.byKey(const Key('store_offers_loading')), findsOneWidget);
        expect(find.text('Getting prices from Google Play'), findsOneWidget);
        final cont = tester.widget<PrimaryButton>(
          find.byKey(const Key('store_continue')),
        );
        expect(cont.onPressed, isNull);
        s.offersGate!.complete();
        await h.settle();
        expect(find.byKey(const Key('store_offers_loading')), findsNothing);
        expect(find.text('AED 149.00'), findsOneWidget);
      });
    });

    testWidgets('error with retry (App Store wording on iOS)', (tester) async {
      final s = FakePlusService()..offersError = StateError('offline');
      await withStore(tester, service: s, (h) async {
        expect(
          find.text("Couldn't reach the App Store. Try again."),
          findsOneWidget,
        );
        final cont = tester.widget<PrimaryButton>(
          find.byKey(const Key('store_continue')),
        );
        expect(cont.onPressed, isNull);
        s.offersError = null;
        await h.tapKey('store_offers_retry');
        expect(s.offerCalls, 2);
        expect(find.text('AED 149.00'), findsOneWidget);
      });
    }, variant: ios);

    testWidgets('error wording on Android names Google Play', (tester) async {
      final s = FakePlusService()..offersError = StateError('offline');
      await withStore(tester, service: s, (h) async {
        expect(
          find.text("Couldn't reach Google Play. Try again."),
          findsOneWidget,
        );
      });
    }, variant: android);

    testWidgets('empty: nothing to sell, retry offered', (tester) async {
      final s = FakePlusService(offers: const []);
      await withStore(tester, service: s, (h) async {
        expect(find.byKey(const Key('store_offers_empty')), findsOneWidget);
        expect(
          find.text(
            "Plus isn't available from Google Play right now. Try again later.",
          ),
          findsOneWidget,
        );
        s.offerList = aedOffers;
        await h.tapKey('store_offers_retry');
        expect(find.text('AED 149.00'), findsOneWidget);
      });
    });

    testWidgets('overriding plusOffersProvider alone also drives the tiles', (
      tester,
    ) async {
      await withStore(
        tester,
        extra: [plusOffersProvider.overrideWith((ref) async => inrOffers)],
        (h) async {
          expect(find.text('₹999.00'), findsOneWidget);
        },
      );
    });
  });

  // -------------------------------------------------------------------------
  group('purchase', () {
    testWidgets('success: progress, then You have Plus', (tester) async {
      final gate = Completer<Entitlement>();
      final s = FakePlusService()..onPurchase = (_) => gate.future;
      await withStore(tester, service: s, (h) async {
        await h.tapKey('store_continue');
        final busy = tester.widget<PrimaryButton>(
          find.byKey(const Key('store_continue')),
        );
        expect(busy.loading, isTrue);
        expect(busy.onPressed, isNull);
        gate.complete(plusFrom(PlusProducts.yearly));
        await h.settle();
        expect(find.text('You have Plus'), findsOneWidget);
        expect(find.byKey(const Key('store_continue')), findsNothing);
        expect(find.text('Switch Plus off (test)'), findsNothing);
      });
    });

    testWidgets('double taps start one purchase', (tester) async {
      final gate = Completer<Entitlement>();
      final s = FakePlusService()..onPurchase = (_) => gate.future;
      await withStore(tester, service: s, (h) async {
        final f = find.byKey(const Key('store_continue'));
        await tester.tap(f);
        await tester.tap(f, warnIfMissed: false);
        await tester.pump();
        await tester.tap(f, warnIfMissed: false);
        await h.settle();
        expect(s.bought, hasLength(1));
        // Restore and plan switching wait too.
        await h.tapKey('store_restore');
        expect(s.restores, 0);
        gate.complete(plusFrom(PlusProducts.yearly));
        await h.settle();
      });
    });

    testWidgets('cancelled: back to idle, no banner', (tester) async {
      final s = FakePlusService()
        ..onPurchase = (_) async => throw const PurchaseCancelled();
      await withStore(tester, service: s, (h) async {
        await h.tapKey('store_continue');
        expect(find.byKey(const Key('store_failed')), findsNothing);
        expect(find.byKey(const Key('store_pending')), findsNothing);
        final b = tester.widget<PrimaryButton>(
          find.byKey(const Key('store_continue')),
        );
        expect(b.label, 'Continue');
        expect(b.loading, isFalse);
        expect(b.onPressed, isNotNull);
      });
    });

    testWidgets('pending: calm note, then Plus when the store approves', (
      tester,
    ) async {
      final s = FakePlusService()
        ..onPurchase = (_) async => throw const PurchasePending();
      await withStore(tester, service: s, (h) async {
        await h.tapKey('store_continue');
        expect(find.text(PlusStorePaywall.pendingText), findsOneWidget);
        expect(find.byKey(const Key('store_failed')), findsNothing);
        s.push(plusFrom(PlusProducts.yearly));
        await h.settle();
        expect(find.text('You have Plus'), findsOneWidget);
        expect(find.text(PlusStorePaywall.pendingText), findsNothing);
      });
    });

    testWidgets('failed: the message and a retry that works', (tester) async {
      var first = true;
      final s = FakePlusService()
        ..onPurchase = (o) async {
          if (first) {
            first = false;
            throw const PurchaseFailed('Your card was declined.');
          }
          return plusFrom(o.id);
        };
      await withStore(tester, service: s, (h) async {
        await h.tapKey('store_continue');
        expect(find.text('Your card was declined.'), findsOneWidget);
        expect(find.text('Try again'), findsOneWidget);
        await h.tapKey('store_continue');
        expect(s.bought, hasLength(2));
        expect(find.text('You have Plus'), findsOneWidget);
      });
    });

    testWidgets('an unexpected error reads as a plain failure', (tester) async {
      final s = FakePlusService()
        ..onPurchase = (_) async => throw StateError('boom');
      await withStore(tester, service: s, (h) async {
        await h.tapKey('store_continue');
        expect(find.text(PlusStorePaywall.failedFallback), findsOneWidget);
        expect(find.textContaining('boom'), findsNothing);
      });
    });
  });

  // -------------------------------------------------------------------------
  group('required lines', () {
    testWidgets('auto-renew terms name the App Store on iOS', (tester) async {
      await withStore(tester, (h) async {
        expect(
          find.text(
            'Renews automatically at the price shown until you cancel in your '
            'App Store settings at least 24 hours before it renews.',
          ),
          findsOneWidget,
        );
      });
    }, variant: ios);

    testWidgets('auto-renew terms name Google Play on Android', (tester) async {
      await withStore(tester, (h) async {
        expect(
          find.text(
            'Renews automatically at the price shown until you cancel in your '
            'Google Play settings at least 24 hours before it renews.',
          ),
          findsOneWidget,
        );
      });
    }, variant: android);

    testWidgets('restore finds Plus', (tester) async {
      final s = FakePlusService()
        ..restoreResult = plusFrom(PlusProducts.monthly);
      await withStore(tester, service: s, (h) async {
        await h.tapKey('store_restore');
        expect(s.restores, 1);
        expect(find.text('Plus restored'), findsOneWidget);
        expect(find.text('You have Plus'), findsOneWidget);
        expect(find.text('Monthly'), findsOneWidget);
      });
    });

    testWidgets('restore finds nothing', (tester) async {
      final s = FakePlusService()..restoreResult = const Entitlement.free();
      await withStore(tester, service: s, (h) async {
        await h.tapKey('store_restore');
        expect(find.text('Nothing to restore on this account'), findsOneWidget);
        expect(find.text('The detail that saves you money'), findsOneWidget);
      });
    });

    testWidgets('restore that fails says so', (tester) async {
      final s = FakePlusService()..restoreResult = StateError('offline');
      await withStore(tester, service: s, (h) async {
        await h.tapKey('store_restore');
        expect(
          find.text("Couldn't reach the App Store. Try again."),
          findsOneWidget,
        );
      });
    }, variant: ios);

    testWidgets('privacy and terms open the configured pages', (tester) async {
      await withStore(tester, (h) async {
        await h.tapKey('store_privacy');
        await h.tapKey('store_terms');
        expect(h.opened.map((u) => u.toString()), [
          'https://example.com/privacy',
          'https://example.com/terms',
        ]);
        expect(find.byKey(const Key('store_links_warning')), findsNothing);
      });
    });

    testWidgets('links not set: rows hidden, debug warning shown', (
      tester,
    ) async {
      await withStore(tester, links: const BillingLinks(), (h) async {
        expect(find.byKey(const Key('store_privacy')), findsNothing);
        expect(find.byKey(const Key('store_terms')), findsNothing);
        await tester.ensureVisible(
          find.byKey(const Key('store_links_warning')),
        );
        expect(find.textContaining('Links not set'), findsOneWidget);
      });
    });

    testWidgets('targets are at least 44pt and labelled', (tester) async {
      await withStore(tester, (h) async {
        for (final k in [
          'store_continue',
          'store_restore',
          'store_privacy',
          'store_terms',
          'store_offer_pulse_plus_yearly',
          'store_offer_pulse_plus_monthly',
        ]) {
          final f = find.byKey(Key(k));
          await tester.ensureVisible(f);
          await tester.pump();
          expect(tester.getSize(f).height, greaterThanOrEqualTo(44), reason: k);
          final label = tester.getSemantics(f).label;
          expect(label, isNotEmpty, reason: k);
        }
      });
    });
  });

  // -------------------------------------------------------------------------
  group('Plus states', () {
    testWidgets('active yearly: plan, renews on, Manage opens the store', (
      tester,
    ) async {
      await withStore(
        tester,
        service: FakePlusService(current: plusFrom(PlusProducts.yearly)),
        (h) async {
          expect(find.text('You have Plus'), findsOneWidget);
          expect(find.text('Yearly'), findsOneWidget);
          expect(find.text('Renews on'), findsOneWidget);
          expect(find.text('3 Jan 2027'), findsOneWidget);
          expect(find.byKey(const Key('store_grace')), findsNothing);
          expect(find.byKey(const Key('store_trial')), findsNothing);
          expect(find.text('Switch Plus off (test)'), findsNothing);
          expect(find.byKey(const Key('store_continue')), findsNothing);
          await h.tapKey('store_manage');
          expect(
            h.opened.single.toString(),
            'https://apps.apple.com/account/subscriptions',
          );
        },
      );
    }, variant: ios);

    testWidgets('Manage on Android opens Plus in Google Play', (tester) async {
      await withStore(
        tester,
        service: FakePlusService(current: plusFrom(PlusProducts.monthly)),
        (h) async {
          await h.tapKey('store_manage');
          expect(
            h.opened.single.toString(),
            'https://play.google.com/store/account/subscriptions?package=com.example.app&sku=pulse_plus_monthly',
          );
        },
      );
    }, variant: android);

    testWidgets('cancelled: ends on, stays on until then', (tester) async {
      await withStore(
        tester,
        service: FakePlusService(
          current: plusFrom(PlusProducts.yearly, willRenew: false),
        ),
        (h) async {
          expect(find.text('Ends on'), findsOneWidget);
          expect(find.text('Renews on'), findsNothing);
          expect(find.byKey(const Key('store_cancelled')), findsOneWidget);
        },
      );
    });

    testWidgets('trial: says when the first payment is taken', (tester) async {
      await withStore(
        tester,
        service: FakePlusService(
          current: plusFrom(PlusProducts.yearly, inTrial: true),
        ),
        (h) async {
          expect(find.text('Free trial'), findsOneWidget);
          expect(find.textContaining('Free until 3 Jan 2027'), findsOneWidget);
          expect(find.byKey(const Key('store_cancelled')), findsNothing);
        },
      );
    });

    testWidgets('grace: payment problem with Update payment', (tester) async {
      await withStore(
        tester,
        service: FakePlusService(
          current: plusFrom(PlusProducts.yearly, inGracePeriod: true),
        ),
        (h) async {
          expect(find.text(PlusStorePaywall.graceText), findsOneWidget);
          await h.tapKey('store_update_payment');
          expect(h.opened.single.host, 'apps.apple.com');
        },
      );
    }, variant: ios);

    testWidgets('Plus that ends while open goes back to the offers', (
      tester,
    ) async {
      final s = FakePlusService(current: plusFrom(PlusProducts.yearly));
      await withStore(tester, service: s, (h) async {
        expect(find.text('You have Plus'), findsOneWidget);
        s.push(const Entitlement.free());
        await h.settle();
        expect(find.text('The detail that saves you money'), findsOneWidget);
        expect(find.text('AED 149.00'), findsOneWidget);
      });
    });
  });

  // -------------------------------------------------------------------------
  group('Settings plan row (store build)', () {
    for (final (name, e, line) in [
      ('free', const Entitlement.free(), 'Free'),
      ('renews', plusFrom(PlusProducts.yearly), 'Plus · renews 3 Jan'),
      (
        'ends',
        plusFrom(PlusProducts.yearly, willRenew: false),
        'Plus · ends 3 Jan',
      ),
    ]) {
      testWidgets('shows $name', (tester) async {
        await withStore(
          tester,
          location: '/settings',
          service: FakePlusService(current: e),
          (h) async {
            await tester.scrollUntilVisible(
              find.text('Pulse Plus'),
              200,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.text(line), findsOneWidget);
            expect(find.text('On (test billing)'), findsNothing);
          },
        );
      });
    }

    testWidgets('opens the store paywall', (tester) async {
      await withStore(tester, location: '/settings', (h) async {
        await tester.scrollUntilVisible(
          find.text('Pulse Plus'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Pulse Plus'));
        await h.settle();
        expect(find.byType(PlusStorePaywall), findsOneWidget);
        // Close goes back to Settings.
        await tester.tap(find.byTooltip('Close'));
        await h.settle();
        expect(find.byType(PlusStorePaywall), findsNothing);
        expect(
          GoRouter.of(tester.element(find.text('Pulse Plus'))).state.uri.path,
          '/settings',
        );
      });
    });
  });

  // -------------------------------------------------------------------------
  group('light, dark and 2x text render without overflow', () {
    for (final dark in [false, true]) {
      for (final scale in [1.0, 2.0]) {
        for (final (name, service) in [
          ('offers AED', () => FakePlusService()),
          ('offers INR', () => FakePlusService(offers: inrOffers)),
          (
            'failed',
            () => FakePlusService()
              ..onPurchase = (_) async => throw const PurchaseFailed(
                'The App Store could not take the payment. Nothing was charged.',
              ),
          ),
          (
            'grace trial',
            () => FakePlusService(
              current: plusFrom(
                PlusProducts.yearly,
                inTrial: true,
                inGracePeriod: true,
              ),
            ),
          ),
          (
            'cancelled',
            () => FakePlusService(
              current: plusFrom(PlusProducts.monthly, willRenew: false),
            ),
          ),
        ]) {
          testWidgets(
            '$name ${dark ? 'dark' : 'light'} ${scale}x on a small phone',
            (tester) async {
              await withStore(
                tester,
                service: service(),
                dark: dark,
                textScale: scale,
                size: const Size(375, 667),
                links: const BillingLinks(),
                (h) async {
                  if (find
                          .byKey(const Key('store_continue'))
                          .evaluate()
                          .isNotEmpty &&
                      name == 'failed') {
                    await h.tapKey('store_continue');
                  }
                  // Scroll to the end so every row is built and laid out.
                  final list = find.byKey(const Key('store_paywall'));
                  for (var i = 0; i < 40; i++) {
                    await tester.drag(list, const Offset(0, -300));
                    await tester.pump();
                  }
                  await h.settle(2);
                  expect(
                    find.byKey(const Key('store_links_warning')),
                    findsOneWidget,
                  );
                },
              );
            },
          );
        }
      }
    }
  });
}
