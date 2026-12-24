import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/gratuity.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/core/widgets/forest_card.dart' show SplitAmount;
import 'package:pulse/core/widgets/screen_header.dart' show RoundIconButton;
import 'package:pulse/core/widgets/widgets.dart' show Pill;
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/insurance_service.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/wealth_service.dart' show UpcomingItem;
import 'package:pulse/features/insurance/claims_providers.dart';
import 'package:pulse/features/insurance/insurance_providers.dart';
import 'package:pulse/features/wealth/bond_providers.dart';
import 'package:pulse/features/wealth/bond_screens.dart';
import 'package:pulse/features/wealth/deposit_providers.dart';
import 'package:pulse/features/wealth/deposit_screens.dart';
import 'package:pulse/features/wealth/gratuity_providers.dart';
import 'package:pulse/features/wealth/retirement_providers.dart';
import 'package:pulse/features/wealth/vehicle_providers.dart';
import 'package:pulse/features/wealth/wealth_sections.dart';

import 'journey_driver.dart';

/// The wealth and insurance features as a person uses them, in the real app
/// on a phone: add a car, an FD, a bond, PPF, the gratuity estimate, a health
/// policy with a claim, switch the home currency, and delete it all again.
///
/// Registered in integration_test/journeys_test.dart (run on an iPhone
/// simulator by .github/workflows/ios-journeys.yml; pick one with the
/// workflow's `only` input, for example `only: wealth_car`). The same bodies
/// run as widget tests in test/wealth_insurance/device_journeys/.
///
/// Synthetic data only. Every journey removes what it added, even when it
/// fails half way, so the suite order does not matter.
class WealthJourney {
  const WealthJourney(this.id, this.what, this.run);
  final String id;
  final String what;
  final Future<void> Function(JourneyDriver d) run;
}

const wealthJourneys = <WealthJourney>[
  WealthJourney('wealth_car', 'A car moves net worth', carJourney),
  WealthJourney('wealth_fd', 'An FD matures in Upcoming', fdJourney),
  WealthJourney('wealth_bond', 'A bond adds its value', bondJourney),
  WealthJourney('wealth_ppf', 'PPF in rupees', ppfJourney),
  WealthJourney('wealth_gratuity', 'The gratuity estimate', gratuityJourney),
  WealthJourney(
    'health_claim',
    'A health policy and a paid claim',
    healthJourney,
  ),
  WealthJourney(
    'home_currency_inr',
    'Totals in rupees and back',
    currencyJourney,
  ),
  WealthJourney(
    'wealth_delete_all',
    'Delete everything added',
    deleteAllJourney,
  ),
];

// ---- the journeys ----------------------------------------------------------

/// Add a car bought today, see net worth go up by its price on the Wealth
/// hero, edit the price, then delete it from its page and see the total
/// return.
Future<void> carJourney(JourneyDriver d) => _guarded(d, (made) async {
  final before = await netWorth(d);
  await heroShows(d, before);

  await openAddToWealth(d);
  await d.tapKey('wealth-add-vehicle', what: 'Car under Add to Wealth');
  await d.see(find.text('Add a car'), 'the Add a car sheet');
  await d.typeKey('vehicle-name', 'QA journey car');
  await d.typeKey('vehicle-price', '120000');
  await d.hideKeyboard();
  await d.tapKey('vehicle-date', what: 'Bought on');
  await d.pickToday();
  await d.see(find.byKey(const Key('vehicle-preview')), 'the value preview');
  await d.shot('car-form');
  await d.tapKey('vehicle-save', what: 'Save car');

  final car = _one(await made.newHoldings(d, VehicleMeta.kind), 'car', d);
  expect(car.name, 'QA journey car');
  expect(car.vehicle!.purchasedOn, d.today);
  final price = await toHome(d, 120000);
  // Bought today: worth what was paid.
  final added = (await assetValue(d, car.id))!;
  expect(added, closeTo(price, 0.01), reason: 'car value today');
  expect(await netWorth(d), closeTo(before + added, 0.01));
  await heroShows(d, before + added);
  await d.shot('net-worth-with-car');

  // Its tile, its row, its page; edit the price.
  await openTile(d, AssetKind.vehicle);
  await d.tapKey('vehicle-row-${car.id}', what: 'the car on its page');
  await d.tapKey('vehicle-edit', what: 'Edit');
  await d.see(find.text('Edit car'), 'the Edit car sheet');
  await d.typeKey('vehicle-price', '90000');
  await d.hideKeyboard();
  await d.tapKey('vehicle-save', what: 'Save car');
  final edited = (await assetValue(d, car.id))!;
  expect(edited, closeTo(await toHome(d, 90000), 0.01));
  expect(await netWorth(d), closeTo(before + edited, 0.01));

  // Delete from its page.
  await d.tapKey('vehicle-delete', what: 'Delete car');
  await d.tapKey('vehicle-delete-confirm', what: 'Delete in the question');
  expect(await made.newHoldings(d, VehicleMeta.kind), isEmpty);
  expect(await netWorth(d), closeTo(before, 0.01));
  await heroShows(d, before);
});

/// Add a one month FD, see its maturity in Upcoming on Wealth with its two
/// reminders waiting, open it from there, delete it, and see the reminders
/// and the Upcoming line go.
Future<void> fdJourney(JourneyDriver d) => _guarded(d, (made) async {
  final before = await netWorth(d);
  await openAddToWealth(d);
  await d.tapKey('wealth-add-deposit', what: 'Fixed deposit under Add');
  await d.see(find.text('Add a fixed deposit'), 'the FD sheet');
  await d.typeKey('fd_bank', 'QA Journey Bank');
  await d.typeKey('fd_principal', '100000');
  await d.typeKey('fd_rate', '5');
  await d.typeKey('fd_months', '1');
  await d.hideKeyboard();
  await d.shot('fd-form');
  await d.tapKey('fd_save', what: 'Save FD');

  final fd = _one(await made.newHoldings(d, DepositMeta.kind), 'FD', d);
  final m = fd.deposit!;
  expect(m.startOn, d.today);
  expect(m.maturesOn > d.today, isTrue, reason: 'matures ${m.maturesOn}');
  expect(m.maturesOn.daysSince(d.today), inInclusiveRange(28, 31));
  final added = (await assetValue(d, fd.id))!;
  expect(added, closeTo(await toHome(d, 100000), 0.01));
  expect(await netWorth(d), closeTo(before + added, 0.01));
  await heroShows(d, before + added);

  // Two reminders, 7 days and 1 day before maturity, waiting to fire.
  final ids = [
    for (final n in depositReminderDays) depositNotificationId(fd.id, n),
  ];
  final pending = await d.pendingReminderIds();
  expect(
    pending.containsAll(ids),
    isTrue,
    reason: 'FD maturity reminders not scheduled (want $ids)',
  );

  // Upcoming on Wealth lists the maturity and opens the deposit.
  final up = (await upcoming(d)).where((u) => u.refId == fd.id).toList();
  expect(up, hasLength(1), reason: 'the FD maturity in Upcoming');
  expect(up.single.date, m.maturesOn);
  final row = await upcomingRow(d, 'QA Journey Bank fixed deposit');
  await d.shot('fd-in-upcoming');
  await d.tap(row, 'the FD in Upcoming');
  await d.see(find.byType(DepositDetailScreen), 'the FD page');
  await d.back();

  // Delete from its page, reached from its tile.
  await openTile(d, AssetKind.fixedDeposit);
  await d.tapKey('fd_row_${fd.id}', what: 'the FD row');
  await d.tapKey('fd_delete', what: 'Delete FD');
  await d.confirm('Delete');
  expect(await made.newHoldings(d, DepositMeta.kind), isEmpty);
  expect(await netWorth(d), closeTo(before, 0.01));
  final after = await d.pendingReminderIds();
  expect(after.intersection(ids.toSet()), isEmpty, reason: 'reminders left');
  expect((await upcoming(d)).where((u) => u.refId == fd.id), isEmpty);
  await heroShows(d, before);
});

/// Add a corporate bond that matures in 20 days: its value counts, its
/// maturity shows in Upcoming with a reminder, then delete it.
Future<void> bondJourney(JourneyDriver d) => _guarded(d, (made) async {
  final before = await netWorth(d);
  final maturity = d.today.addDays(20);
  await openAddToWealth(d);
  await d.tapKey('wealth-add-bond', what: 'Bond under Add');
  await d.see(find.text('Add a bond'), 'the Add a bond sheet');
  await d.typeKey('bond-issuer', 'QA Example Finance');
  await d.typeKey('bond-face', '1000');
  await d.typeKey('bond-units', '10');
  await d.typeKey('bond-rate', '6');
  await d.hideKeyboard();
  await d.tapKey('bond-maturity', what: 'Matures on');
  await d.pickDate(maturity);
  await d.shot('bond-form');
  await d.tapKey('bond-save', what: 'Save bond');

  final bond = _one(await made.newHoldings(d, BondMeta.kind), 'bond', d);
  expect(bond.bond!.maturesOn, maturity);
  final added = (await assetValue(d, bond.id))!;
  // Face value plus at most a year of 6% interest.
  final face = await toHome(d, 10000);
  expect(added, greaterThanOrEqualTo(face - 0.01));
  expect(added, lessThanOrEqualTo(face * 1.06 + 0.01));
  expect(await netWorth(d), closeTo(before + added, 0.01));
  await heroShows(d, before + added);

  final pending = await d.pendingReminderIds();
  expect(
    pending.contains(bondReminderId(bond.id)),
    isTrue,
    reason: 'no maturity reminder for the bond',
  );
  final up = (await upcoming(d)).where((u) => u.refId == bond.id).toList();
  expect(
    up.map((u) => u.detail),
    contains('Matures, AED 10,000 paid back'),
    reason: 'bond maturity in Upcoming: ${up.map((u) => u.detail)}',
  );
  final row = await upcomingRow(d, 'Matures, AED 10,000 paid back');
  await d.shot('bond-in-upcoming');
  await d.tap(row, 'the bond in Upcoming');
  await d.see(find.byType(BondDetailScreen), 'the bond page');
  await d.back();

  await openTile(d, AssetKind.bonds);
  await d.tapKey('bond-row-${bond.id}', what: 'the bond row');
  await d.tapKey('bond-delete', what: 'Delete bond');
  await d.confirm('Delete');
  expect(await made.newHoldings(d, BondMeta.kind), isEmpty);
  expect(await netWorth(d), closeTo(before, 0.01));
  expect(
    (await d.pendingReminderIds()).contains(bondReminderId(bond.id)),
    isFalse,
    reason: 'bond reminder left after delete',
  );
  expect((await upcoming(d)).where((u) => u.refId == bond.id), isEmpty);
});

/// Add a PPF account of ₹5,00,000: it stays in rupees, counts in the home
/// currency at the rupee rate, shows ₹5,00,000 on its page; then delete it.
Future<void> ppfJourney(JourneyDriver d) => _guarded(d, (made) async {
  final before = await netWorth(d);
  await openAddToWealth(d);
  await d.tapKey('wealth-add-retirement', what: 'Retirement under Add');
  await d.see(find.text('Add a retirement account'), 'the retirement sheet');
  await d.tapKey('retirement-scheme-ppf', what: 'PPF');
  await d.typeKey('retirement-balance', '500000');
  await d.hideKeyboard();
  await d.tap(find.text('Use today'), 'Use today');
  await d.shot('ppf-form');
  await d.tapKey('retirement-save', what: 'Save account');

  final ppf = _one(
    [
      for (final h in await made.newHoldings(d, RetirementMeta.kind))
        if (h.retirement?.scheme == RetirementScheme.ppf) h,
    ],
    'PPF account',
    d,
  );
  expect(ppf.currency, 'INR');
  expect(ppf.retirement!.balanceOn, d.today);
  final asset = (await assets(d)).singleWhere((a) => a.id == ppf.id);
  expect(asset.kind, AssetKind.retirement);
  final home = d.container.read(homeMoneyProvider).code;
  if (home == 'INR') {
    expect(asset.value, closeTo(500000, 0.01));
  } else {
    expect(asset.originalMinor, 50000000);
    expect(asset.originalCurrency, 'INR');
    final rate = (await priceBook(d)).fxTo('INR', home)!;
    expect(asset.value, closeTo((50000000 * rate).round() / 100, 0.011));
  }
  expect(await netWorth(d), closeTo(before + asset.value, 0.01));
  await heroShows(d, before + asset.value);

  await openTile(d, AssetKind.retirement);
  await d.see(
    find.byKey(Key('retirement_swipe_${ppf.id}')),
    'the PPF row on its page',
  );
  await d.shot('ppf-on-page');
  // Rupees read as rupees everywhere else (the FD page shows ₹5,00,000).
  if (find.textContaining('₹5,00,000').evaluate().isEmpty) {
    made.problem(
      'The PPF page does not show ₹5,00,000 for a ₹5,00,000 balance. '
      'Saw: ${_texts(d).where((t) => t.contains('500') || t.contains('5,00')).join(' | ')}',
    );
  }
  await d.tapKey('retirement_swipe_${ppf.id}', what: 'the PPF row');
  await d.tapKey('retirement-delete', what: 'Delete account');
  await d.confirm('Delete');
  expect(
    (await made.newHoldings(
      d,
      RetirementMeta.kind,
    )).where((h) => h.id == ppf.id),
    isEmpty,
  );
  expect(await netWorth(d), closeTo(before, 0.01));
});

/// Turn on the UAE gratuity estimate (joined 15 Jan 2018, basic AED 10,000):
/// net worth counts the estimate the engine works out for today, its card
/// shows on the retirement page; then remove it.
Future<void> gratuityJourney(JourneyDriver d) => _guarded(d, (made) async {
  final existing = await d.real(
    () => d.container.read(gratuityHoldingProvider.future),
  );
  if (existing != null) {
    throw TestFailure(
      'A gratuity estimate is already on this phone, so this journey '
      'cannot add its own without changing it.',
    );
  }
  final before = await netWorth(d);
  await openAddToWealth(d);
  await d.tapKey('wealth-add-gratuity', what: 'Gratuity under Add');
  await d.tapKey('gratuity_joined', what: 'Joined on');
  await d.pickDate(const CalDate(2018, 1, 15));
  await d.typeKey('gratuity_basic', '10000');
  await d.hideKeyboard();
  await d.shot('gratuity-form');
  await d.tapKey('gratuity_save', what: 'Save gratuity');

  final g = _one(
    [
      for (final h in await made.newHoldings(d, RetirementMeta.kind))
        if (h.retirement?.scheme == RetirementScheme.gratuity) h,
    ],
    'gratuity estimate',
    d,
  );
  final estAed = gratuityValueMinor(g.retirement!, d.today)! / 100;
  // Almost 9 years in: more than five years at 21 days' basic pay.
  expect(estAed, greaterThan(10000 * 21 * 5 / 30));
  final est = await toHome(d, estAed);
  final asset = (await assets(d)).singleWhere((a) => a.id == g.id);
  expect(asset.value, closeTo(est, 0.011));
  expect(await netWorth(d), closeTo(before + asset.value, 0.01));
  await heroShows(d, before + asset.value);

  await openTile(d, AssetKind.retirement);
  await d.see(find.byKey(const Key('gratuity_card')), 'the gratuity card');
  await d.shot('gratuity-card');
  await d.tapKey('gratuity_card', what: 'the gratuity card');
  await d.tapKey('gratuity_remove', what: 'Remove');
  await d.confirm('Remove');
  expect(
    await d.real(() => d.container.read(gratuityHoldingProvider.future)),
    isNull,
  );
  expect(await netWorth(d), closeTo(before, 0.01));
});

/// Add a health policy renewing in 20 days with one person on it, see its
/// renewal reminders, add a claim, mark it paid back, then delete the claim
/// and the policy. Cover is not owned, so net worth never moves.
Future<void> healthJourney(JourneyDriver d) => _guarded(d, (made) async {
  final before = await netWorth(d);
  final renews = d.today.addDays(20);
  await openAddToWealth(d);
  await d.tapKey('wealth-add-policy', what: 'Insurance policy under Add');
  await d.see(find.text('Add a policy'), 'the Add a policy sheet');
  await d.tap(find.widgetWithText(Pill, PolicyKind.health.label), 'Health');
  await d.typeKey('policy-insurer', 'QA Health Insurer');
  await d.hideKeyboard();
  await d.tapKey('policy-date', what: 'Renews on');
  await d.pickDate(renews);
  await d.tapKey('policy-more', what: 'More details');
  await d.typeKey('policy-member', 'QA Person');
  await d.tap(find.byTooltip('Add person'), 'Add person');
  await d.hideKeyboard();
  await d.shot('policy-form');
  await d.tapKey('policy-save', what: 'Save policy');

  final p = _one(await made.newPolicies(d), 'health policy', d);
  expect(p.kind, PolicyKind.health);
  expect(p.renewsOn, renews);
  expect(p.members, ['QA Person']);
  expect(await netWorth(d), closeTo(before, 0.01), reason: 'cover is no asset');
  // 7 days and 1 day before renewal (30 days before is already past).
  final ids = InsuranceService.reminderIds(p.id).toSet();
  final pending = await d.pendingReminderIds();
  expect(
    pending.intersection(ids),
    hasLength(2),
    reason: 'renewal reminders waiting: ${pending.intersection(ids)}',
  );
  final renewal = (await upcoming(d)).where((u) => u.refId == p.id).toList();
  expect(renewal, hasLength(1), reason: 'the renewal in Upcoming');

  // A claim from the policy's Claims page.
  await d.go('/insurance');
  await d.tapKey('policy-row-${p.id}', what: 'the policy');
  await d.tapKey('policy-claims', what: 'Claims');
  await d.tapKey('claims-empty-add', what: 'Add a claim');
  await d.typeKey('claim-amount', '1200');
  await d.hideKeyboard();
  await d.tap(find.widgetWithText(Pill, 'QA Person').last, 'QA Person');
  await d.shot('claim-form');
  await d.tapKey('claim-save', what: 'Save claim');
  var claim = _one(await made.newClaims(d), 'claim', d);
  expect(claim.amountClaimedMinor, 120000);
  expect(claim.member, 'QA Person');
  expect(claim.status, ClaimStatus.submitted);
  await d.see(find.text('Submitted'), 'Submitted on the claim row');
  final claimRef = claimUpcomingRef(p.id, claim.id);
  expect(
    (await upcoming(d)).where((u) => u.refId == claimRef),
    hasLength(1),
    reason: 'the open claim in Upcoming',
  );

  // Paid back: AED 1,000 of the 1,200.
  await d.tapKey('claim-row-${claim.id}', what: 'the claim');
  await d.tapKey('claim-status-paid', what: 'Paid back');
  await d.typeKey('claim-paid', '1000');
  await d.hideKeyboard();
  await d.tapKey('claim-save', what: 'Save changes');
  claim = _one(await made.newClaims(d), 'claim', d);
  expect(claim.status, ClaimStatus.paid);
  expect(claim.amountPaidMinor, 100000);
  await d.see(find.text('Paid back'), 'Paid back on the claim row');
  await d.shot('claim-paid');
  expect(
    (await upcoming(d)).where((u) => u.refId == claimRef),
    isEmpty,
    reason: 'a paid claim still waits in Upcoming',
  );
  expect(await netWorth(d), closeTo(before, 0.01));

  // Delete the claim, then the policy.
  await d.tapKey('claim-row-${claim.id}', what: 'the claim');
  await d.tapKey('claim-delete', what: 'Delete claim');
  await d.tapKey('claim-delete-confirm', what: 'Delete in the question');
  expect(await made.newClaims(d), isEmpty);
  await d.back();
  await d.tapKey('policy-delete', what: 'Delete policy');
  await d.tapKey('policy-delete-confirm', what: 'Delete in the question');
  expect(await made.newPolicies(d), isEmpty);
  final after = await d.pendingReminderIds();
  expect(after.intersection(ids), isEmpty, reason: 'renewal reminders left');
  expect((await upcoming(d)).where((u) => u.refId == p.id), isEmpty);
});

/// Settings > Look and notifications > Currency: switch totals to ₹, see
/// rupee totals on Wealth, Budget and Home, then switch back to AED and see
/// the same net worth as before.
Future<void> currencyJourney(JourneyDriver d) => _guarded(d, (made) async {
  if (d.container.read(homeCurrencyProvider) != HomeCurrency.aed) {
    throw TestFailure('Totals were not in AED at the start of this journey.');
  }
  // A payment this month, so Budget and Home have a total to show.
  final pay = await d.real(
    () => d.container
        .read(repositoryProvider)
        .addManualTransaction(
          merchant: 'QA rupee check',
          amount: 85,
          category: SpendCategory.defaults.firstWhere(
            (c) => c.id == 'groceries',
            orElse: () => SpendCategory.defaults.first,
          ),
        ),
  );
  try {
    invalidateLedgerIn(d.container);
    final before = await netWorth(d);
    await heroShows(d, before, code: 'AED');

    await _pickHome(d, 'INR', '₹');
    expect(d.container.read(homeCurrencyProvider), HomeCurrency.inr);
    final rate = (await priceBook(d)).fxTo('AED', 'INR')!;
    final inr = await netWorth(d);
    // Each holding converts on its own, so allow a rupee of rounding each.
    expect(inr, closeTo(before * rate, 0.002 * (before * rate).abs() + 50));
    await heroShows(d, inr, code: 'INR');
    await d.see(
      find.textContaining('₹', findRichText: true),
      '₹ on the Wealth tab',
    );
    await d.shot('wealth-in-rupees');

    await d.go('/budget');
    await d.settle();
    await d.see(find.textContaining('₹', findRichText: true), '₹ on Budget');
    final aedOnBudget = _texts(d).where((s) => s.contains('AED')).toList();
    expect(
      aedOnBudget,
      isEmpty,
      reason: 'Budget still shows AED totals with ₹ picked: $aedOnBudget',
    );
    await d.shot('budget-in-rupees');

    // Home's total is the budget tile (spent of planned); without a budget
    // it is one line with what was spent so far (#623). Both in ₹.
    await d.go('/home');
    await d.settle();
    d.container.invalidate(budgetProvider);
    final plan = await d.real(() => d.container.read(budgetProvider.future));
    if (plan.planned > 0) {
      final spent = find.byKey(const Key('home_spent_why'));
      await d.see(spent, 'the budget total on Home');
      await d.see(
        find.descendant(of: spent, matching: find.textContaining('₹')),
        'the Home budget total in ₹',
      );
    } else {
      final spent = find.byKey(const Key('home_spent_no_budget'));
      await d.see(spent, 'what was spent so far on Home, with no budget');
      await d.see(
        find.descendant(of: spent, matching: find.textContaining('₹')),
        'the Home spent so far in ₹',
      );
    }
    await d.shot('home-in-rupees');

    await _pickHome(d, 'AED', 'AED');
    expect(d.container.read(homeCurrencyProvider), HomeCurrency.aed);
    expect(await netWorth(d), closeTo(before, 0.01));
    await heroShows(d, before, code: 'AED');
    await d.shot('back-in-aed');
  } finally {
    await d.real(
      () => d.container.read(repositoryProvider).deleteTransaction(pay.id),
    );
    invalidateLedgerIn(d.container);
  }
});

/// Put one of each in at once (car, FD, bond, PPF, gratuity, health policy
/// with a claim), see the total rise by their sum, then delete each from
/// its own page and see the total come back to the fil and nothing left in
/// Upcoming or the reminders.
Future<void> deleteAllJourney(JourneyDriver d) => _guarded(d, (made) async {
  if (await d.real(() => d.container.read(gratuityHoldingProvider.future)) !=
      null) {
    throw TestFailure('A gratuity estimate is already on this phone.');
  }
  final before = await netWorth(d);
  final c = d.container;
  final today = d.today;
  late final InsurancePolicy policy;
  await d.real(() async {
    final store = c.read(holdingStoreProvider);
    await store.saveHolding(
      ManualHolding(
        id: '',
        kind: VehicleMeta.kind,
        name: 'QA cleanup car',
        meta: VehicleMeta(
          purchasePriceMinor: 8000000,
          purchasedOn: today,
        ).toJson(),
      ),
    );
    await c
        .read(depositServiceProvider)
        .save(
          currency: 'AED',
          meta: DepositMeta(
            bank: 'QA Cleanup Bank',
            principalMinor: 5000000,
            rateBps: 400,
            startOn: today,
            maturesOn: today.addDays(45),
          ),
        );
    await c
        .read(bondServiceProvider)
        .save(
          name: 'QA Cleanup Bond',
          currency: 'AED',
          meta: BondMeta(
            issuer: 'QA Cleanup Bond',
            faceValueMinor: 100000,
            units: 5,
            couponRateBps: 500,
            maturesOn: today.addDays(25),
          ),
        );
    final ppf = ManualHolding(
      id: '',
      kind: RetirementMeta.kind,
      name: 'QA cleanup PPF',
      currency: 'INR',
      meta: RetirementMeta(
        scheme: RetirementScheme.ppf,
        balanceMinor: 20000000,
        balanceOn: today,
      ).toJson(),
    );
    await store.saveHolding(
      ppf.copyWith(valueMinor: retirementValueToday(ppf, today)),
    );
    await store.saveHolding(
      gratuityHolding(
        const GratuityInput(
          joinedOn: CalDate(2020, 3, 1),
          basicMonthlyMinor: 800000,
        ),
        today,
      ),
    );
    final svc = c.read(insuranceServiceProvider);
    policy = await svc.savePolicy(
      InsurancePolicy(
        id: '',
        kind: PolicyKind.health,
        insurer: 'QA Cleanup Health',
        renewsOn: today.addDays(15),
        members: const ['QA Person'],
      ),
    );
    await svc.saveClaim(
      InsuranceClaim(
        id: '',
        policyId: policy.id,
        claimedOn: today,
        amountClaimedMinor: 50000,
        status: ClaimStatus.submitted,
      ),
    );
  });
  refreshAll(d);

  final added = await made.newHoldings(d, null);
  expect(added, hasLength(5), reason: 'seeded: ${added.map((h) => h.name)}');
  final byId = {for (final a in await assets(d)) a.id: a};
  var sum = 0.0;
  for (final h in added) {
    final a = byId[h.id];
    expect(a, isNotNull, reason: '${h.name} is not in net worth');
    sum += a!.value;
  }
  expect(await netWorth(d), closeTo(before + sum, 0.02));
  await heroShows(d, before + sum);
  final reminderIds = <int>{
    for (final h in added)
      if (h.kind == DepositMeta.kind)
        for (final n in depositReminderDays) depositNotificationId(h.id, n),
    for (final h in added)
      if (h.kind == BondMeta.kind) bondReminderId(h.id),
    ...InsuranceService.reminderIds(policy.id),
  };
  expect(
    (await d.pendingReminderIds()).intersection(reminderIds),
    isNotEmpty,
    reason: 'none of their reminders were scheduled',
  );
  await d.shot('everything-added');

  String idOf(String kind, [RetirementScheme? s]) => added
      .firstWhere(
        (h) => h.kind == kind && (s == null || h.retirement?.scheme == s),
      )
      .id;

  await openTile(d, AssetKind.vehicle);
  await d.tapKey('vehicle-row-${idOf(VehicleMeta.kind)}', what: 'the car');
  await d.tapKey('vehicle-delete', what: 'Delete car');
  await d.tapKey('vehicle-delete-confirm', what: 'Delete in the question');

  await openTile(d, AssetKind.fixedDeposit);
  await d.tapKey('fd_row_${idOf(DepositMeta.kind)}', what: 'the FD');
  await d.tapKey('fd_delete', what: 'Delete FD');
  await d.confirm('Delete');

  await openTile(d, AssetKind.bonds);
  await d.tapKey('bond-row-${idOf(BondMeta.kind)}', what: 'the bond');
  await d.tapKey('bond-delete', what: 'Delete bond');
  await d.confirm('Delete');

  await openTile(d, AssetKind.retirement);
  await d.tapKey(
    'retirement_swipe_${idOf(RetirementMeta.kind, RetirementScheme.ppf)}',
    what: 'the PPF row',
  );
  await d.tapKey('retirement-delete', what: 'Delete account');
  await d.confirm('Delete');

  await openTile(d, AssetKind.retirement);
  await d.tapKey('gratuity_card', what: 'the gratuity card');
  await d.tapKey('gratuity_remove', what: 'Remove');
  await d.confirm('Remove');

  await d.go('/insurance');
  await d.tapKey('policy-row-${policy.id}', what: 'the health policy');
  await d.tapKey('policy-delete', what: 'Delete policy');
  await d.tapKey('policy-delete-confirm', what: 'Delete in the question');

  expect(
    (await made.newHoldings(d, null)).map((h) => h.name),
    isEmpty,
    reason: 'left after deleting',
  );
  expect(await made.newPolicies(d), isEmpty);
  final claimsLeft = await made.newClaims(d);
  expect(claimsLeft, isEmpty, reason: 'a deleted policy left its claim behind');
  expect(await netWorth(d), closeTo(before, 0.01));
  await heroShows(d, before);
  final ups = await upcoming(d);
  final ids = {for (final h in added) h.id, policy.id};
  expect(
    ups.where((u) => ids.any((id) => u.refId.startsWith(id))),
    isEmpty,
    reason: 'Upcoming still lists deleted items',
  );
  expect(
    (await d.pendingReminderIds()).intersection(reminderIds),
    isEmpty,
    reason: 'reminders left for deleted items',
  );
  await d.shot('everything-deleted');
});

// ---- steps a person takes --------------------------------------------------

/// Opens "Add to Wealth" from the plus in the Wealth header.
Future<void> openAddToWealth(JourneyDriver d) async {
  await d.go('/wealth');
  final plus = find.ancestor(
    of: find.byIcon(Icons.add_rounded),
    matching: find.byType(RoundIconButton),
  );
  await d.tap(plus, 'the + on Wealth');
  await d.see(find.text('Add to Wealth'), 'the Add to Wealth sheet');
}

/// Opens the Wealth tile of [kind] (the page behind it).
Future<void> openTile(JourneyDriver d, AssetKind kind) async {
  await d.go('/wealth');
  await d.tapKey('wealth-tile-${kind.name}', what: 'the ${kind.name} tile');
}

/// The Upcoming line reading [text] on the Wealth tab.
Future<Finder> upcomingRow(JourneyDriver d, String text) async {
  await d.go('/wealth');
  final section = find.byType(UpcomingSection);
  await d.see(section, 'Upcoming on Wealth');
  final row = find.descendant(of: section, matching: find.text(text));
  await d.see(row, '"$text" in Upcoming');
  return row;
}

/// Settings > Look and notifications > More preferences > Currency.
Future<void> _pickHome(JourneyDriver d, String code, String shown) async {
  await d.go('/settings');
  await d.tap(find.text('Look and notifications'), 'Look and notifications');
  final row = find.byKey(const Key('settings_currency_row'));
  if (row.evaluate().isEmpty) {
    await d.tapKey('settings_more_preferences', what: 'More preferences');
  }
  await d.tapKey('settings_currency_row', what: 'Currency');
  await d.tapKey('home-currency-option-$code', what: 'the $code option');
  // With nothing to convert it is the plain question; with budgets, goals or
  // a salary it is the one confirm that lists them old and new (#631).
  final plain = find.text(
    'Totals will show in $shown. Your payments keep their own currency.',
  );
  final sheet = find.byKey(const Key('home-currency-convert-sheet'));
  await d.until(
    () => plain.evaluate().isNotEmpty || sheet.evaluate().isNotEmpty,
    max: const Duration(seconds: 8),
  );
  if (sheet.evaluate().isNotEmpty) {
    await d.see(
      find.text(code == 'INR' ? 'Switch to rupees?' : 'Switch to dirhams?'),
      'the convert question',
    );
    await d.see(
      find.byKey(const Key('home-currency-rate')).first,
      'the rate the plans convert at',
    );
    await d.shot('currency-convert-$code');
    await d.tapKey('home-currency-confirm', what: 'Convert and switch');
  } else {
    await d.see(plain, 'the switch question');
    await d.shot('currency-question-$code');
    await d.tapKey('home-currency-confirm', what: 'Switch');
  }
  final value = find.byKey(const Key('settings_currency_value'));
  final want = code == 'INR' ? '₹ INR' : 'AED';
  final ok = await d.until(
    () =>
        value.evaluate().isNotEmpty &&
        d.tester.widget<Text>(value.first).data == want,
    max: const Duration(seconds: 8),
  );
  expect(ok, isTrue, reason: 'Settings does not say $want. ${d.screen}');
}

// ---- what the app holds ----------------------------------------------------

/// Net worth as the hero should read it, in the home currency.
Future<double> netWorth(JourneyDriver d) async {
  d.container.invalidate(netWorthProvider);
  final nw = await d.real(() => d.container.read(netWorthProvider.future));
  return nw.total;
}

Future<List<Asset>> assets(JourneyDriver d) async {
  d.container.invalidate(assetsProvider);
  return d.real(() => d.container.read(assetsProvider.future));
}

Future<double?> assetValue(JourneyDriver d, String id) async {
  for (final a in await assets(d)) {
    if (a.id == id) return a.value;
  }
  return null;
}

Future<PriceBook> priceBook(JourneyDriver d) =>
    d.real(() => d.container.read(priceBookProvider.future));

/// [aed] in the home currency.
Future<double> toHome(JourneyDriver d, double aed) async {
  final home = d.container.read(homeMoneyProvider).code;
  if (home == 'AED') return aed;
  return ((aed * 100 * (await priceBook(d)).fxTo('AED', home)!).round()) / 100;
}

Future<List<UpcomingItem>> upcoming(JourneyDriver d) async {
  for (final p in [
    depositUpcomingProvider,
    bondUpcomingProvider,
    policyUpcomingProvider,
    bondsProvider,
    upcomingProvider,
  ]) {
    d.container.invalidate(p);
  }
  d.container.invalidate(wealthUpcomingProvider);
  return d.real(() => d.container.read(wealthUpcomingProvider.future));
}

/// Waits for the Wealth hero to read [expected] (and [code] when given).
Future<void> heroShows(JourneyDriver d, double expected, {String? code}) async {
  await d.go('/wealth');
  final f = find.descendant(
    of: find.byKey(const Key('wealth_hero')),
    matching: find.byType(SplitAmount),
  );
  // The Wealth tab tip scrolls its own target into view on a first visit,
  // which can leave the hero above the screen: bring it back, as a person
  // scrolling up would.
  if (f.evaluate().isEmpty) {
    await d.reveal(find.byKey(const Key('wealth_hero')));
  }
  SplitAmount? last;
  final ok = await d.until(() {
    if (f.evaluate().isEmpty) return false;
    last = d.tester.widget<SplitAmount>(f.first);
    return (last!.value - expected).abs() < 0.011 &&
        (code == null || last!.currencyCode == code);
  }, max: const Duration(seconds: 12));
  if (!ok) {
    throw TestFailure(
      'The Wealth hero reads ${last == null ? 'nothing' : '${last!.currencyCode} ${last!.value}'}, '
      'expected ${code ?? ''} $expected. ${d.screen}',
    );
  }
}

List<String> _texts(JourneyDriver d) => [
  for (final w in d.tester.widgetList<Text>(find.byType(Text)))
    if (w.data != null) w.data!,
  for (final w in d.tester.widgetList<RichText>(find.byType(RichText)))
    w.text.toPlainText(),
];

T _one<T>(List<T> found, String what, JourneyDriver d) {
  if (found.length != 1) {
    throw TestFailure(
      'Expected one new $what saved, found ${found.length}. ${d.screen}',
    );
  }
  return found.single;
}

/// Everything holding, policy and claim that was there before a journey, so
/// it can find what it added and remove it again.
class Made {
  Made._(this.holdingIds, this.policyIds, this.claimIds, this.home);
  final Set<String> holdingIds, policyIds, claimIds;
  final HomeCurrency home;

  /// Something wrong that should not stop the journey (it still deletes
  /// what it added); the journey fails with all of them at the end.
  final problems = <String>[];
  void problem(String what) => problems.add(what);

  static Future<Made> snapshot(JourneyDriver d) async {
    final c = d.container;
    return d.real(() async {
      final svc = c.read(insuranceServiceProvider);
      return Made._(
        {for (final h in await c.read(holdingStoreProvider).holdings()) h.id},
        {for (final p in await svc.policies()) p.id},
        {for (final x in await svc.claims()) x.id},
        c.read(homeCurrencyProvider),
      );
    });
  }

  Future<List<ManualHolding>> newHoldings(JourneyDriver d, String? kind) =>
      d.real(() async {
        final all = await d.container
            .read(holdingStoreProvider)
            .holdings(kind: kind);
        return [
          for (final h in all)
            if (!holdingIds.contains(h.id)) h,
        ];
      });

  Future<List<InsurancePolicy>> newPolicies(JourneyDriver d) =>
      d.real(() async {
        final all = await d.container.read(insuranceServiceProvider).policies();
        return [
          for (final p in all)
            if (!policyIds.contains(p.id)) p,
        ];
      });

  Future<List<InsuranceClaim>> newClaims(JourneyDriver d) => d.real(() async {
    final all = await d.container.read(insuranceServiceProvider).claims();
    return [
      for (final x in all)
        if (!claimIds.contains(x.id)) x,
    ];
  });
}

/// Runs [body]; whatever happens, removes what it added and puts the home
/// currency back, so the next journey starts from the same place.
Future<void> _guarded(
  JourneyDriver d,
  Future<void> Function(Made made) body,
) async {
  final made = await Made.snapshot(d);
  try {
    await body(made);
  } finally {
    final left = <String>[];
    final c = d.container;
    // Read first: a read is its own real-async step and cannot nest.
    final holdings = await made.newHoldings(d, null);
    final claims = await made.newClaims(d);
    final policies = await made.newPolicies(d);
    await d.real(() async {
      final store = c.read(holdingStoreProvider);
      for (final h in holdings) {
        left.add('${h.kind} ${h.name}');
        if (h.kind == DepositMeta.kind) {
          await c.read(depositServiceProvider).delete(h.id);
        } else if (h.kind == BondMeta.kind) {
          await c.read(bondServiceProvider).delete(h.id);
        } else {
          await store.deleteHolding(h.id);
        }
      }
      final svc = c.read(insuranceServiceProvider);
      for (final x in claims) {
        left.add('claim ${x.id}');
        await svc.deleteClaim(x.id);
      }
      for (final p in policies) {
        left.add('policy ${p.insurer}');
        await svc.deletePolicy(p.id, deleteTopUps: true);
      }
      if (c.read(homeCurrencyProvider) != made.home) {
        left.add('home currency ${c.read(homeCurrencyProvider).code}');
        await c.read(homeCurrencyProvider.notifier).set(made.home);
      }
    });
    refreshAll(d);
    if (left.isNotEmpty) {
      d.note('removed what the journey left: ${left.join(', ')}');
    }
    await d.settle();
  }
  if (made.problems.isNotEmpty) throw TestFailure(made.problems.join(' || '));
}

/// Refreshes every list and total that reads holdings and policies.
void refreshAll(JourneyDriver d) {
  final c = d.container;
  for (final p in [
    assetsProvider,
    netWorthProvider,
    vehiclesProvider,
    depositsProvider,
    depositUpcomingProvider,
    bondsProvider,
    bondUpcomingProvider,
    retirementHoldingsProvider,
    gratuityHoldingProvider,
    policiesProvider,
    policyUpcomingProvider,
    insuranceSummaryProvider,
    allClaimsProvider,
    policyClaimsProvider,
    upcomingProvider,
    wealthUpcomingProvider,
  ]) {
    c.invalidate(p);
  }
}
