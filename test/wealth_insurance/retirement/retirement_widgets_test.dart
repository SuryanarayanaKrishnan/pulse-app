import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/local/holding_store.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/wealth/retirement_providers.dart';
import 'package:pulse/features/wealth/retirement_screens.dart';

const _today = CalDate(2026, 12, 22);

Future<MemoryHoldingStore> _pump(
  WidgetTester t, {
  List<ManualHolding> seed = const [],
  bool dark = false,
  double scale = 1,
}) async {
  PulseTheme.useGoogleFonts = false;
  final store = MemoryHoldingStore();
  for (final h in seed) {
    await store.saveHolding(h);
  }
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        holdingStoreProvider.overrideWithValue(store),
        retirementTodayProvider.overrideWithValue(_today),
      ],
      child: MaterialApp(
        theme: dark ? PulseTheme.dark : PulseTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(body: ListView(children: const [RetirementSection()])),
      ),
    ),
  );
  await t.pumpAndSettle();
  return store;
}

ManualHolding _ppf({CalDate balanceOn = const CalDate(2026, 4, 1)}) =>
    ManualHolding(
      id: 'ppf1',
      kind: RetirementMeta.kind,
      name: 'PPF, Test Bank',
      currency: 'INR',
      valueMinor: 50000000,
      meta: RetirementMeta(
        scheme: RetirementScheme.ppf,
        provider: 'Test Bank',
        openedOn: const CalDate(2020, 6, 10),
        balanceMinor: 50000000,
        balanceOn: balanceOn,
        rateBps: 710,
        rateOn: const CalDate(2025, 9, 30),
      ).toJson(),
    );

void main() {
  testWidgets('empty state, then add a PPF account', (t) async {
    final store = await _pump(t);
    expect(find.text('No retirement accounts yet'), findsOneWidget);

    await t.tap(find.text('Add an account'));
    await t.pumpAndSettle();
    expect(find.text('Add a retirement account'), findsOneWidget);
    // Save waits for a balance and its date.
    expect(
      t
          .widget<PrimaryButton>(find.byKey(const Key('retirement-save')))
          .onPressed,
      isNull,
    );

    await t.enterText(find.byKey(const Key('retirement-balance')), '100000');
    await t.tap(find.text('Use today'));
    await t.pumpAndSettle();

    // The suggested rate is prefilled, dated, and editable.
    await t.tap(find.text('More details'));
    await t.pumpAndSettle();
    expect(find.textContaining('Suggested: 7.1% published'), findsOneWidget);
    await t.enterText(find.byKey(const Key('retirement-rate')), '7.5');
    await t.pumpAndSettle();
    expect(find.textContaining('Suggested:'), findsNothing);

    await t.ensureVisible(find.byKey(const Key('retirement-save')));
    await t.tap(find.byKey(const Key('retirement-save')));
    await t.pumpAndSettle();

    final saved = await store.holdings(kind: RetirementMeta.kind);
    expect(saved, hasLength(1));
    final h = saved.single;
    expect(h.name, 'PPF');
    expect(h.currency, 'INR');
    expect(h.valueMinor, 10000000);
    final m = h.retirement!;
    expect(m.scheme, RetirementScheme.ppf);
    expect(m.balanceOn, _today);
    expect(m.rateBps, 750);
    expect(find.text('PPF'), findsOneWidget);
    // Rupees read as rupees, as on the FD page (#599).
    expect(find.text('₹1,00,000'), findsOneWidget);
  });

  testWidgets('edit an account from its detail screen', (t) async {
    final store = await _pump(t, seed: [_ppf()]);
    expect(find.text('PPF, Test Bank'), findsOneWidget);
    expect(find.text('Matures 1 Apr 2036'), findsOneWidget);

    await t.tap(find.text('PPF, Test Bank'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('retirement-value-today')), findsOneWidget);
    expect(find.byKey(const Key('retirement-projection')), findsOneWidget);
    expect(find.textContaining('Not a promise'), findsOneWidget);

    await t.tap(find.byTooltip('Edit'));
    await t.pumpAndSettle();
    expect(find.text('Edit account'), findsOneWidget);
    await t.enterText(find.byKey(const Key('retirement-balance')), '600000');
    await t.ensureVisible(find.byKey(const Key('retirement-save')));
    await t.tap(find.byKey(const Key('retirement-save')));
    await t.pumpAndSettle();

    final h = (await store.holdings()).single;
    expect(h.id, 'ppf1');
    expect(h.retirement!.balanceMinor, 60000000);
    expect(h.retirement!.rateBps, 710);
    expect(h.retirement!.provider, 'Test Bank');
    expect(h.valueMinor, greaterThan(60000000));
  });

  testWidgets('extend a PPF account by 5 years', (t) async {
    final store = await _pump(t, seed: [_ppf()]);
    await t.tap(find.text('PPF, Test Bank'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('retirement-extend')));
    await t.tap(find.byKey(const Key('retirement-extend')));
    await t.pumpAndSettle();
    final h = (await store.holdings()).single;
    expect(h.retirement!.details['extendedBlocks'], 1);
    expect(find.textContaining('Matures 1 Apr 2041'), findsWidgets);
  });

  testWidgets('delete from the detail screen', (t) async {
    final store = await _pump(t, seed: [_ppf()]);
    await t.tap(find.text('PPF, Test Bank'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.byKey(const Key('retirement-delete')),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await t.tap(find.byKey(const Key('retirement-delete')));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(await store.holdings(), isEmpty);
    expect(find.text('No retirement accounts yet'), findsOneWidget);
  });

  testWidgets('swipe to delete', (t) async {
    final store = await _pump(t, seed: [_ppf()]);
    await t.drag(find.text('PPF, Test Bank'), const Offset(-600, 0));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(await store.holdings(), isEmpty);
  });

  testWidgets('a balance over a year old asks for an update', (t) async {
    await _pump(t, seed: [_ppf(balanceOn: const CalDate(2025, 11, 1))]);
    expect(find.text('Update your balance'), findsOneWidget);
    await t.tap(find.text('PPF, Test Bank'));
    await t.pumpAndSettle();
    expect(find.text('Update balance'), findsOneWidget);
  });

  testWidgets('gratuity rows stay out of this section', (t) async {
    await _pump(
      t,
      seed: [
        ManualHolding(
          id: 'g1',
          kind: RetirementMeta.kind,
          name: 'Gratuity',
          meta: const RetirementMeta(
            scheme: RetirementScheme.gratuity,
            balanceMinor: 100,
            balanceOn: CalDate(2026, 1, 1),
          ).toJson(),
        ),
      ],
    );
    expect(find.text('No retirement accounts yet'), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets('2x text, ${dark ? 'dark' : 'light'}: no overflow', (t) async {
      await _pump(t, seed: [_ppf()], dark: dark, scale: 2);
      expect(t.takeException(), isNull);
      await t.tap(find.text('PPF, Test Bank'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.tap(find.byTooltip('Edit'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
}
