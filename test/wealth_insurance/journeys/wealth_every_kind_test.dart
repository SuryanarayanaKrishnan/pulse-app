import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/wealth_models.dart' show FundHolding;
import 'package:pulse/features/insurance/insurance_providers.dart';
import 'package:pulse/features/wealth/bond_providers.dart';
import 'package:pulse/features/wealth/deposit_providers.dart';
import 'package:pulse/features/wealth/gratuity_providers.dart';
import 'package:pulse/features/wealth/wealth_sections.dart';

import 'journey_kit.dart';

/// Wealth with one of every kind (#549): no overflow at 2x text in light
/// and dark, the total is the sum of the parts, the allocation shows at most
/// nine slices in distinct colours, and Add to Wealth fits.
Future<void> _seedEverything(Journey j) async {
  final c = j.app.container;
  await j.app.real(() async {
    final repo = c.read(repositoryProvider);
    for (final (name, kind, v) in [
      ('Example current account', AssetKind.cash, 40000.0),
      ('Example flat', AssetKind.realEstate, 900000.0),
      ('Gold coins', AssetKind.gold, 30000.0),
      ('Shares at an example broker', AssetKind.stocks, 60000.0),
      ('Art', AssetKind.other, 10000.0),
      ('Car loan', AssetKind.liability, 45000.0),
    ]) {
      await repo.addAsset(name: name, kind: kind, value: v);
    }
    await c
        .read(wealthServiceProvider)
        .saveFund(
          FundHolding(
            id: '',
            kind: 'manual',
            name: 'Example index fund',
            currency: 'AED',
            units: 1000,
            nav: 50,
            createdAt: DateTime(2026),
          ),
        );
    final store = c.read(holdingStoreProvider);
    await store.saveHolding(
      ManualHolding(
        id: '',
        kind: VehicleMeta.kind,
        name: 'Family car with a rather long name for wrapping',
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
    await c
        .read(bondServiceProvider)
        .save(
          name: 'Example Finance',
          currency: 'AED',
          meta: const BondMeta(
            faceValueMinor: 100000,
            units: 10,
            couponRateBps: 600,
            maturesOn: CalDate(2027, 12, 28),
          ),
        );
    await store.saveHolding(
      ManualHolding(
        id: '',
        kind: RetirementMeta.kind,
        name: 'PPF',
        currency: 'INR',
        meta: const RetirementMeta(
          scheme: RetirementScheme.ppf,
          balanceMinor: 30000000,
          balanceOn: CalDate(2026, 4, 1),
          rateBps: 710,
        ).toJson(),
      ),
    );
    await store.saveHolding(
      gratuityHolding(
        GratuityInput(
          joinedOn: const CalDate(2019, 3, 1),
          basicMonthlyMinor: 1500000,
        ),
        journeyToday,
      ),
    );
    final ins = c.read(insuranceServiceProvider);
    await ins.savePolicy(
      const InsurancePolicy(
        id: '',
        kind: PolicyKind.lifeSavings,
        insurer: 'Example Life',
        planName: 'Savings plan',
        maturesOn: CalDate(2035, 1, 1),
        cashValueMinor: 2500000,
      ),
    );
    await ins.savePolicy(
      const InsurancePolicy(
        id: '',
        kind: PolicyKind.health,
        insurer: 'Example Health',
        renewsOn: CalDate(2027, 1, 5),
        premiumMinor: 400000,
      ),
    );
  });
  // What a screen does after a save: everything reading the stores reloads.
  for (final p in [
    repositoryProvider,
    holdingStoreProvider,
    insuranceStoreProvider,
    wealthServiceProvider,
  ]) {
    c.invalidate(p);
  }
  await j.settle();
}

void main() {
  testWidgets('the total is the sum of every part', (tester) async {
    await journey(tester, (j) async {
      await _seedEverything(j);
      final assets = await j.assets();
      final kinds = {for (final a in assets) a.kind};
      expect(kinds, containsAll(AssetKind.values));
      var own = 0.0, owe = 0.0;
      for (final a in assets) {
        a.isLiability ? owe += a.value : own += a.value;
      }
      expect(await j.total(), aedClose(own - owe));
      // Every kind's tile is on the Wealth tab.
      await j.app.go('/wealth');
      for (final k in AssetKind.values) {
        await j.reveal(find.byKey(Key('wealth-tile-${k.name}')));
        expect(find.byKey(Key('wealth-tile-${k.name}')), findsOneWidget);
      }
      // Upcoming holds the FD maturity? Not yet (Feb); the bond coupon and
      // the health renewal are.
      final up = await j.upcoming();
      expect(up.map((u) => u.title), contains('Example Finance'));
      expect(up.map((u) => u.title).join(), contains('Example Health'));
    });
  });

  for (final dark in [false, true]) {
    testWidgets('every kind at 2x text fits (${dark ? 'dark' : 'light'})', (
      tester,
    ) async {
      await journey(tester, dark: dark, textScale: 2, (j) async {
        await _seedEverything(j);
        await j.app.go('/wealth');
        // The allocation, opened: never more than nine slices, each in a
        // colour of its own.
        await j.tap(find.text('Allocation'));
        final donut = tester.widget<DonutChart>(find.byType(DonutChart));
        expect(donut.slices.length, lessThanOrEqualTo(9));
        expect(
          donut.slices.map((s) => s.color).toSet(),
          hasLength(donut.slices.length),
        );
        final bar = tester.widget<StackedBar>(
          find.byKey(const Key('wealth_allocation_glance')),
        );
        expect(bar.slices.length, lessThanOrEqualTo(9));
        expect(
          bar.slices.map((s) => s.color).toSet(),
          hasLength(bar.slices.length),
        );
        // Scroll the whole tab, then each new section's page.
        await j.reveal(find.byKey(const Key('wealth-tile-papers')));
        await j.reveal(find.byType(UpcomingSection));
        for (final k in [
          AssetKind.vehicle,
          AssetKind.fixedDeposit,
          AssetKind.bonds,
          AssetKind.retirement,
          AssetKind.insuranceValue,
        ]) {
          await j.openTile(k);
          await j.reveal(find.text('nothing-at-the-end'));
        }
        // Add to Wealth, scrolled to its last entry.
        await j.addFromWealthMenu();
        await j.reveal(find.byKey(const Key('wealth-add-document')));
        expect(find.byKey(const Key('wealth-add-document')), findsOneWidget);
      });
    });
  }

  for (final dark in [false, true]) {
    testWidgets(
      'empty Wealth at 2x text: one row for everything (${dark ? 'dark' : 'light'})',
      (tester) async {
        await journey(tester, dark: dark, textScale: 2, (j) async {
          await j.app.go('/wealth');
          await j.reveal(find.text('More you can track'));
          expect(
            find.textContaining('Gold, funds, stocks, investing plan'),
            findsOneWidget,
          );
          expect(find.text('Cars and vehicles'), findsNothing);
          await j.tap(find.text('More you can track'));
          for (final title in [
            'Cars and vehicles',
            'Fixed deposits',
            'Bonds',
            'Retirement',
            'Insurance',
          ]) {
            await j.reveal(find.widgetWithText(SectionHeader, title));
            expect(find.widgetWithText(SectionHeader, title), findsOneWidget);
          }
          await j.reveal(find.byKey(const Key('gratuity_start')));
          expect(find.byKey(const Key('gratuity_start')), findsOneWidget);
        });
      },
    );
  }
}
