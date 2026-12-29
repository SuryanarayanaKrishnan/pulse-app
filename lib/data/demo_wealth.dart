import '../core/engine/dates.dart';
import '../core/engine/holdings/gratuity.dart';
import '../core/engine/holdings/holding_value.dart';
import '../core/engine/investing.dart';
import 'health_cover.dart';
import 'insurance_models.dart';
import 'local/holding_store.dart';
import 'local/insurance_store.dart';
import 'local/investing_store.dart';
import '../core/engine/prices.dart';
import 'local/wealth_store.dart';
import 'wealth_models.dart';

/// Demo jewellery, documents and funds with a stored value history (for the
/// screenshots, the web demo and widget tests). Photos are `demo:n`
/// placeholders drawn by the app; nothing is read from disk.
MemoryWealthStore demoWealthStore({DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = CalDate(n.year, n.month, n.day);
  CalDate ahead(int days) => today.addDays(days);

  final necklace = JewelleryItem(
    id: 'jw1',
    name: 'Bridal necklace set',
    weightGrams: 64.2,
    karat: 22,
    purchasePriceMinor: 2410000,
    purchaseDate: const CalDate(2023, 5, 14),
    makingChargesMinor: 168000,
    notes: 'Dubai Gold Souk. Receipt in Documents.',
    photoPaths: const ['demo:0', 'demo:1', 'demo:2'],
    createdAt: n,
  );
  final bangles = JewelleryItem(
    id: 'jw2',
    name: 'Everyday bangles (4)',
    weightGrams: 38.5,
    karat: 21,
    purchasePriceMinor: 1425000,
    purchaseDate: const CalDate(2024, 2, 3),
    makingChargesMinor: 82000,
    photoPaths: const ['demo:3'],
    createdAt: n,
  );
  final bands = JewelleryItem(
    id: 'jw3',
    name: 'Wedding bands',
    weightGrams: 9.4,
    karat: 18,
    purchasePriceMinor: 405000,
    purchaseDate: const CalDate(2021, 11, 20),
    photoPaths: const ['demo:4'],
    createdAt: n,
  );

  // Eleven month-ends of stored valuations, drifting up with the gold price.
  const drift = [
    0.86,
    0.88,
    0.87,
    0.91,
    0.93,
    0.92,
    0.95,
    0.97,
    0.96,
    0.99,
    1.0,
  ];
  List<ValuationPoint> series(JewelleryItem i, int nowMinor) => [
    for (var k = 0; k < drift.length; k++)
      ValuationPoint(
        today.addDays(-(drift.length - 1 - k) * 30),
        (nowMinor * drift[k]).round(),
        null,
      ),
  ];
  const price = 470.0; // matches the bundled fallback
  int melt(JewelleryItem i) => (i.weightGrams * i.purity * price * 100).round();

  // A recent "fetch", so the demo reads as live prices.
  final fetched = n.toUtc().subtract(const Duration(minutes: 12));
  PriceQuote q(String symbol, double p) => PriceQuote(
    symbol: symbol,
    price: p,
    source: 'Demo price feed',
    quotedAt: fetched,
    fetchedAt: fetched,
  );

  return MemoryWealthStore(
    quotes: [
      for (final k in PriceBook.goldKarats)
        q('XAU_AED_G_${k}K', double.parse((price * k / 24).toStringAsFixed(2))),
      q('FX_USD_AED', 3.6725),
      q('FX_INR_AED', 0.0425),
    ],
    jewellery: [necklace, bangles, bands],
    history: {
      'jewellery:jw1': series(necklace, melt(necklace)),
      'jewellery:jw2': series(bangles, melt(bangles)),
      'jewellery:jw3': series(bands, melt(bands)),
    },
    documents: [
      WealthDocument(
        id: 'd1',
        title: 'Emirates ID',
        category: DocCategory.emiratesId,
        filePaths: const ['demo:0', 'demo:1'],
        dueOn: ahead(24),
        dueKind: 'expiry',
        remindDaysBefore: 30,
        createdAt: n,
      ),
      WealthDocument(
        id: 'd2',
        title: 'Home insurance policy',
        category: DocCategory.insurance,
        notes: 'Policy 88-4412. Renew with the agent.',
        filePaths: const ['demo:2'],
        dueOn: ahead(46),
        dueKind: 'renewal',
        remindDaysBefore: 14,
        createdAt: n,
      ),
      WealthDocument(
        id: 'd3',
        title: 'Passport',
        category: DocCategory.passport,
        filePaths: const ['demo:3'],
        dueOn: ahead(214),
        dueKind: 'expiry',
        remindDaysBefore: 90,
        createdAt: n,
      ),
      WealthDocument(
        id: 'd4',
        title: 'ADCB fixed deposit certificate',
        category: DocCategory.fdCertificate,
        filePaths: const ['demo:4'],
        dueOn: ahead(110),
        dueKind: 'maturity',
        remindDaysBefore: 7,
        createdAt: n,
      ),
      WealthDocument(
        id: 'd5',
        title: 'Marina 1BR title deed',
        category: DocCategory.titleDeed,
        filePaths: const ['demo:5'],
        createdAt: n,
      ),
    ],
    funds: [
      FundHolding(
        id: 'f1',
        kind: 'india_mf',
        schemeCode: '122639',
        name: 'Parag Parikh Flexi Cap Fund - Direct Growth',
        currency: 'INR',
        units: 2412.318,
        avgCostNav: 58.2,
        nav: 79.84,
        navDate: today.addDays(-1).toIso(),
        navSource: 'market',
        navFetchedAt: n.subtract(const Duration(hours: 5)),
        sipAmountMinor: 1500000,
        sipDay: 7,
        createdAt: n,
      ),
      FundHolding(
        id: 'f2',
        kind: 'india_mf',
        schemeCode: '120503',
        name: 'UTI Nifty 50 Index Fund - Direct Growth',
        currency: 'INR',
        units: 810.552,
        avgCostNav: 132.4,
        nav: 168.27,
        navDate: today.addDays(-1).toIso(),
        navSource: 'market',
        navFetchedAt: n.subtract(const Duration(hours: 5)),
        createdAt: n,
      ),
      FundHolding(
        id: 'f3',
        kind: 'manual',
        name: 'Emirates NBD Money Market Fund',
        currency: 'AED',
        units: 12500,
        avgCostNav: 1.082,
        nav: 1.1146,
        navDate: today.addDays(-3).toIso(),
        navSource: 'manual',
        sipAmountMinor: 100000,
        sipDay: 28,
        createdAt: n,
      ),
    ],
  );
}

/// Demo stock holdings and a monthly rule with buys waiting to be confirmed,
/// so the web demo and screenshots show the Investing sections.
MemoryInvestingStore demoInvestingStore({DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = CalDate(n.year, n.month, n.day);
  final rule = InvestRule(
    id: 'ir1',
    symbol: 'VOO',
    name: 'Vanguard S&P 500 ETF',
    amountMinor: 20000,
    day: 5,
    startDate: today.addDays(-200),
  );
  return MemoryInvestingStore(
    holdings: [
      StockHolding(
        id: 'sh1',
        symbol: 'VOO',
        name: 'Vanguard S&P 500 ETF',
        quantity: 6.4,
        avgCost: 468.2,
        lastPrice: 512.3,
        priceAt: n.subtract(const Duration(hours: 3)),
        priceSource: 'demo',
        source: 'screenshot',
        createdAt: n,
      ),
      StockHolding(
        id: 'sh2',
        symbol: 'AAPL',
        name: 'Apple',
        quantity: 10,
        avgCost: 150,
        lastPrice: 225.1,
        priceAt: n.subtract(const Duration(hours: 3)),
        priceSource: 'demo',
        approximate: true,
        source: 'typed',
        note: 'quantity approximate',
        createdAt: n,
      ),
    ],
    rules: [rule],
  );
}

// ---- Cars, deposits, bonds, retirement and insurance (#556) -----------------

/// Ids of the demo's cars, deposits, bonds, retirement holdings, policies and
/// claim, so tests and screens can find them.
abstract final class DemoWealthIds {
  static const car = 'demo-car';
  static const fd = 'demo-fd';
  static const bond = 'demo-bond';
  static const ppf = 'demo-ppf';
  static const gratuity = 'demo-gratuity';
  static const health = 'demo-policy-health';
  static const motor = 'demo-policy-motor';
  static const claim = 'demo-claim';
}

/// One of each new kind of holding, dated around [today] so the demo always
/// reads as current: a car losing value, an FD and a bond with dates ahead,
/// a PPF account in rupees and an end of service estimate. Each carries the
/// value the engine works out for [today], the same way a real save does.
List<ManualHolding> demoHoldings(CalDate today) {
  ManualHolding valued(ManualHolding h) =>
      h.copyWith(valueMinor: holdingValueMinor(h, today) ?? h.valueMinor);

  final carBought = today.addDays(-790);
  final fdStart = today.addDays(-120);
  final ppfOpened = today.addDays(-6 * 365 - 40);
  final joined = today.addDays(-3 * 365 - 75);
  final gratuityDraft = RetirementMeta(
    scheme: RetirementScheme.gratuity,
    openedOn: joined,
    balanceMinor: 0,
    balanceOn: today,
    details: {
      GratuityKeys.joinedOn: joined.toIso(),
      GratuityKeys.basicMonthlyMinor: 1200000,
    },
  );
  return [
    valued(
      ManualHolding(
        id: DemoWealthIds.car,
        kind: VehicleMeta.kind,
        name: 'Toyota Camry',
        valueMinor: 9800000,
        meta: VehicleMeta(
          make: 'Toyota',
          model: 'Camry',
          year: carBought.year,
          purchasePriceMinor: 9800000,
          purchasedOn: carBought,
          policyId: DemoWealthIds.motor,
        ).toJson(),
      ),
    ),
    valued(
      ManualHolding(
        id: DemoWealthIds.fd,
        kind: DepositMeta.kind,
        name: 'Emirates NBD fixed deposit',
        valueMinor: 5000000,
        meta: DepositMeta(
          bank: 'Emirates NBD',
          principalMinor: 5000000,
          rateBps: 425,
          startOn: fdStart,
          maturesOn: fdStart.addDays(365),
        ).toJson(),
      ),
    ),
    valued(
      ManualHolding(
        id: DemoWealthIds.bond,
        kind: BondMeta.kind,
        name: 'Gulf Infrastructure bond',
        valueMinor: 4900000,
        meta: BondMeta(
          issuer: 'Gulf Infrastructure Co',
          faceValueMinor: 100000,
          units: 50,
          couponRateBps: 550,
          couponsPerYear: 2,
          issuedOn: today.addDays(-400),
          maturesOn: today.addDays(1460),
          purchasePriceMinor: 98000,
          purchasedOn: today.addDays(-300),
        ).toJson(),
      ),
    ),
    valued(
      ManualHolding(
        id: DemoWealthIds.ppf,
        kind: RetirementMeta.kind,
        name: 'PPF account',
        currency: 'INR',
        valueMinor: 42000000,
        meta: RetirementMeta(
          scheme: RetirementScheme.ppf,
          provider: 'State Bank of India',
          openedOn: ppfOpened,
          balanceMinor: 42000000,
          balanceOn: today.addDays(-30),
          yearlyContributionMinor: 15000000,
          rateBps: 710,
          rateOn: today.addDays(-30),
          maturesOn: ppfOpened.addDays(15 * 365 + 4),
        ).toJson(),
      ),
    ),
    ManualHolding(
      id: DemoWealthIds.gratuity,
      kind: RetirementMeta.kind,
      name: 'End of service gratuity',
      valueMinor: gratuityValueMinor(gratuityDraft, today) ?? 0,
      meta: RetirementMeta(
        scheme: RetirementScheme.gratuity,
        openedOn: joined,
        balanceMinor: gratuityValueMinor(gratuityDraft, today) ?? 0,
        balanceOn: today,
        details: gratuityDraft.details,
      ).toJson(),
    ),
  ];
}

/// A health policy with an annual limit and a 20% co-pay, and a motor policy
/// on the demo car that renews in a few weeks (so Upcoming has it).
List<InsurancePolicy> demoPolicies(CalDate today) {
  final healthStart = today.addDays(-150);
  final motorStart = today.addDays(-327);
  return [
    InsurancePolicy(
      id: DemoWealthIds.health,
      kind: PolicyKind.health,
      insurer: 'Daman',
      planName: 'Enhanced',
      members: const ['Me'],
      premiumMinor: 680000,
      startOn: healthStart,
      renewsOn: healthStart.addDays(365),
      details: const HealthCover(
        tier: 'Enhanced',
        network: 'GN',
        annualLimitMinor: 50000000,
        copayPercent: 20,
        coverFor: HealthCoverFor.individual,
      ).writeTo(const {}),
    ),
    InsurancePolicy(
      id: DemoWealthIds.motor,
      kind: PolicyKind.motor,
      insurer: 'Sukoon',
      planName: 'Comprehensive',
      premiumMinor: 235000,
      startOn: motorStart,
      renewsOn: motorStart.addDays(365),
      // The car links to this policy (its policyId).
      details: const {'insuredValueMinor': 7200000},
    ),
  ];
}

/// One claim on the demo health policy: approved, waiting to be paid back.
List<InsuranceClaim> demoClaims(CalDate today) => [
  InsuranceClaim(
    id: DemoWealthIds.claim,
    policyId: DemoWealthIds.health,
    member: 'Me',
    claimedOn: today.addDays(-21),
    amountClaimedMinor: 145000,
    amountApprovedMinor: 116000,
    status: ClaimStatus.approved,
    notes: 'Clinic visit and tests',
  ),
];

/// Writes the demo's cars, deposits, bonds, retirement holdings, policies
/// and claim into [holdings] and [insurance]. Saving again keeps one of each
/// (fixed ids). Nothing is scheduled: the demo never sets reminders.
Future<void> seedDemoHoldings({
  required HoldingStore holdings,
  required InsuranceStore insurance,
  required CalDate today,
}) async {
  for (final h in demoHoldings(today)) {
    await holdings.saveHolding(h);
  }
  for (final p in demoPolicies(today)) {
    await insurance.savePolicy(p);
  }
  for (final c in demoClaims(today)) {
    await insurance.saveClaim(c);
  }
}

/// The demo holdings in memory, for the preview build and web demo that have
/// no database (see `holdingStoreProvider`). Memory stores save at once, so
/// the store is full when this returns.
MemoryHoldingStore demoHoldingStore(CalDate today) {
  final store = MemoryHoldingStore();
  for (final h in demoHoldings(today)) {
    store.saveHolding(h);
  }
  return store;
}

/// The demo policies and claim in memory, for the preview build and web demo.
MemoryInsuranceStore demoInsuranceStore(CalDate today) {
  final store = MemoryInsuranceStore();
  for (final p in demoPolicies(today)) {
    store.savePolicy(p);
  }
  for (final c in demoClaims(today)) {
    store.saveClaim(c);
  }
  return store;
}
