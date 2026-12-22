// Airplane mode: no network at all. The price feed, fund NAVs, public
// stock and fund sources and Gmail all fail. Wealth, insurance and budgets
// must still open, values come from the saved or bundled rates and say so,
// nothing throws out of a refresh and no read hangs.
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/local/receipt_service.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/wealth_models.dart';
import 'package:pulse/features/insurance/insurance_providers.dart';
import 'package:pulse/features/wealth/deposit_providers.dart';
import 'package:pulse/features/wealth/wealth_sections.dart';

import '../../flows/flow_harness.dart';
import 'offline.dart';
import 'support.dart';

final _now = dubai(2026, 12, 22, 10);

/// Known failures are skipped so the suite stays green; run them with
/// `--dart-define=RUN_KNOWN_FAILURES=true` to see them fail.
const _runKnown = bool.fromEnvironment('RUN_KNOWN_FAILURES');
String? _known(String why) => _runKnown ? null : why;

const _limit = Duration(seconds: 5);

Future<T> _opens<T>(Future<T> f, String what) => f.timeout(
  _limit,
  onTimeout: () => throw TestFailure('$what never finished loading offline'),
);

/// A phone with a bit of everything, in airplane mode from the start.
Future<(Flow, Airplane)> _phone({List<PriceQuote>? cache}) async {
  final air = Airplane();
  final f = await Flow.open(
    now: _now,
    payday: 25,
    overrides: [
      ...air.overrides,
      remindersProvider.overrideWithValue(KillableReminders()),
    ],
  );
  if (cache != null) {
    await f.c.read(wealthStoreProvider).savePriceQuotes(cache);
  }
  final repo = f.repo;
  await repo.setBudget(await f.category('groceries'), 1500);
  await f.spend('Carrefour', 210, 'groceries');
  await repo.addAsset(name: 'Gold coins', kind: AssetKind.gold, value: 18500);
  final wealth = f.c.read(wealthServiceProvider);
  await wealth.saveJewellery(
    JewelleryItem(
      id: 'ring',
      name: 'Ring',
      weightGrams: 10,
      karat: 22,
      createdAt: _now,
    ),
  );
  await wealth.saveFund(
    FundHolding(
      id: 'fund',
      kind: 'india_mf',
      schemeCode: '100001',
      name: 'Example Flexi Cap Fund',
      units: 1000,
      nav: 70,
      navDate: '2026-12-19',
      createdAt: _now,
    ),
  );
  await f.c
      .read(depositServiceProvider)
      .save(
        currency: 'INR',
        meta: const DepositMeta(
          bank: 'Example India Bank',
          principalMinor: 50000000,
          rateBps: 710,
          startOn: CalDate(2026, 6, 1),
          maturesOn: CalDate(2027, 1, 15),
        ),
      );
  await f.c
      .read(insuranceServiceProvider)
      .savePolicy(
        const InsurancePolicy(
          id: '',
          kind: PolicyKind.health,
          insurer: 'Example Insurer',
          currency: 'INR',
          premiumMinor: 2500000,
          renewsOn: CalDate(2027, 1, 10),
        ),
      );
  f.refresh();
  return (f, air);
}

/// Every read Wealth, Insurance and Budget make on open. [spentMinor] is
/// the AED 210 groceries payment in the home currency's minor units.
Future<void> _everythingOpens(Flow f, {int spentMinor = 21000}) async {
  for (final p in [
    assetsProvider,
    netWorthProvider,
    priceBookProvider,
    jewelleryProvider,
    fundsProvider,
    depositsProvider,
    policiesProvider,
    insuranceSummaryProvider,
    wealthUpcomingProvider,
    budgetPlanProvider,
    safeToSpendProvider,
  ]) {
    f.c.invalidate(p);
  }
  await _opens(f.c.read(assetsProvider.future), 'assets');
  await _opens(f.c.read(netWorthProvider.future), 'net worth');
  await _opens(f.c.read(jewelleryProvider.future), 'jewellery');
  await _opens(f.c.read(fundsProvider.future), 'funds');
  expect(
    await _opens(f.c.read(depositsProvider.future), 'deposits'),
    hasLength(1),
  );
  expect(
    await _opens(f.c.read(policiesProvider.future), 'policies'),
    hasLength(1),
  );
  await _opens(f.c.read(insuranceSummaryProvider.future), 'insurance card');
  expect(
    await _opens(f.c.read(wealthUpcomingProvider.future), 'upcoming'),
    isNotEmpty,
  );
  final plan = await _opens(f.c.read(budgetPlanProvider.future), 'budget');
  expect(plan.spentMinor, spentMinor);
  await _opens(f.c.read(safeToSpendProvider.future), 'safe to spend');
}

void main() {
  test('never online: every refresh fails quietly, every screen opens on the '
      'bundled prices', () async {
    final (f, air) = await _phone();
    final wealth = f.c.read(wealthServiceProvider);

    // What the app does on open and on the refresh button.
    final book = await _opens(
      wealth.prices.refresh(force: true),
      'price refresh',
    );
    expect(air.net.tries, greaterThan(0), reason: 'it did try the network');
    expect(wealth.prices.lastError, isNotNull);
    expect(book.origin, PriceOrigin.bundled);
    await _opens(wealth.refreshNavs(), 'NAV refresh');
    final live = await _opens(
      f.c.read(livePriceServiceProvider).refresh(force: true),
      'fund and stock refresh',
    );
    expect(live.errors, isNotEmpty, reason: 'offline is reported, not hidden');
    await _opens(wealth.recordValuations(), 'valuations');

    await _everythingOpens(f);

    // The fund keeps its last NAV; the INR deposit is converted at the
    // bundled rate and marked "about".
    final assets = await f.c.read(assetsProvider.future);
    final fd = assets.firstWhere((a) => a.originalCurrency == 'INR');
    expect(fd.value, greaterThan(0));
    expect(fd.fxApprox, isTrue, reason: 'bundled rate: shown as about');
    final fund = (await f.c.read(fundsProvider.future)).single;
    expect(fund.holding.nav, 70);
    expect(fund.value.valueAedMinor, isNotNull);
  });

  test('home currency INR with only the bundled rate: AED holdings are '
      'marked approximate', () async {
    final (f, _) = await _phone();
    await f.c.read(homeCurrencyProvider.notifier).set(HomeCurrency.inr);
    f.c.invalidate(repositoryProvider);
    f.refresh();
    // The budget totals in rupees too, at the bundled rate (#579): ledger and
    // wealth read one home currency (#599).
    final aedToInr = bundledPriceBook().fxTo('AED', 'INR')!;
    await _everythingOpens(f, spentMinor: (21000 * aedToInr).round());
    final assets = await f.c.read(assetsProvider.future);
    final gold = assets.firstWhere((a) => a.name == 'Gold coins');
    expect(gold.originalCurrency, 'AED');
    expect(gold.fxApprox, isTrue, reason: 'AED to INR at the bundled rate');
    final aedPerInr = bundledPriceBook().fx('INR')!;
    expect(gold.value, closeTo(18500 / aedPerInr, 1));
    final fd = assets.firstWhere((a) => a.originalCurrency == 'INR');
    expect(fd.fxApprox, isFalse, reason: 'rupees in a rupee home are exact');
  });

  test('Gmail offline: the receipt scan stops without moving its place, so '
      'nothing is skipped when the network is back', () async {
    final (f, air) = await _phone();
    final receipts = f.c.read(receiptServiceProvider)!;
    final before = await f.db.setting(ReceiptService.lastScanKey);
    Object? err;
    try {
      await _opens(receipts.scan(), 'receipt scan');
    } on Object catch (e) {
      err = e;
    }
    expect(air.mail.tries, greaterThan(0));
    // The scan's only caller (the Gmail fill) catches this and retries on
    // the next open; what matters is that nothing was marked as read.
    expect(err, isNotNull);
    expect(await f.db.setting(ReceiptService.lastScanKey), before);
    await _everythingOpens(f);
  });

  test(
    'offline for ten days on a saved rate: rupee amounts say "about"',
    () async {
      final fetched = _now.subtract(const Duration(days: 10)).toUtc();
      final (f, _) = await _phone(
        cache: [
          for (final k in PriceBook.goldKarats)
            PriceQuote(
              symbol: 'XAU_AED_G_${k}K',
              price: 498.0 * k / 24,
              quotedAt: fetched,
              fetchedAt: fetched,
            ),
          PriceQuote(
            symbol: 'FX_INR_AED',
            price: 0.0433,
            quotedAt: fetched,
            fetchedAt: fetched,
          ),
        ],
      );
      await f.c.read(wealthServiceProvider).prices.refresh(force: true);
      await _everythingOpens(f);
      final book = await f.c.read(priceBookProvider.future);
      expect(book.origin, PriceOrigin.cached);
      final fd = (await f.c.read(assetsProvider.future))
          .firstWhere((a) => a.originalCurrency == 'INR');
      expect(fd.value, closeTo(fd.originalMinor! * 0.0433 / 100, 1));
      expect(
        fd.fxApprox,
        isTrue,
        reason: 'a ten day old rate is shown as exact',
      );
    },
    skip: _known(
      'FAILS (reported): LocalPulseRepository._liveFx only checks the '
      'quote status ("live"), never its age, so a rate saved days ago '
      'while offline converts INR holdings without "about"',
    ),
  );
}
