import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Flow;
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/flex_budget.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/local/reminders.dart';
import 'package:pulse/data/premium_service.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/insurance/insurance_providers.dart';
import 'package:pulse/features/insurance/premium_link_card.dart';

import '../../flows/flow_harness.dart';

final _now = dubai(2026, 12, 22);

/// The real provider graph over a real (in-memory) ledger database, with the
/// card on a page the way the policy details screen hosts it.
Future<Flow> _open(WidgetTester tester) async {
  late Flow f;
  await tester.runAsync(() async {
    f = await Flow.open(
      now: _now,
      overrides: [
        remindersProvider.overrideWithValue(RecordingReminders()),
        priceBookProvider.overrideWith(
          (ref) async => PriceBook([
            PriceQuote(symbol: 'FX_INR_AED', price: 0.044, fetchedAt: _now),
          ]),
        ),
      ],
    );
  });
  return f;
}

Future<void> _pump(
  WidgetTester tester,
  Flow f,
  String policyId, {
  bool dark = false,
  double textScale = 1,
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: f.c,
      child: MaterialApp(
        theme: dark ? PulseTheme.dark : PulseTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: ListView(children: [PremiumLinkCard(policyId: policyId)]),
        ),
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<InsurancePolicy> _addPolicy(WidgetTester tester, Flow f) async {
  late InsurancePolicy p;
  await tester.runAsync(() async {
    p = await f.c
        .read(insuranceServiceProvider)
        .savePolicy(
          const InsurancePolicy(
            id: '',
            kind: PolicyKind.health,
            insurer: 'Sukoon Insurance',
            premiumMinor: 420000,
            premiumFrequency: PremiumFrequency.yearly,
            startOn: CalDate(2025, 12, 20),
            renewsOn: CalDate(2027, 12, 20),
          ),
        );
  });
  return p;
}

void main() {
  testWidgets(
    'journey: a payment, a matching policy, confirm on the card, budget the same, fund made',
    (tester) async {
      final f = await _open(tester);
      late String txId;
      late int spentBefore;
      await tester.runAsync(() async {
        txId = (await f.spend(
          'SUKOON INS DUBAI',
          4200,
          'health',
          at: dubai(2026, 12, 20),
        )).id;
        await f.spend('Lulu', 250, 'groceries', at: dubai(2026, 12, 5));
        spentBefore = (await f.c.read(budgetPlanProvider.future)).spentMinor;
      });
      expect(spentBefore, 445000);
      final p = await _addPolicy(tester, f);

      await _pump(tester, f, p.id);
      expect(find.text('Next premium'), findsOneWidget);
      expect(find.text('20 Dec 2027'), findsOneWidget);
      expect(find.text('Is this your premium?'), findsOneWidget);
      expect(find.text('SUKOON INS DUBAI'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('premium-confirm')));
      await tester.tap(find.byKey(const Key('premium-confirm')));
      await _settle(tester);
      expect(find.text('Is this your premium?'), findsNothing);
      expect(find.text('Premiums paid'), findsOneWidget);
      expect(find.byKey(Key('premium-linked-$txId')), findsOneWidget);

      await tester.runAsync(() async {
        f.refresh();
        final v = await f.c.read(budgetPlanProvider.future);
        expect(v.spentMinor, spentBefore, reason: 'linking adds nothing');
        expect((await f.repo.transactions()).length, 2);
      });

      await tester.ensureVisible(find.byKey(const Key('premium-save-monthly')));
      await tester.tap(find.byKey(const Key('premium-save-monthly')));
      await _settle(tester);
      expect(find.byKey(const Key('premium-fund-on')), findsOneWidget);
      expect(find.text('AED 350 a month'), findsOneWidget);
      expect(find.byKey(const Key('premium-save-monthly')), findsNothing);

      await tester.runAsync(() async {
        f.refresh();
        final v = await f.c.read(budgetPlanProvider.future);
        expect(v.spentMinor, spentBefore, reason: 'still counted once');
        final fund = v.inGroup(BudgetGroup.nonMonthly).single;
        expect(fund.fund!.contributionMinor, 35000);
        expect(fund.fund!.costMinor, 420000);
        expect(fund.spentMinor, 420000, reason: 'the premium is paid from it');
        final cat = (await f.repo.categories()).firstWhere(
          (c) => c.id == fund.id,
        );
        expect(cat.label, premiumFundCategoryName);
      });

      // Opening the card again later makes no second fund.
      await _pump(tester, f, p.id);
      expect(find.byKey(const Key('premium-fund-on')), findsOneWidget);
      await tester.runAsync(() async {
        final n = (await f.repo.categories())
            .where((c) => c.label == premiumFundCategoryName)
            .length;
        expect(n, 1);
      });
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('not this one hides the suggestion and links nothing', (
    tester,
  ) async {
    final f = await _open(tester);
    await tester.runAsync(
      () =>
          f.spend('SUKOON INSURANCE', 4200, 'health', at: dubai(2026, 12, 19)),
    );
    final p = await _addPolicy(tester, f);
    await _pump(tester, f, p.id);
    await tester.ensureVisible(find.byKey(const Key('premium-ignore')));
    await tester.tap(find.byKey(const Key('premium-ignore')));
    await _settle(tester);
    expect(find.text('Is this your premium?'), findsNothing);
    expect(find.text('Premiums paid'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets('fits at 2x text in ${dark ? 'dark' : 'light'}', (
      tester,
    ) async {
      final f = await _open(tester);
      await tester.runAsync(
        () => f.spend(
          'SUKOON INSURANCE PJSC DUBAI BRANCH',
          4200,
          'health',
          at: dubai(2026, 12, 19),
        ),
      );
      final p = await _addPolicy(tester, f);
      await _pump(tester, f, p.id, dark: dark, textScale: 2);
      expect(find.byKey(const Key('premium-card')), findsOneWidget);
      expect(find.byKey(const Key('premium-confirm')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('employer cover shows no premium card', (tester) async {
    final f = await _open(tester);
    late InsurancePolicy p;
    await tester.runAsync(() async {
      p = await f.c
          .read(insuranceServiceProvider)
          .savePolicy(
            const InsurancePolicy(
              id: '',
              kind: PolicyKind.health,
              insurer: 'Daman',
              employerProvided: true,
              renewsOn: CalDate(2027, 6, 1),
            ),
          );
    });
    await _pump(tester, f, p.id);
    expect(find.byKey(const Key('premium-card')), findsNothing);
  });
}
