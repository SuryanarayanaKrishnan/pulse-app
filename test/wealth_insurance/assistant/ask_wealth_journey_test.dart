import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/ai/ai_providers.dart';
import 'package:pulse/core/ai/assistant_providers.dart';
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/deposits.dart';
import 'package:pulse/core/engine/holdings/holding_value.dart';
import 'package:pulse/core/engine/holdings/retirement.dart';
import 'package:pulse/core/utils/money.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/wealth/deposit_providers.dart';

import '../../qa/harness.dart';
import '../../support/quick_actions.dart';
import '../journeys/journey_kit.dart';

/// Ask Pulse about cars, deposits, PPF and insurance (#584), end to end:
/// the real app over a real (in-memory) database, the clock pinned to 22 Dec
/// 2026, synthetic holdings saved through the same stores the Wealth tab
/// uses, and every question typed into the real Ask Pulse sheet. The model
/// is a fake that fails if asked, so each answer must come from the rules
/// and the real records. Asked with home AED, then again with home INR.
const _car = ManualHolding(
  id: 'car-ask',
  kind: VehicleMeta.kind,
  name: 'Family car',
  meta: {
    'v': 1,
    'make': 'Example',
    'model': 'Hatch',
    'purchasePriceMinor': 12000000,
    'purchasedOn': '2024-06-01',
    'depreciation': 'decliningBalance',
    'yearlyRatePct': 15,
  },
);

const _fd = DepositMeta(
  bank: 'Example India Bank',
  principalMinor: 50000000,
  rateBps: 700,
  startOn: CalDate(2026, 2, 1),
  maturesOn: CalDate(2027, 2, 1),
);

const _ppf = ManualHolding(
  id: 'ppf-ask',
  kind: RetirementMeta.kind,
  name: 'PPF',
  currency: 'INR',
  meta: {
    'v': 1,
    'scheme': 'ppf',
    'provider': 'Example Post Office',
    'openedOn': '2020-06-10',
    'balanceMinor': 80000000,
    'balanceOn': '2026-04-01',
  },
);

const _health = InsurancePolicy(
  id: 'pol-health-ask',
  kind: PolicyKind.health,
  insurer: 'Example Health',
  planName: 'Gold',
  premiumMinor: 420000,
  premiumFrequency: PremiumFrequency.yearly,
  startOn: CalDate(2026, 2, 1),
  renewsOn: CalDate(2027, 2, 1),
);

const _motor = InsurancePolicy(
  id: 'pol-motor-ask',
  kind: PolicyKind.motor,
  insurer: 'Example Motor',
  premiumMinor: 180000,
  renewsOn: CalDate(2027, 5, 10),
);

Future<void> _seed(Journey j) async {
  final c = j.app.container;
  await j.app.real(() async {
    await c.read(holdingStoreProvider).saveHolding(_car);
    await c.read(holdingStoreProvider).saveHolding(_ppf);
    await c.read(depositServiceProvider).save(currency: 'INR', meta: _fd);
    await c.read(insuranceStoreProvider).savePolicy(_health);
    await c.read(insuranceStoreProvider).savePolicy(_motor);
  });
  await j.settle();
}

/// Types [q] into Ask Pulse and waits for the answer.
Future<void> _ask(Journey j, String q) async {
  final t = j.tester;
  await t.enterText(find.byKey(const Key('assistant_input')), q);
  await t.pump();
  await t.tap(find.byKey(const Key('assistant_send')));
  await j.settle(8);
}

/// The text of every chat line on screen, newest last.
String _screenText(WidgetTester t) {
  final parts = <String>[];
  for (final e in find.byType(RichText).evaluate()) {
    parts.add((e.widget as RichText).text.toPlainText());
  }
  return parts.join('\n');
}

void _sees(WidgetTester t, String text) {
  expect(
    _screenText(t),
    contains(text),
    reason: 'expected "$text" in Ask Pulse',
  );
}

Future<void> _setHome(Journey j, HomeCurrency h) async {
  await j.app.real(
    () => j.app.container.read(homeCurrencyProvider.notifier).set(h),
  );
  await j.settle(6);
}

String _aed(int minor) => Money.aed((minor / 100).round(), decimals: false);
String _inr(int minor) =>
    Money.fmt((minor / 100).round(), 'INR', decimals: false);

void main() {
  testWidgets('the three wealth questions, answered in Ask Pulse from the '
      'real records, with home AED and with home INR', (tester) async {
    final model = FakeLocalModel();
    final j = await Journey.open(
      tester,
      overrides: [
        assistantAccessProvider.overrideWithValue(AssistantAccess.ready),
        aiLocalModelProvider.overrideWithValue(model),
      ],
    );
    await qaGuard(j.app, () async {
      await _seed(j);
      final book = await j.app.real(
        () => j.app.container.read(priceBookProvider.future),
      );
      final inrPerAed = book.fxTo('AED', 'INR')!;
      final aedPerInr = book.fxTo('INR', 'AED')!;

      // What the engine says, independently of Ask Pulse.
      final carValue = holdingValueMinor(_car, journeyToday)!;
      expect(carValue, lessThan(12000000));
      final fdPays = depositMaturityValueMinor(_fd);
      expect(fdPays, greaterThan(50000000));
      final ppfMatures = retirementMaturity(_ppf.retirement!)!;
      expect(ppfMatures, const CalDate(2036, 4, 1));

      await tapQuickAction(tester, 'assistant_button');
      await j.settle(4);
      expect(find.byKey(const Key('assistant_input')), findsOneWidget);

      // ---- Home AED.
      await _ask(j, 'when does my FD mature?');
      _sees(
        tester,
        'Your Example India Bank fixed deposit matures on 1 Feb 2027, in 41 '
        'days, paying about ${_inr(fdPays)} '
        '(about ${_aed((fdPays * aedPerInr).round())}).',
      );

      await _ask(j, 'how much is my car worth?');
      _sees(
        tester,
        'Your Family car is worth about ${_aed(carValue)} today, down from '
        'AED 120,000 when you bought it in Jun 2024.',
      );

      await _ask(j, 'when is my health insurance renewal?');
      _sees(
        tester,
        'Your health insurance: Example Health Gold renews on 1 Feb 2027, in '
        '41 days. Premium AED 4,200 a year.',
      );
      // Only the health policy: the motor one is not named.
      expect(_screenText(tester), isNot(contains('Example Motor')));

      await _ask(j, 'when does my PPF mature');
      _sees(tester, 'Your PPF matures on 1 Apr 2036');

      // ---- Home INR: the same questions, holdings in their own currency
      // first, the home currency after.
      await _setHome(j, HomeCurrency.inr);
      await _ask(j, 'how much is my car worth');
      _sees(
        tester,
        'Your Family car is worth about ${_aed(carValue)} '
        '(about ${_inr((carValue * inrPerAed).round())}) today',
      );

      await _ask(j, 'When does my fixed deposit mature?');
      _sees(
        tester,
        'Your Example India Bank fixed deposit matures on 1 Feb 2027, in 41 '
        'days, paying about ${_inr(fdPays)}.',
      );

      await _ask(j, 'When is my health insurance renewal?');
      _sees(
        tester,
        'Example Health Gold renews on 1 Feb 2027, in 41 days. Premium AED '
        '4,200 (about ${_inr((420000 * inrPerAed).round())}) a year.',
      );

      // Any insurance: both policies, soonest first.
      await _ask(j, 'when do my insurance policies renew');
      _sees(tester, 'You have 2 insurance policies. Next: Example Health');
      _sees(tester, 'Example Motor renews on 10 May 2027, in 139 days');

      // Read only: nothing was proposed or changed, and the model was
      // never asked.
      expect(find.byKey(const Key('assistant_confirm')), findsNothing);
      expect(model.prompts, isEmpty);
      final cars = await j.holdings(VehicleMeta.kind);
      expect(cars.single.meta, _car.meta);
      expect(j.errors(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('home INR: "spent rs. 450 at Example Cafe" books ₹450 in the '
      'real ledger after Do it; a budget in lakh is set in rupees', (
    tester,
  ) async {
    final model = FakeLocalModel();
    final j = await Journey.open(
      tester,
      overrides: [
        assistantAccessProvider.overrideWithValue(AssistantAccess.ready),
        aiLocalModelProvider.overrideWithValue(model),
      ],
    );
    await qaGuard(j.app, () async {
      await _setHome(j, HomeCurrency.inr);
      await tapQuickAction(tester, 'assistant_button');
      await j.settle(4);

      await _ask(j, 'spent rs. 450 at Example Cafe');
      _sees(tester, 'Add ₹450.00 at "Example Cafe"');
      await tester.tap(find.byKey(const Key('assistant_confirm')));
      await j.settle(8);
      final repo = j.app.container.read(repositoryProvider);
      final page = await j.app.real(() => repo.transactionsPage(limit: 20));
      final tx = page.items.singleWhere((t) => t.merchant == 'Example Cafe');
      // Stored as typed: rupees, in paise.
      final rows = await j.app.real(
        () => j.app.db!.select(j.app.db!.transactions).get(),
      );
      final row = rows.singleWhere((r) => r.merchantRaw == 'Example Cafe');
      expect(row.currency, 'INR');
      expect(row.amountMinor, 45000);
      // The ledger counts it as ₹450 of spending, its own currency kept.
      expect(tx.homeCurrency, 'INR');
      expect(tx.foreign?.currency ?? tx.currency, 'INR');
      expect(tx.spendAmount, 450);
      // Asked back, the payment reads in rupees.
      await _ask(j, 'when did i last pay example cafe');
      _sees(tester, 'Your last payment at Example Cafe was ₹450 on 22 Dec.');
      // One payment there: no empty list under the answer.
      expect(_screenText(tester), isNot(contains('Nothing here.')));

      await _ask(j, 'set groceries budget to 2 lakh');
      _sees(tester, 'Set the Groceries budget to ₹2,00,000 a month');
      await tester.tap(find.byKey(const Key('assistant_confirm')));
      await j.settle(8);
      final overview = await j.app.real(() => repo.budgetOverview());
      final groceries = overview.lines.singleWhere(
        (l) => l.category.label == 'Groceries',
      );
      expect(groceries.planned, 200000);

      // The answer reads the budget back in rupees.
      await _ask(j, 'how much is left in groceries');
      _sees(tester, 'You have ₹2,00,000 left in Groceries');
      expect(model.prompts, isEmpty);
      expect(j.errors(), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets('dark, text at 2x, home INR: long wealth answers wrap with no '
      'overflow', (tester) async {
    final j = await Journey.open(
      tester,
      dark: true,
      textScale: 2,
      overrides: [
        assistantAccessProvider.overrideWithValue(AssistantAccess.ready),
        aiLocalModelProvider.overrideWithValue(FakeLocalModel()),
      ],
    );
    await qaGuard(j.app, () async {
      await _seed(j);
      await _setHome(j, HomeCurrency.inr);
      await tapQuickAction(tester, 'assistant_button');
      await j.settle(4);
      await _ask(j, 'when do my insurance policies renew');
      _sees(tester, 'You have 2 insurance policies.');
      await _ask(j, 'how much is my car worth');
      _sees(tester, 'Your Family car is worth about AED ');
      expect(tester.takeException(), isNull);
      expect(j.errors(), isEmpty);
    });
    await shutDown(tester);
  });
}
