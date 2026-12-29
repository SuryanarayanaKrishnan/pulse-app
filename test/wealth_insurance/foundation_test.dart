import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/backup/db_snapshot.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_value.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/holding_store.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/insurance_store.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/local/price_service.dart';
import 'package:pulse/data/local/wealth_store.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/wealth_service.dart';

final _now = DateTime.utc(2026, 12, 22, 8);

Future<(PulseDatabase, LocalPulseRepository)> _repo() async {
  final db = PulseDatabase(NativeDatabase.memory());
  final store = LocalWealthStore(db);
  final wealth = WealthService(
    store: store,
    prices: PriceService(store: store, clock: () => _now),
    fundLookup: FundLookup(null),
    clock: () => _now,
  );
  final catalog = CatalogService(
    db: db,
    bundled: () async => File('assets/catalog/cards.json').readAsStringSync(),
  );
  await catalog.loadBundled();
  final pipeline = IngestPipeline(db, clock: () => _now);
  addTearDown(pipeline.dispose);
  addTearDown(db.close);
  return (
    db,
    LocalPulseRepository(
      db: db,
      catalog: catalog,
      pipeline: pipeline,
      wealth: wealth,
      clock: () => _now,
    ),
  );
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('typed holding details', () {
    test('each kind round-trips through JSON', () {
      final car = VehicleMeta(
        make: 'Make',
        model: 'Model',
        year: 2024,
        purchasePriceMinor: 18000000,
        purchasedOn: const CalDate(2024, 6, 1),
        depreciation: DepreciationModel.indiaIdv,
        loanId: 'loan1',
      );
      final back = VehicleMeta.fromJson(car.toJson())!;
      expect(back.purchasePriceMinor, 18000000);
      expect(back.depreciation, DepreciationModel.indiaIdv);
      expect(back.loanId, 'loan1');

      final fd = DepositMeta(
        bank: 'Bank',
        principalMinor: 10000000,
        rateBps: 725,
        startOn: const CalDate(2026, 1, 1),
        maturesOn: const CalDate(2027, 1, 1),
        compounding: Compounding.atMaturity,
      );
      expect(
        DepositMeta.fromJson(fd.toJson())!.compounding,
        Compounding.atMaturity,
      );

      final bond = BondMeta(
        type: BondType.goldLinked,
        faceValueMinor: 500000,
        units: 10,
        couponRateBps: 250,
        couponsPerYear: 2,
        maturesOn: const CalDate(2032, 5, 1),
        gramsPerUnit: 1,
      );
      final b2 = BondMeta.fromJson(bond.toJson())!;
      expect(b2.type, BondType.goldLinked);
      expect(b2.units, 10);

      final ppf = RetirementMeta(
        scheme: RetirementScheme.ppf,
        balanceMinor: 25000000,
        balanceOn: const CalDate(2026, 3, 31),
        details: const {'extendedBlocks': 1},
      );
      final p2 = RetirementMeta.fromJson(ppf.toJson())!;
      expect(p2.scheme, RetirementScheme.ppf);
      expect(p2.details['extendedBlocks'], 1);
    });

    test('broken or missing details read as none, never throw', () {
      expect(VehicleMeta.fromJson(const {}), isNull);
      expect(DepositMeta.fromJson(const {'principalMinor': 'x'}), isNull);
      expect(BondMeta.fromJson(const {'units': 1}), isNull);
      final h = ManualHolding(id: 'a', kind: 'fd', name: 'FD', meta: const {});
      expect(holdingValueMinor(h, const CalDate(2026, 1, 1)), isNull);
    });
  });

  group('insurance store', () {
    test('saves, lists and soft-deletes policies with their claims', () async {
      final db = PulseDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = LocalInsuranceStore(db, clock: () => _now);
      final p = await store.savePolicy(
        InsurancePolicy(
          id: '',
          kind: PolicyKind.health,
          insurer: 'Insurer',
          policyNumber: 'AB 1234 5678',
          members: const ['Me', 'Partner'],
          premiumMinor: 120000,
          premiumFrequency: PremiumFrequency.monthly,
          renewsOn: const CalDate(2027, 3, 1),
          cashValueMinor: 999, // ignored: health cover holds no value
        ),
      );
      expect(p.id, isNotEmpty);
      expect(p.members, ['Me', 'Partner']);
      expect(p.cashValueMinor, isNull);
      expect(p.maskedNumber, '•••• 5678');
      expect(p.yearlyPremiumMinor, 1440000);

      final c = await store.saveClaim(
        InsuranceClaim(
          id: '',
          policyId: p.id,
          claimedOn: const CalDate(2026, 12, 1),
          amountClaimedMinor: 45000,
        ),
      );
      expect((await store.claims(policyId: p.id)).single.id, c.id);

      await store.deletePolicy(p.id);
      expect(await store.policies(), isEmpty);
      expect(await store.claims(), isEmpty);
    });
  });

  group('net worth', () {
    test('an INR holding shows in AED with the original amount kept', () async {
      final (db, repo) = await _repo();
      await LocalHoldingStore(db, clock: () => _now).saveHolding(
        const ManualHolding(
          id: '',
          kind: 'other',
          name: 'Flat in Kochi',
          currency: 'INR',
          valueMinor: 500000000, // ₹50,00,000
        ),
      );
      final a = (await repo.assets()).firstWhere(
        (a) => a.name == 'Flat in Kochi',
      );
      expect(a.originalCurrency, 'INR');
      expect(a.originalMinor, 500000000);
      expect(a.value, greaterThan(0));
      expect(
        a.value,
        lessThan(5000000),
        reason: 'converted, not counted as AED',
      );
    });

    test('a currency with no rate is named, not counted', () async {
      final (db, repo) = await _repo();
      await LocalHoldingStore(db, clock: () => _now).saveHolding(
        const ManualHolding(
          id: '',
          kind: 'other',
          name: 'Odd',
          currency: 'XYZ',
          valueMinor: 100,
        ),
      );
      final a = (await repo.assets()).firstWhere((a) => a.name == 'Odd');
      expect(a.value, 0);
      expect(a.note, contains('XYZ'));
      expect(a.fxApprox, isTrue);
    });

    test('a car with no details uses its typed value under Vehicles', () async {
      final (db, repo) = await _repo();
      await LocalHoldingStore(db, clock: () => _now).saveHolding(
        const ManualHolding(
          id: '',
          kind: 'vehicle',
          name: 'Car',
          valueMinor: 9000000,
        ),
      );
      final a = (await repo.assets()).firstWhere((a) => a.name == 'Car');
      expect(a.kind, AssetKind.vehicle);
      expect(a.value, 90000);
    });

    test(
      'only savings-plan policies count, at their surrender value',
      () async {
        final (db, repo) = await _repo();
        final store = LocalInsuranceStore(db, clock: () => _now);
        await store.savePolicy(
          const InsurancePolicy(
            id: '',
            kind: PolicyKind.lifeSavings,
            insurer: 'Life Co',
            cashValueMinor: 2500000,
          ),
        );
        await store.savePolicy(
          const InsurancePolicy(
            id: '',
            kind: PolicyKind.motor,
            insurer: 'Motor Co',
          ),
        );
        final policies = (await repo.assets())
            .where((a) => a.kind == AssetKind.insuranceValue)
            .toList();
        expect(policies, hasLength(1));
        expect(policies.single.value, 25000);
      },
    );
  });

  group('review fixes', () {
    test(
      'ids of the wrong type read as none, and assets() never throws',
      () async {
        expect(
          VehicleMeta.fromJson(const {
            'purchasePriceMinor': 100,
            'purchasedOn': '2025-01-01',
            'loanId': 42,
            'policyId': ['x'],
          })!.loanId,
          isNull,
        );
        expect(
          DepositMeta.fromJson(const {
            'principalMinor': 1,
            'rateBps': 1,
            'startOn': '2025-01-01',
            'maturesOn': '2026-01-01',
            'documentId': 7,
          })!.documentId,
          isNull,
        );
        final (db, repo) = await _repo();
        await LocalHoldingStore(db, clock: () => _now).saveHolding(
          const ManualHolding(
            id: '',
            kind: 'vehicle',
            name: 'Odd car',
            valueMinor: 500000,
            meta: {'purchasePriceMinor': 'oops', 'purchasedOn': 3, 'loanId': 1},
          ),
        );
        final a = (await repo.assets()).firstWhere((a) => a.name == 'Odd car');
        expect(a.value, 5000);
      },
    );

    test('saving a deleted policy, claim or holding brings it back', () async {
      final db = PulseDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final ins = LocalInsuranceStore(db, clock: () => _now);
      final p = await ins.savePolicy(
        const InsurancePolicy(
          id: '',
          kind: PolicyKind.home,
          insurer: 'Home Co',
        ),
      );
      final c = await ins.saveClaim(
        InsuranceClaim(
          id: '',
          policyId: p.id,
          claimedOn: const CalDate(2026, 1, 1),
          amountClaimedMinor: 100,
        ),
      );
      await ins.deletePolicy(p.id);
      await ins.savePolicy(p);
      await ins.saveClaim(c);
      expect((await ins.policies()).single.id, p.id);
      expect((await ins.claims()).single.id, c.id);

      final hs = LocalHoldingStore(db, clock: () => _now);
      final h = await hs.saveHolding(
        const ManualHolding(id: '', kind: 'fd', name: 'FD', valueMinor: 1),
      );
      await hs.deleteHolding(h.id);
      expect(await hs.holdings(), isEmpty);
      await hs.saveHolding(h);
      expect((await hs.holdings()).single.id, h.id);
    });

    test('short policy numbers are never shown whole', () {
      const p = InsurancePolicy(
        id: 'x',
        kind: PolicyKind.travel,
        insurer: 'T',
        policyNumber: '1234',
      );
      expect(p.maskedNumber, '•••• 4');
      expect(p.maskedNumber, isNot(contains('1234')));
    });

    test('a non-AED policy value is marked approximate', () async {
      final (db, repo) = await _repo();
      await LocalInsuranceStore(db, clock: () => _now).savePolicy(
        const InsurancePolicy(
          id: '',
          kind: PolicyKind.lifeSavings,
          insurer: 'India Life',
          currency: 'INR',
          cashValueMinor: 10000000,
        ),
      );
      final a = (await repo.assets()).firstWhere(
        (a) => a.kind == AssetKind.insuranceValue,
      );
      expect(a.originalCurrency, 'INR');
      expect(a.fxApprox, isTrue, reason: 'bundled rate in tests');
    });
  });

  test('a backup restores policies, claims and every typed holding', () async {
    final db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final ins = LocalInsuranceStore(db, clock: () => _now);
    final hs = LocalHoldingStore(db, clock: () => _now);
    final p = await ins.savePolicy(
      const InsurancePolicy(
        id: '',
        kind: PolicyKind.health,
        insurer: 'Health Co',
        members: ['A', 'B'],
        details: {'v': 1, 'annualLimitMinor': 100000000},
      ),
    );
    await ins.saveClaim(
      InsuranceClaim(
        id: '',
        policyId: p.id,
        claimedOn: const CalDate(2026, 11, 2),
        amountClaimedMinor: 5000,
        status: ClaimStatus.approved,
      ),
    );
    final metas = <String, Map<String, Object?>>{
      'vehicle': VehicleMeta(
        purchasePriceMinor: 1,
        purchasedOn: const CalDate(2024, 1, 1),
      ).toJson(),
      'fd': DepositMeta(
        principalMinor: 1,
        rateBps: 1,
        startOn: const CalDate(2025, 1, 1),
        maturesOn: const CalDate(2026, 1, 1),
      ).toJson(),
      'bond': BondMeta(
        faceValueMinor: 1,
        units: 1,
        couponRateBps: 1,
        maturesOn: const CalDate(2030, 1, 1),
      ).toJson(),
      'retirement': RetirementMeta(
        scheme: RetirementScheme.epf,
        balanceMinor: 1,
        balanceOn: const CalDate(2026, 3, 31),
      ).toJson(),
    };
    for (final e in metas.entries) {
      await hs.saveHolding(
        ManualHolding(
          id: '',
          kind: e.key,
          name: e.key,
          currency: 'INR',
          meta: e.value,
        ),
      );
    }

    final fresh = PulseDatabase(NativeDatabase.memory());
    addTearDown(fresh.close);
    await importTables(fresh, await dumpTables(db));

    final ins2 = LocalInsuranceStore(fresh);
    final p2 = (await ins2.policies()).single;
    expect(p2.members, ['A', 'B']);
    expect(p2.details['annualLimitMinor'], 100000000);
    expect((await ins2.claims()).single.status, ClaimStatus.approved);
    final held = await LocalHoldingStore(fresh).holdings();
    expect({for (final h in held) h.kind: h.meta}, metas);
    expect(held.every((h) => h.currency == 'INR'), isTrue);
  });
}
