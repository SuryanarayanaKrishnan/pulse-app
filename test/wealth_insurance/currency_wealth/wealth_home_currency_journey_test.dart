import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/utils/money.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/recurring_providers.dart';
import 'package:pulse/features/wealth/deposit_providers.dart';

import '../journeys/journey_kit.dart';

/// Wealth in the home currency (#582), end to end through the real app at
/// /wealth: an AED car and an INR deposit add up in rupees, the hero, tiles,
/// allocation and history chart all read in rupees, past values say they
/// were converted, and switching back to AED returns every number exactly.
const _carId = 'car-example';

Future<void> _seed(Journey j) async {
  final c = j.app.container;
  await j.app.real(() async {
    await c
        .read(holdingStoreProvider)
        .saveHolding(
          ManualHolding(
            id: _carId,
            kind: VehicleMeta.kind,
            name: 'Family car',
            meta: VehicleMeta(
              purchasePriceMinor: 12000000,
              purchasedOn: const CalDate(2024, 6, 1),
            ).toJson(),
          ),
        );
    await c
        .read(depositServiceProvider)
        .save(
          currency: 'INR',
          meta: const DepositMeta(
            bank: 'Example India Bank',
            principalMinor: 50000000,
            rateBps: 700,
            startOn: CalDate(2026, 2, 1),
            maturesOn: CalDate(2027, 2, 1),
          ),
        );
    // A month-end saved while home was AED, so the chart has a past.
    await j.app.db!
        .into(j.app.db!.netWorthSnapshots)
        .insert(
          NetWorthSnapshotsCompanion.insert(
            id: 'nov-example',
            snapshotDate: '2026-11-30',
            assetsMinor: 10000000,
            liabilitiesMinor: 0,
            netWorthMinor: 10000000,
          ),
        );
  });
  for (final p in [
    repositoryProvider,
    holdingStoreProvider,
    wealthServiceProvider,
  ]) {
    c.invalidate(p);
  }
  await j.settle();
}

Future<void> _setHome(Journey j, HomeCurrency h) async {
  await j.app.real(
    () => j.app.container.read(homeCurrencyProvider.notifier).set(h),
  );
  await j.settle(10);
}

int _minor(double v) => (v * 100).round();

/// What the Wealth tab shows, as text, for comparing two states.
Future<Map<String, String?>> _onScreen(Journey j, WidgetTester tester) async {
  await j.app.go('/wealth');
  await j.scrollToTop();
  final hero = tester.widget<SplitAmount>(
    find.descendant(
      of: find.byKey(const Key('wealth_hero')),
      matching: find.byType(SplitAmount),
    ),
  );
  String? tile(String kind) =>
      tester.widget<SummaryTile>(find.byKey(Key('wealth-tile-$kind'))).value;
  await j.reveal(find.byKey(const Key('wealth-tile-fixedDeposit')));
  final out = <String, String?>{
    'hero': '${hero.currencyCode} ${hero.value}',
    'ownOwe': tester.widget<Text>(find.byKey(const Key('wealth_own_owe'))).data,
    'car': tile('vehicle'),
    'fd': tile('fixedDeposit'),
  };
  return out;
}

void main() {
  testWidgets('home INR: an AED car and an INR deposit total in rupees, and '
      'back to AED every number returns exactly', (tester) async {
    await journey(tester, (j) async {
      await _seed(j);
      final c = j.app.container;
      expect(c.read(homeCurrencyProvider), HomeCurrency.aed);

      // ---- Home AED: today's numbers.
      final aedAssets = {for (final a in await j.assets()) a.id: a};
      final aedTotal = await j.total();
      final car = aedAssets[_carId]!;
      final fd = aedAssets.values.firstWhere(
        (a) => a.kind == AssetKind.fixedDeposit,
      );
      expect(car.originalMinor, isNull);
      expect(fd.originalCurrency, 'INR');
      final fdRupees = fd.originalMinor!;
      final aedScreen = await _onScreen(j, tester);
      expect(aedScreen['hero'], startsWith('AED '));
      expect(aedScreen['car'], startsWith('AED '));
      expect(aedScreen['ownOwe'], contains('AED '));

      // ---- Switch home to INR.
      await _setHome(j, HomeCurrency.inr);
      final book = await j.app.real(() => c.read(priceBookProvider.future));
      final rate = book.fxTo('AED', 'INR')!;
      final inrAssets = {for (final a in await j.assets()) a.id: a};
      // The car keeps its dirhams; the deposit is rupees as held.
      expect(inrAssets[_carId]!.originalCurrency, 'AED');
      expect(
        _minor(inrAssets[_carId]!.value),
        (_minor(car.value) * rate).round(),
      );
      expect(_minor(inrAssets[fd.id]!.value), fdRupees);
      // Still says it is held in rupees, so editing it keeps rupees.
      expect(inrAssets[fd.id]!.originalCurrency, 'INR');
      expect(inrAssets[fd.id]!.fxApprox, isFalse);
      final inrTotal = await j.total();
      expect(
        _minor(inrTotal),
        (_minor(car.value) * rate).round() + fdRupees,
        reason: 'the rupee total is the sum of its parts',
      );

      // The hero, the own/owe line and the tiles read in rupees.
      final inrScreen = await _onScreen(j, tester);
      expect(inrScreen['hero'], 'INR $inrTotal');
      expect(find.textContaining('₹', findRichText: true), findsWidgets);
      expect(inrScreen['ownOwe'], contains('₹'));
      // The car's dirhams are converted at the bundled rate (no live
      // quote here), so its tile says about (#607).
      expect(inrAssets[_carId]!.fxApprox, isTrue);
      expect(inrScreen['car'], startsWith('about ₹'));
      expect(inrScreen['fd'], startsWith('₹'));
      expect(inrScreen['fd'], Money.fmt(fdRupees / 100, 'INR', compact: true));

      // Allocation in rupees: the donut's centre and its label.
      await j.tap(find.text('Allocation'));
      expect(
        find.descendant(
          of: find.byType(DonutChart),
          matching: find.text(Money.fmt(inrTotal, 'INR', compact: true)),
        ),
        findsOneWidget,
      );
      final donutLabel = tester
          .widget<Semantics>(
            find
                .ancestor(
                  of: find.byType(DonutChart),
                  matching: find.byType(Semantics),
                )
                .first,
          )
          .properties
          .label;
      expect(donutLabel, startsWith('Allocation of about ₹'));

      // The history chart: labels in rupees, past values converted and said
      // so in one line.
      await j.scrollToTop();
      final range = c.read(nwRangeProvider);
      final chart = find.byKey(ValueKey('nw_chart_${range.name}'));
      await j.reveal(chart);
      expect(chart, findsOneWidget);
      final fmt = tester.widget<InspectLineChart>(chart).format!;
      expect(fmt(123456), startsWith('₹'));
      expect(find.byKey(const Key('nw_past_converted')), findsOneWidget);
      expect(find.text("Past values converted at today's rate"), findsWidgets);
      expect(
        tester.widget<Text>(find.byKey(const Key('nw_change'))).data,
        contains('₹'),
      );
      final history = await j.app.real(
        () => c.read(netWorthHistoryProvider.future),
      );
      final nov = history.firstWhere(
        (p) => p.date == const CalDate(2026, 11, 30),
      );
      expect(nov.converted, isTrue);
      expect(nov.netMinor, (10000000 * rate).round());

      // ---- Back to AED: exactly as before.
      await _setHome(j, HomeCurrency.aed);
      final backAssets = {for (final a in await j.assets()) a.id: a};
      expect(backAssets.keys.toSet(), aedAssets.keys.toSet());
      for (final id in aedAssets.keys) {
        expect(backAssets[id]!.value, aedAssets[id]!.value, reason: id);
        expect(
          backAssets[id]!.originalMinor,
          aedAssets[id]!.originalMinor,
          reason: id,
        );
      }
      expect(await j.total(), aedTotal);
      expect(await _onScreen(j, tester), aedScreen);
      final back = await j.app.real(
        () => c.read(netWorthHistoryProvider.future),
      );
      expect(
        back.firstWhere((p) => p.date == const CalDate(2026, 11, 30)).netMinor,
        10000000,
      );
      expect(back.any((p) => p.converted), isFalse);
      await j.scrollToTop();
      await j.reveal(find.byKey(ValueKey('nw_chart_${range.name}')));
      expect(find.byKey(const Key('nw_past_converted')), findsNothing);
      expect(
        tester
            .widget<InspectLineChart>(
              find.byKey(ValueKey('nw_chart_${range.name}')),
            )
            .format!(123456),
        startsWith('AED '),
      );
    });
  });
}
