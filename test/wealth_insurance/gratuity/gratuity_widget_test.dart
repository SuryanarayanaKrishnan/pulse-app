import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/local/holding_store.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/wealth/gratuity_providers.dart';
import 'package:pulse/features/wealth/gratuity_screens.dart';

const _today = CalDate(2026, 12, 22);

Future<MemoryHoldingStore> _pump(
  WidgetTester tester, {
  MemoryHoldingStore? store,
  int? salaryHint,
  bool dark = false,
  double textScale = 1,
}) async {
  final s = store ?? MemoryHoldingStore();
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        holdingStoreProvider.overrideWithValue(s),
        gratuityTodayProvider.overrideWithValue(_today),
        gratuitySalaryHintProvider.overrideWith((ref) async => salaryHint),
      ],
      child: MaterialApp(
        theme: dark ? PulseTheme.dark : PulseTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(20),
            child: GratuityCard(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return s;
}

Future<ManualHolding> _seed(MemoryHoldingStore s, {int? scheme}) =>
    s.saveHolding(
      gratuityHolding(
        GratuityInput(
          joinedOn: const CalDate(2021, 12, 22),
          basicMonthlyMinor: scheme == null ? 1000000 : null,
          schemeBalanceMinor: scheme,
        ),
        _today,
      ),
    );

void main() {
  testWidgets('opt in: invite until added, nothing stored', (tester) async {
    final s = await _pump(tester);
    expect(find.byKey(const Key('gratuity_invite')), findsOneWidget);
    expect(find.text('Estimate my gratuity'), findsOneWidget);
    expect(await s.holdings(), isEmpty);
  });

  testWidgets('add: salary prefilled with a basic pay warning, then saved', (
    tester,
  ) async {
    final s = await _pump(tester, salaryHint: 1500000);
    await tester.tap(find.byKey(const Key('gratuity_start')));
    await tester.pumpAndSettle();

    final basic = tester.widget<TextField>(
      find.byKey(const Key('gratuity_basic')),
    );
    expect(basic.controller!.text, '15,000');
    expect(find.textContaining('Basic pay is often less'), findsOneWidget);

    // Save is off until there is a joining date.
    final save = find.byKey(const Key('gratuity_save'));
    expect(tester.widget<PrimaryButton>(save).onPressed, isNull);

    await tester.enterText(find.byKey(const Key('gratuity_basic')), '10000');
    await tester.tap(find.byKey(const Key('gratuity_joined')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '12/22/2018');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('22 Dec 2018'), findsOneWidget);
    expect(find.text('AED 65,000'), findsOneWidget);

    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    final all = await s.holdings();
    expect(all, hasLength(1));
    final h = all.single;
    expect(h.kind, 'retirement');
    expect(h.currency, 'AED');
    expect(h.valueMinor, 6500000);
    expect(h.retirement!.scheme, RetirementScheme.gratuity);
    expect(find.byKey(const Key('gratuity_card')), findsOneWidget);
    expect(find.text('Gratuity (estimate)'), findsOneWidget);
    expect(find.text('AED 65,000'), findsOneWidget);
    expect(find.textContaining('21 days of basic pay'), findsOneWidget);
  });

  testWidgets('edit: switch to an employer scheme balance', (tester) async {
    final s = MemoryHoldingStore();
    await _seed(s);
    await _pump(tester, store: s);
    expect(find.text('AED 35,000'), findsOneWidget);

    await tester.tap(find.byKey(const Key('gratuity_card')));
    await tester.pumpAndSettle();
    expect(find.text('Edit gratuity'), findsOneWidget);
    await tester.tap(find.byKey(const Key('gratuity_scheme')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('gratuity_balance')), '42000');
    await tester.pump();
    final save = find.byKey(const Key('gratuity_save'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    final h = (await s.holdings()).single;
    expect(h.valueMinor, 4200000);
    expect(find.text('AED 42,000'), findsOneWidget);
    expect(find.textContaining('employer savings scheme'), findsOneWidget);
  });

  testWidgets('delete: asks, then goes back to the invite', (tester) async {
    final s = MemoryHoldingStore();
    await _seed(s);
    await _pump(tester, store: s);
    await tester.tap(find.byKey(const Key('gratuity_card')));
    await tester.pumpAndSettle();
    final remove = find.byKey(const Key('gratuity_remove'));
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gratuity_confirm_remove')));
    await tester.pumpAndSettle();
    expect(await s.holdings(), isEmpty);
    expect(find.byKey(const Key('gratuity_invite')), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets('2x text, ${dark ? 'dark' : 'light'}: no overflow', (
      tester,
    ) async {
      final s = MemoryHoldingStore();
      await _pump(tester, store: s, dark: dark, textScale: 2);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('gratuity_start')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _seed(s);
      await tester.pumpWidget(const SizedBox());
      await _pump(tester, store: s, dark: dark, textScale: 2);
      expect(find.byKey(const Key('gratuity_card')), findsOneWidget);
      await tester.tap(find.byKey(const Key('gratuity_card')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
