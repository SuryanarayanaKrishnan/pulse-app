import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/local/holding_store.dart';
import 'package:pulse/data/local/insurance_store.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/wealth/vehicle_providers.dart';
import 'package:pulse/features/wealth/vehicle_screens.dart';

const today = CalDate(2026, 12, 22);

class Rig {
  final holdings = MemoryHoldingStore();
  final insurance = MemoryInsuranceStore();
  List<Asset> assets = [];
  CalDate day = today;

  List<Override> get overrides => [
    holdingStoreProvider.overrideWithValue(holdings),
    insuranceStoreProvider.overrideWithValue(insurance),
    assetsProvider.overrideWith((ref) async => assets),
    vehicleTodayProvider.overrideWithValue(day),
  ];

  Future<ManualHolding> seedCar({
    String name = 'Family car',
    String currency = 'AED',
    String? loanId,
    String? policyId,
  }) => holdings.saveHolding(
    ManualHolding(
      id: 'car1',
      kind: VehicleMeta.kind,
      name: name,
      currency: currency,
      valueMinor: 10000000,
      meta: VehicleMeta(
        make: 'Toyota',
        model: 'Camry',
        purchasePriceMinor: 10000000,
        // Four years to today: 1461 days, exactly 4 × 365.25.
        purchasedOn: const CalDate(2022, 12, 22),
        loanId: loanId,
        policyId: policyId,
        registration: 'D12345',
      ).toJson(),
    ),
  );
}

Future<void> pump(
  WidgetTester tester,
  Rig rig,
  Widget child, {
  bool dark = false,
  double textScale = 1,
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: rig.overrides,
      child: MaterialApp(
        theme: dark ? PulseTheme.dark : PulseTheme.light,
        builder: (context, w) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: w!,
        ),
        home: child,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(Key(key));
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('empty state, then add a car with the three required fields', (
    tester,
  ) async {
    final rig = Rig();
    final now = DateTime.now();
    rig.day = CalDate(now.year, now.month, now.day);
    await pump(
      tester,
      rig,
      const Scaffold(body: SingleChildScrollView(child: VehicleSection())),
    );
    expect(find.byKey(const Key('vehicle-empty')), findsOneWidget);

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Add a car'), findsOneWidget);
    final save = find.byKey(const Key('vehicle-save'));
    await tester.enterText(find.byKey(const Key('vehicle-name')), 'My car');
    await tester.enterText(find.byKey(const Key('vehicle-price')), '120000');
    await tester.pump();
    // No date yet: cannot save.
    await tapKey(tester, 'vehicle-save');
    expect(await rig.holdings.holdings(), isEmpty);

    await tapKey(tester, 'vehicle-date');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('vehicle-preview')), findsOneWidget);
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    final saved = await rig.holdings.holdings(kind: 'vehicle');
    expect(saved, hasLength(1));
    final h = saved.single;
    expect(h.name, 'My car');
    expect(h.currency, 'AED');
    expect(h.vehicle!.purchasePriceMinor, 12000000);
    expect(h.vehicle!.depreciation, DepreciationModel.decliningBalance);
    expect(h.vehicle!.yearlyRatePct, 15);
    expect(h.valueMinor, 12000000); // bought today
    expect(find.text('My car'), findsOneWidget);
    expect(find.text('AED 120,000'), findsOneWidget);
  });

  testWidgets('make and model stand in for a name; edit changes the model', (
    tester,
  ) async {
    final rig = Rig();
    final h = await rig.seedCar(name: '');
    await pump(tester, rig, Scaffold(body: AddVehicleSheet(initial: h)));
    expect(find.text('Edit car'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('vehicle-price')), '90000');
    await tester.tap(find.text('More details'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'vehicle-model-indiaIdv');
    await tapKey(tester, 'vehicle-currency-INR');
    await tapKey(tester, 'vehicle-save');

    final saved = (await rig.holdings.holdings()).single;
    expect(saved.id, 'car1');
    expect(saved.name, 'Toyota Camry');
    expect(saved.currency, 'INR');
    final m = saved.vehicle!;
    expect(m.purchasePriceMinor, 9000000);
    expect(m.depreciation, DepreciationModel.indiaIdv);
    expect(m.registration, 'D12345');
    // Bought 4 years ago today: the India table's 40% band.
    expect(saved.valueMinor, 5400000);
  });

  testWidgets("set today's value re-anchors the curve and the stored value", (
    tester,
  ) async {
    final rig = Rig();
    await rig.seedCar();
    await pump(tester, rig, const VehicleDetailScreen(id: 'car1'));
    // Four years at 15%: 0.85^4.
    expect(
      tester.widget<Text>(find.byKey(const Key('vehicle-value'))).data,
      'AED 52,201',
    );
    expect(find.text('Next 5 years'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('•••• 45'), 200);
    await tester.scrollUntilVisible(
      find.byKey(const Key('vehicle-set-value')),
      -200,
    );

    await tapKey(tester, 'vehicle-set-value');
    await tester.enterText(find.byKey(const Key('vehicle-anchor')), '70000');
    await tester.pump();
    await tester.tap(find.byKey(const Key('vehicle-anchor-save')));
    await tester.pumpAndSettle();

    final h = (await rig.holdings.holdings()).single;
    expect(h.vehicle!.anchorValueMinor, 7000000);
    expect(h.vehicle!.anchorOn, today);
    expect(h.valueMinor, 7000000);
    expect(
      tester.widget<Text>(find.byKey(const Key('vehicle-value'))).data,
      'AED 70,000',
    );
  });

  testWidgets('linked loan shows equity, motor policy its insured value', (
    tester,
  ) async {
    final rig = Rig();
    rig.assets = [
      const Asset(
        id: 'loan1',
        name: 'Car loan',
        kind: AssetKind.liability,
        value: 30000,
        editable: true,
      ),
    ];
    await rig.insurance.savePolicy(
      const InsurancePolicy(
        id: 'pol1',
        kind: PolicyKind.motor,
        insurer: 'Sample Insurer',
        details: {'insuredValueMinor': 8800000},
      ),
    );
    await rig.seedCar(loanId: 'loan1', policyId: 'pol1');
    await pump(tester, rig, const VehicleDetailScreen(id: 'car1'));
    await tester.scrollUntilVisible(
      find.byKey(const Key('vehicle-equity')),
      200,
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('vehicle-equity'))).data,
      'AED 22,201',
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('vehicle-insured-value')),
      200,
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('vehicle-insured-value'))).data,
      'AED 88,000',
    );
  });

  testWidgets('a deleted loan unlinks cleanly', (tester) async {
    final rig = Rig();
    final h = await rig.seedCar(loanId: 'gone');
    await pump(tester, rig, const VehicleDetailScreen(id: 'car1'));
    expect(find.byKey(const Key('vehicle-equity')), findsNothing);
    expect(find.text('Car loan'), findsNothing);

    await pump(tester, rig, Scaffold(body: AddVehicleSheet(initial: h)));
    await tapKey(tester, 'vehicle-save');
    expect((await rig.holdings.holdings()).single.vehicle!.loanId, isNull);
  });

  testWidgets('delete from the car page and by swiping in the list', (
    tester,
  ) async {
    final rig = Rig();
    await rig.seedCar();
    await pump(tester, rig, const VehicleDetailScreen(id: 'car1'));
    await tester.scrollUntilVisible(
      find.byKey(const Key('vehicle-delete')),
      200,
    );
    await tapKey(tester, 'vehicle-delete');
    await tester.tap(find.byKey(const Key('vehicle-delete-confirm')));
    await tester.pumpAndSettle();
    expect(await rig.holdings.holdings(), isEmpty);

    await rig.seedCar();
    await pump(
      tester,
      rig,
      const Scaffold(body: SingleChildScrollView(child: VehicleSection())),
    );
    expect(find.text('Family car'), findsOneWidget);
    await tester.drag(
      find.byKey(const Key('vehicle-swipe-car1')),
      const Offset(-600, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('vehicle-delete-confirm')));
    await tester.pumpAndSettle();
    expect(await rig.holdings.holdings(), isEmpty);
    expect(find.byKey(const Key('vehicle-empty')), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets('no overflow at 2x text (${dark ? 'dark' : 'light'})', (
      tester,
    ) async {
      final rig = Rig();
      rig.assets = [
        const Asset(
          id: 'loan1',
          name: 'A car loan with a rather long name from the bank',
          kind: AssetKind.liability,
          value: 30000,
          editable: true,
        ),
      ];
      await rig.seedCar(name: 'A family car with a long name', loanId: 'loan1');
      await pump(
        tester,
        rig,
        const VehicleDetailScreen(id: 'car1'),
        dark: dark,
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
      await pump(
        tester,
        rig,
        const Scaffold(body: SingleChildScrollView(child: VehicleSection())),
        dark: dark,
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('More details'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
