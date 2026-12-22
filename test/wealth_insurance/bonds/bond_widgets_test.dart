import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/local/holding_store.dart';
import 'package:pulse/data/local/reminders.dart';
import 'package:pulse/data/local/wealth_store.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/wealth/bond_providers.dart';
import 'package:pulse/features/wealth/bond_screens.dart';

class Rig {
  final store = MemoryHoldingStore();
  final reminders = RecordingReminders();

  List<Override> get overrides => [
    holdingStoreProvider.overrideWithValue(store),
    remindersProvider.overrideWithValue(reminders),
    wealthStoreProvider.overrideWithValue(MemoryWealthStore()),
  ];

  BondService get service => BondService(store: store, reminders: reminders);
}

CalDate get today => toDubaiDate(DateTime.now());

BondMeta sample({double units = 10}) => BondMeta(
  issuer: 'Example Finance',
  faceValueMinor: 100000,
  units: units,
  couponRateBps: 800,
  couponsPerYear: 2,
  maturesOn: CalDate(today.year + 4, 6, 30),
  purchasePriceMinor: 96000,
  purchasedOn: CalDate(today.year - 1, 6, 30),
);

Future<void> pump(
  WidgetTester tester,
  Rig rig,
  Widget body, {
  bool dark = false,
  double textScale = 1,
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: rig.overrides,
      child: MaterialApp(
        theme: dark ? PulseTheme.dark : PulseTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: body is BondSection ? SingleChildScrollView(child: body) : body,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> pickDate(WidgetTester tester, Key button, String typed) async {
  await tester.ensureVisible(find.byKey(button));
  await tester.tap(find.byKey(button));
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(Icons.edit_outlined));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField).last, typed);
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

Future<BondView> seeded(Rig rig, {double units = 10}) async {
  final h = await rig.service.save(
    name: 'Example Finance',
    currency: 'AED',
    meta: sample(units: units),
  );
  return BondView(h, h.bond!, today);
}

void main() {
  testWidgets('empty state, then add a bond from the sheet', (tester) async {
    final rig = Rig();
    await pump(tester, rig, const BondSection());
    expect(find.byKey(const Key('bond-empty')), findsOneWidget);

    await pump(tester, rig, const AddBondSheet());
    final save = find.byKey(const Key('bond-save'));
    expect(tester.widget<PrimaryButton>(save).onPressed, isNull);

    await tester.enterText(find.byKey(const Key('bond-issuer')), 'Example');
    await tester.enterText(find.byKey(const Key('bond-face')), '1000');
    await tester.enterText(find.byKey(const Key('bond-units')), '5');
    await tester.enterText(find.byKey(const Key('bond-rate')), '8.5');
    await tester.tap(find.text('Twice a year'));
    await tester.pump();
    final year = today.year + 3;
    await pickDate(tester, const Key('bond-maturity'), '06/30/$year');
    expect(tester.widget<PrimaryButton>(save).onPressed, isNotNull);
    expect(find.byKey(const Key('bond-preview-value')), findsOneWidget);

    await tester.tap(find.byKey(const Key('bond-more')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('INR'));
    await tester.tap(find.text('INR'));
    await tester.pump();
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    final saved = (await rig.store.holdings()).single;
    expect(saved.kind, 'bond');
    expect(saved.name, 'Example');
    expect(saved.currency, 'INR');
    final m = saved.bond!;
    expect(m.faceValueMinor, 100000);
    expect(m.units, 5);
    expect(m.couponRateBps, 850);
    expect(m.couponsPerYear, 2);
    expect(m.maturesOn, CalDate(year, 6, 30));
    expect(saved.valueMinor, greaterThanOrEqualTo(500000));
    expect(rig.reminders.scheduled.keys, [bondReminderId(saved.id)]);
  });

  testWidgets('the list shows each bond, and edit saves changes', (
    tester,
  ) async {
    final rig = Rig();
    final b = await seeded(rig);
    await pump(tester, rig, const BondSection());
    expect(find.byKey(Key('bond-row-${b.id}')), findsOneWidget);
    expect(find.textContaining('Next coupon'), findsOneWidget);

    await pump(tester, rig, AddBondSheet(initial: b));
    expect(find.text('Edit bond'), findsOneWidget);
    expect(find.widgetWithText(TextField, '10'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('bond-units')), '12');
    await tester.pump();
    final save = find.byKey(const Key('bond-save'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    final all = await rig.store.holdings();
    expect(all, hasLength(1));
    expect(all.single.id, b.id);
    expect(all.single.bond!.units, 12);
    expect(all.single.bond!.purchasePriceMinor, 96000);
  });

  testWidgets('swipe to delete asks first and removes the reminder', (
    tester,
  ) async {
    final rig = Rig();
    final b = await seeded(rig);
    await pump(tester, rig, const BondSection());
    await tester.drag(
      find.byKey(Key('bond-row-${b.id}')),
      const Offset(-600, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('Delete Example Finance?'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(await rig.store.holdings(), isEmpty);
    expect(rig.reminders.scheduled, isEmpty);
  });

  testWidgets('detail shows coupons, yield and deletes', (tester) async {
    final rig = Rig();
    final b = await seeded(rig);
    PulseTheme.useGoogleFonts = false;
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: rig.overrides,
        child: MaterialApp(
          theme: PulseTheme.light,
          home: BondDetailScreen(holdingId: b.id),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bond-detail-value')), findsOneWidget);
    expect(find.byKey(const Key('bond-next-coupon')), findsOneWidget);
    expect(find.byKey(const Key('bond-ytm')), findsOneWidget);
    expect(find.text('Next 12 months'), findsOneWidget);

    final del = find.byKey(const Key('bond-delete'));
    await tester.scrollUntilVisible(
      del,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(del);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(await rig.store.holdings(), isEmpty);
  });

  for (final (dark, scale) in [(false, 2.0), (true, 2.0), (true, 1.0)]) {
    testWidgets('no overflow: dark $dark, text x$scale', (tester) async {
      final rig = Rig();
      final b = await seeded(rig);
      await pump(
        tester,
        rig,
        const BondSection(),
        dark: dark,
        textScale: scale,
      );
      await pump(
        tester,
        rig,
        AddBondSheet(initial: b),
        dark: dark,
        textScale: scale,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: rig.overrides,
          child: MaterialApp(
            theme: dark ? PulseTheme.dark : PulseTheme.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: BondDetailScreen(holdingId: b.id),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
