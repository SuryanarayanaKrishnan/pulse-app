// The real app in airplane mode: Wealth, a deposit in rupees, Insurance
// and Budget open with no network, say the prices are not live, show
// "about" on converted amounts, the refresh button says it is offline and
// stops spinning, and no screen errors.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/local/holding_store.dart';
import 'package:pulse/data/local/insurance_store.dart';
import 'package:pulse/data/local/wealth_store.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/wealth_models.dart';

import '../../flows/flow_harness.dart' show dubai;
import '../../qa/harness.dart';
import 'offline.dart';
import 'support.dart';

final _now = dubai(2026, 12, 22, 10);

Future<(QaApp, Airplane)> _offlineApp(
  WidgetTester tester, {
  List<PriceQuote> quotes = const [],
}) async {
  final prev = AppClock.source;
  AppClock.source = () => _now;
  addTearDown(() => AppClock.source = prev);
  final air = Airplane();

  final app = await launchApp(
    tester,
    data: QaData.empty,
    location: '/wealth',
    seed: (db) async {
      if (quotes.isNotEmpty) await LocalWealthStore(db).savePriceQuotes(quotes);
      await LocalWealthStore(db).saveJewellery(
        JewelleryItem(
          id: 'ring',
          name: 'Ring',
          weightGrams: 10,
          karat: 22,
          createdAt: _now,
        ),
      );
      const fd = DepositMeta(
        bank: 'Example India Bank',
        principalMinor: 50000000,
        rateBps: 710,
        startOn: CalDate(2026, 6, 1),
        maturesOn: CalDate(2027, 1, 15),
      );
      await LocalHoldingStore(db).saveHolding(
        ManualHolding(
          id: 'fd1',
          kind: DepositMeta.kind,
          name: 'Example India Bank',
          currency: 'INR',
          valueMinor: 50000000,
          meta: jsonDecode(jsonEncode(fd.toJson())) as Map<String, Object?>,
        ),
      );
      await LocalInsuranceStore(db).savePolicy(
        const InsurancePolicy(
          id: 'pol1',
          kind: PolicyKind.health,
          insurer: 'Example Insurer',
          currency: 'INR',
          premiumMinor: 2500000,
          renewsOn: CalDate(2027, 1, 10),
        ),
      );
    },
    overrides: [
      ...air.overrides,
      remindersProvider.overrideWithValue(KillableReminders()),
    ],
  );
  return (app, air);
}

void main() {
  testWidgets('no network: every wealth and insurance screen opens, says the '
      'prices are not live, and nothing spins forever', (tester) async {
    final (app, air) = await _offlineApp(tester);
    await qaGuard(app, () async {
      String screen() => app.visibleText.join(' | ');
      Future<void> noSpinner(String where) async {
        await app.settle(16);
        expect(
          find.byType(CircularProgressIndicator),
          findsNothing,
          reason: '$where still loading offline: ${screen()}',
        );
      }

      await noSpinner('Wealth');
      expect(air.net.tries, greaterThan(0), reason: 'the app did try');
      // Never fetched: the bundled prices, and it says so.
      expect(
        find.byKey(const Key('price-status')),
        findsOneWidget,
        reason: screen(),
      );
      final status = tester.widget<Text>(find.byKey(const Key('price-status')));
      expect(status.data, contains('estimate'));

      // The refresh button: tries, says offline, stops spinning.
      await tester.ensureVisible(find.byTooltip('Refresh prices'));
      await app.settle(2);
      await tester.tap(find.byTooltip('Refresh prices'));
      await app.settle(10);
      expect(
        find.text('Offline. Showing the last saved prices.'),
        findsOneWidget,
        reason: screen(),
      );
      await noSpinner('Wealth after refresh');

      // The rupee deposit opens, in rupees.
      await app.go('/wealth');
      final tile = find.byKey(
        Key('wealth-tile-${AssetKind.fixedDeposit.name}'),
      );
      for (var i = 0; i < 20 && tile.evaluate().isEmpty; i++) {
        await tester.drag(
          find.byType(Scrollable).first,
          const Offset(0, -300),
          warnIfMissed: false,
        );
        await app.settle(1);
      }
      expect(tile, findsOneWidget, reason: screen());
      await tester.ensureVisible(tile);
      await app.settle(2);
      await tester.tap(tile, warnIfMissed: false);
      await noSpinner('Fixed deposits');
      expect(screen(), contains('Example India Bank'));
      expect(screen(), contains('₹'), reason: screen());

      await app.go('/insurance');
      await noSpinner('Insurance');
      expect(screen(), contains('Example Insurer'), reason: screen());

      await app.go('/budget');
      await noSpinner('Budget');
      await app.go('/home');
      await noSpinner('Home');

      expect(app.errors.drain(), isEmpty);
      expect(tester.takeException(), isNull);
    });
    await shutDown(tester);
  });

  testWidgets(
    'no network: the rupee deposit converted at the bundled rate is marked '
    '"about" where it is shown in AED',
    (tester) async {
      final (app, _) = await _offlineApp(tester);
      await qaGuard(app, () async {
        await app.settle(16);
        final tile = find.byKey(
          Key('wealth-tile-${AssetKind.fixedDeposit.name}'),
        );
        for (var i = 0; i < 20 && tile.evaluate().isEmpty; i++) {
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -300),
            warnIfMissed: false,
          );
          await app.settle(1);
        }
        expect(tile, findsOneWidget);
        // The Fixed deposits tile includes ₹5,00,000 at the bundled demo
        // rate; it, the totals or the price line must say it is about.
        final screen = app.visibleText.join(' | ');
        expect(
          find.textContaining('about', findRichText: true),
          findsWidgets,
          reason: 'shown as exact: $screen',
        );
      });
      await shutDown(tester);
    },
  );

  Future<void> scrollToTile(WidgetTester tester, QaApp app) async {
    final tile = find.byKey(Key('wealth-tile-${AssetKind.fixedDeposit.name}'));
    for (var i = 0; i < 20 && tile.evaluate().isEmpty; i++) {
      await tester.drag(
        find.byType(Scrollable).first,
        const Offset(0, -300),
        warnIfMissed: false,
      );
      await app.settle(1);
    }
    expect(tile, findsOneWidget);
  }

  testWidgets('bundled rate: Total worth and the Fixed deposits tile both '
      'say about', (tester) async {
    final (app, _) = await _offlineApp(tester);
    await qaGuard(app, () async {
      await app.settle(16);
      expect(find.text('Total worth (about)'), findsOneWidget);
      await scrollToTile(tester, app);
      final tile = find.byKey(
        Key('wealth-tile-${AssetKind.fixedDeposit.name}'),
      );
      expect(
        find.descendant(of: tile, matching: find.textContaining('about ')),
        findsOneWidget,
        reason: app.visibleText.join(' | '),
      );
      // Gold is held in AED: its tile is exact.
      final gold = find.byKey(Key('wealth-tile-${AssetKind.gold.name}'));
      if (gold.evaluate().isNotEmpty) {
        expect(
          find.descendant(of: gold, matching: find.textContaining('about')),
          findsNothing,
        );
      }
    });
    await shutDown(tester);
  });

  testWidgets('a rupee rate got an hour ago: the deposit is not marked '
      'about', (tester) async {
    final fetched = _now.subtract(const Duration(hours: 1)).toUtc();
    final (app, _) = await _offlineApp(
      tester,
      quotes: [
        PriceQuote(
          symbol: 'FX_INR_AED',
          price: 0.0433,
          quotedAt: fetched,
          fetchedAt: fetched,
        ),
      ],
    );
    await qaGuard(app, () async {
      await app.settle(16);
      expect(find.text('Total worth'), findsWidgets);
      expect(find.text('Total worth (about)'), findsNothing);
      await scrollToTile(tester, app);
      final tile = find.byKey(
        Key('wealth-tile-${AssetKind.fixedDeposit.name}'),
      );
      expect(
        find.descendant(of: tile, matching: find.textContaining('about')),
        findsNothing,
        reason: app.visibleText.join(' | '),
      );
    });
    await shutDown(tester);
  });
}
