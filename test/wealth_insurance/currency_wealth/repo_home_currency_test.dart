import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/holding_store.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/local/price_service.dart';
import 'package:pulse/data/local/wealth_store.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/wealth_models.dart';
import 'package:pulse/data/wealth_service.dart';

/// Wealth and net worth in the home currency (#582), at the repository: the
/// sum of the parts in rupees, gold per gram in rupees, snapshots saved with
/// their currency and shown converted, and an exact way back to AED.
final _now = DateTime.utc(2026, 12, 22, 8);

/// Rupees per dirham in the bundled price book (AED 0.0425 per rupee).
final _aedToInr = bundledPriceBook().fxTo('AED', 'INR')!;

class _Rig {
  _Rig(this.db, this.repo, this.wealth, this.holdings);
  final PulseDatabase db;
  final LocalPulseRepository repo;
  final WealthService wealth;
  final HoldingStore holdings;
  var home = 'AED';
}

Future<_Rig> _open() async {
  final db = PulseDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  final store = LocalWealthStore(db);
  final wealth = WealthService(
    store: store,
    prices: PriceService(store: store, clock: () => _now),
    fundLookup: FundLookup(null),
    clock: () => _now,
  );
  final cat = catalog(db);
  await cat.loadBundled();
  final pipeline = IngestPipeline(db, clock: () => _now);
  addTearDown(pipeline.dispose);
  late final _Rig rig;
  final repo = LocalPulseRepository(
    db: db,
    catalog: cat,
    pipeline: pipeline,
    wealth: wealth,
    clock: () => _now,
    homeCurrencyNow: () => rig.home,
  );
  rig = _Rig(db, repo, wealth, LocalHoldingStore(db));
  return rig;
}

CatalogService catalog(PulseDatabase db) => CatalogService(
  db: db,
  bundled: () async => File('assets/catalog/cards.json').readAsStringSync(),
);

Future<void> _seed(_Rig r) async {
  // An AED car with a typed value and an INR deposit with a typed value.
  await r.holdings.saveHolding(
    const ManualHolding(
      id: 'car',
      kind: VehicleMeta.kind,
      name: 'Family car',
      currency: 'AED',
      valueMinor: 6000000,
    ),
  );
  await r.holdings.saveHolding(
    const ManualHolding(
      id: 'fd',
      kind: DepositMeta.kind,
      name: 'Example India Bank',
      currency: 'INR',
      valueMinor: 50000000,
    ),
  );
  await r.repo.addAsset(
    name: 'Personal loan',
    kind: AssetKind.liability,
    value: 10000,
  );
  await r.wealth.saveJewellery(
    JewelleryItem(
      id: 'ring',
      name: 'Ring',
      weightGrams: 10,
      karat: 24,
      purchasePriceMinor: 400000,
      createdAt: _now,
    ),
  );
}

int _minor(double v) => (v * 100).round();

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('an AED car and an INR deposit sum to the right rupee total', () async {
    final r = await _open();
    await _seed(r);
    // Home AED: the car as typed, the deposit converted, the loan as typed.
    final aed = {for (final a in await r.repo.assets()) a.id: a};
    expect(aed['car']!.value, 60000);
    expect(aed['car']!.originalMinor, isNull);
    expect(aed['fd']!.originalMinor, 50000000);
    expect(aed['fd']!.value, closeTo(500000 * 0.0425, 0.01));
    final aedTotal = (await r.repo.netWorth()).total;

    r.home = 'INR';
    final inr = {for (final a in await r.repo.assets()) a.id: a};
    // The deposit is held in rupees: shown as it is, nothing converted.
    expect(inr['fd']!.value, 500000);
    expect(inr['fd']!.originalCurrency, 'INR');
    expect(inr['fd']!.fxApprox, isFalse);
    // The car keeps its dirhams as the original amount.
    expect(inr['car']!.originalCurrency, 'AED');
    expect(inr['car']!.originalMinor, 6000000);
    expect(_minor(inr['car']!.value), (6000000 * _aedToInr).round());
    // Gold per gram in rupees: 10 g of 24K at 470 AED/g, converted.
    expect(
      _minor(inr['jewel:ring']!.value),
      closeTo(470 * 10 * 100 * _aedToInr, 1),
    );
    final nw = await r.repo.netWorth();
    expect(nw.currency, 'INR');
    var own = 0, owe = 0;
    for (final a in inr.values) {
      a.isLiability ? owe += _minor(a.value) : own += _minor(a.value);
    }
    expect(_minor(nw.total), own - owe);
    expect(
      _minor(nw.total),
      (6000000 * _aedToInr).round() +
          50000000 +
          _minor(inr['jewel:ring']!.value) -
          (1000000 * _aedToInr).round(),
    );
    // The live gold row is priced per gram in rupees.
    expect(nw.prices.first.value, startsWith('₹'));
    expect(nw.prices.map((p) => p.name), contains('AED / INR'));

    // Back to AED: every number exactly as before.
    r.home = 'AED';
    final back = {for (final a in await r.repo.assets()) a.id: a};
    for (final id in aed.keys) {
      expect(back[id]!.value, aed[id]!.value, reason: id);
      expect(back[id]!.originalMinor, aed[id]!.originalMinor, reason: id);
    }
    final again = await r.repo.netWorth();
    expect(again.total, aedTotal);
    expect(again.currency, 'AED');
    expect(again.pastConverted, isFalse);
  });

  test(
    'snapshots keep their currency and show converted at today\'s rate',
    () async {
      final r = await _open();
      await _seed(r);
      // A month-end saved while home was AED.
      await r.db
          .into(r.db.netWorthSnapshots)
          .insert(
            NetWorthSnapshotsCompanion.insert(
              id: 'nov',
              snapshotDate: '2026-11-30',
              assetsMinor: 9000000,
              liabilitiesMinor: 1000000,
              netWorthMinor: 8000000,
            ),
          );
      final aedHistory = await r.repo.netWorthHistory();
      final novAed = aedHistory.firstWhere(
        (p) => p.date == const CalDate(2026, 11, 30),
      );
      expect(novAed.netMinor, 8000000);
      expect(novAed.converted, isFalse);

      r.home = 'INR';
      final nw = await r.repo.netWorth();
      expect(nw.pastConverted, isTrue);
      // November's point in the month-end series, in rupees.
      expect(
        _minor(nw.series[nw.series.length - 2]),
        (8000000 * _aedToInr).round(),
      );
      final history = await r.repo.netWorthHistory();
      final nov = history.firstWhere(
        (p) => p.date == const CalDate(2026, 11, 30),
      );
      expect(nov.converted, isTrue);
      expect(nov.assetsMinor, (9000000 * _aedToInr).round());
      expect(nov.liabilitiesMinor, (1000000 * _aedToInr).round());
      // Today's snapshot is saved in rupees and is not "converted".
      final today = history.last;
      expect(today.date, toDubaiDate(_now));
      expect(today.converted, isFalse);
      final row = await (r.db.select(
        r.db.netWorthSnapshots,
      )..where((s) => s.snapshotDate.equals(today.date.toIso()))).getSingle();
      expect(row.currency, 'INR');
      // The stored November row is untouched.
      final novRow = await (r.db.select(
        r.db.netWorthSnapshots,
      )..where((s) => s.id.equals('nov'))).getSingle();
      expect(novRow.currency, 'AED');
      expect(novRow.netWorthMinor, 8000000);

      // Back to AED: November is exact again, today is saved in AED.
      r.home = 'AED';
      final back = await r.repo.netWorthHistory();
      expect(
        back.firstWhere((p) => p.date == const CalDate(2026, 11, 30)),
        novAed,
      );
      expect(back.last.converted, isFalse);
      final todayRow = await (r.db.select(
        r.db.netWorthSnapshots,
      )..where((s) => s.snapshotDate.equals(today.date.toIso()))).getSingle();
      expect(todayRow.currency, 'AED');
      expect(todayRow.netWorthMinor, _minor((await r.repo.netWorth()).total));
    },
  );

  test(
    'jewellery and funds value in the home currency; history stays AED',
    () async {
      final r = await _open();
      await _seed(r);
      await r.wealth.saveFund(
        FundHolding(
          id: 'f',
          kind: 'manual',
          name: 'Example India fund',
          currency: 'INR',
          units: 100,
          nav: 50,
          avgCostNav: 40,
          createdAt: _now,
        ),
      );
      final aedRing = (await r.wealth.jewelleryViews()).single.value;
      expect(aedRing.valueMinor, 470000);
      expect(aedRing.purchasePriceMinor, 400000);

      final ring = (await r.wealth.jewelleryViews(home: 'INR')).single.value;
      expect(ring.pricePerGram, closeTo(470 * _aedToInr, 1e-6));
      expect(ring.purchasePriceMinor, (400000 * _aedToInr).round());
      expect(ring.gainPct, closeTo(aedRing.gainPct!, 0.01));

      final fund = (await r.wealth.fundViews(home: 'INR')).single.value;
      // An INR fund in an INR home: exact rupees, no conversion.
      expect(fund.valueAedMinor, 500000);
      expect(fund.costAedMinor, 400000);
      expect(fund.fxRate, 1.0);

      // Saved valuations (the jewellery chart's history) stay in AED.
      final hist = await r.wealth.jewelleryHistory('ring');
      expect(hist.last.valueMinor, 470000);

      // The Live values rows, AED home: exactly as before.
      final aedRows = priceInputs(bundledPriceBook());
      expect(aedRows.first.value, 'AED 470.00 / g');
      expect(aedRows.map((p) => p.name), contains('INR / AED'));
      final inrRows = priceInputs(bundledPriceBook(), home: 'INR');
      expect(inrRows.first.value, startsWith('₹'));
      expect(inrRows.first.value, endsWith('/ g'));
    },
  );

  test(
    'a manual liability in rupees converts too, never read as dirhams',
    () async {
      final r = await _open();
      await r.db
          .into(r.db.liabilities)
          .insert(
            LiabilitiesCompanion.insert(
              id: 'l1',
              kind: 'other',
              name: 'Example India loan',
              outstandingMinor: 1000000,
              currency: const Value('INR'),
            ),
          );
      r.home = 'INR';
      final a = (await r.repo.assets()).singleWhere((a) => a.id == 'l1');
      expect(a.value, 10000);
      expect(a.originalCurrency, 'INR');
      expect(a.fxApprox, isFalse);
    },
  );
}
