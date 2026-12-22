// More kills around deletes, imports and the premiums fund (#600-#605, #608),
// on the real on-device stores over a real database, the same way as
// killed_mid_save_test.dart: a store or the OS reminders throw at a chosen
// point and nothing after it runs; a restart is a new provider graph over
// the same database with the OS reminders kept, then what every app open
// does.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/health_cover.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/insurance_service.dart';
import 'package:pulse/data/local/cas_import_service.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/holding_store.dart';
import 'package:pulse/data/local/insurance_store.dart';
import 'package:pulse/data/local/reminder_ledger.dart';
import 'package:pulse/data/local/reminders.dart' show Reminders;
import 'package:pulse/data/local/wealth_store.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/premium_service.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/wealth_models.dart';
import 'package:pulse/features/insurance/insurance_providers.dart';
import 'package:pulse/features/insurance/premium_providers.dart';
import 'package:pulse/features/wealth/bond_providers.dart';
import 'package:pulse/features/wealth/deposit_providers.dart';
import 'package:pulse/features/wealth/holding_reminders.dart';

import '../../flows/flow_harness.dart' show dubai;
import 'killing_stores.dart';
import 'support.dart';

final _now = dubai(2026, 12, 22, 10);

/// A fund store that dies right after fund save number [afterSave].
class _KillingWealthStore extends LocalWealthStore {
  _KillingWealthStore(super.db);
  int? afterSave;
  int saves = 0;

  @override
  Future<FundHolding> saveFund(FundHolding fund) async {
    final r = await super.saveFund(fund);
    saves++;
    if (afterSave == saves) throw const Killed('after saveFund');
    return r;
  }
}

class _Phone {
  _Phone(this.db);
  final PulseDatabase db;
  final os = KillableReminders();
  final holdKill = Killer();
  final insKill = Killer();
  late final wealthStore = _KillingWealthStore(db);
  late ProviderContainer c;

  static Future<_Phone> open() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await CatalogService(
      db: db,
      bundled: () async => File('assets/catalog/cards.json').readAsStringSync(),
    ).loadBundled();
    final p = _Phone(db);
    p.c = p._graph(p.os);
    return p;
  }

  ProviderContainer _graph(Reminders reminders) {
    final c = ProviderContainer(
      overrides: [
        databaseHolderProvider.overrideWith(() => DatabaseHolder(db)),
        analyticsProvider.overrideWithValue(NoopAnalytics()),
        remindersProvider.overrideWithValue(reminders),
        wealthStoreProvider.overrideWithValue(wealthStore),
        holdingStoreProvider.overrideWith(
          (ref) => KillingHoldingStore(LocalHoldingStore(db), holdKill),
        ),
        insuranceStoreProvider.overrideWith(
          (ref) => KillingInsuranceStore(LocalInsuranceStore(db), insKill),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  /// The app's own start step for these kinds (app.dart _refreshWealth).
  static Future<void> appStart(ProviderContainer c) =>
      rescheduleHoldingRemindersWith(c.read);

  Future<void> restart() async {
    holdKill.reset();
    insKill.reset();
    wealthStore.afterSave = null;
    os.failAfter = null;
    c.dispose();
    c = _graph(os);
    await appStart(c);
  }

  Future<Map<int, String>> cleanReminders() async {
    final fresh = KillableReminders();
    final c2 = _graph(fresh);
    await appStart(c2);
    c2.dispose();
    return fresh.scheduled;
  }

  Future<void> killed(Future<Object?> Function() run) async {
    Object? err;
    try {
      await run();
    } on Killed catch (e) {
      err = e;
    } on StateError catch (e) {
      err = e;
    }
    expect(err, isNotNull, reason: 'the kill point was never reached');
  }

  Future<Map<String, LedgerMark>> marks(String group) =>
      DbReminderLedger(db).entries(group);
}

const _fdMeta = DepositMeta(
  bank: 'Example Bank',
  principalMinor: 10000000,
  rateBps: 525,
  startOn: CalDate(2026, 1, 20),
  maturesOn: CalDate(2027, 1, 20),
);

const _bondMeta = BondMeta(
  faceValueMinor: 100000,
  units: 10,
  couponRateBps: 750,
  maturesOn: CalDate(2027, 6, 1),
);

InsurancePolicy _policy({String plan = 'Silver'}) => InsurancePolicy(
  id: '',
  kind: PolicyKind.health,
  insurer: 'Example Insurer',
  planName: plan,
  premiumMinor: 420000,
  startOn: const CalDate(2026, 1, 30),
  renewsOn: const CalDate(2027, 1, 30),
);

void main() {
  late DateTime Function() prev;
  setUp(() {
    prev = AppClock.source;
    AppClock.source = () => _now;
  });
  tearDown(() => AppClock.source = prev);

  group('a deposit delete killed at each step', () {
    test('after its reminders are cancelled, before the row goes: the next '
        'start finishes the delete, no reminder left', () async {
      final p = await _Phone.open();
      final svc = p.c.read(depositServiceProvider);
      final h = await svc.save(meta: _fdMeta, currency: 'AED');
      expect(p.os.scheduled, hasLength(2));
      p.holdKill.beforeWrite = p.holdKill.writes + 1;
      await p.killed(() => svc.delete(h.id));
      expect(p.os.scheduled, isEmpty, reason: 'cancelled before the delete');
      expect(await p.c.read(holdingStoreProvider).holdings(), hasLength(1));
      await p.restart();
      expect(await p.c.read(depositsProvider.future), isEmpty);
      expect(p.os.scheduled, isEmpty);
      expect(await p.marks(depositLedgerGroup), isEmpty);
    });

    test('between its two cancels: the next start finishes it', () async {
      final p = await _Phone.open();
      final svc = p.c.read(depositServiceProvider);
      final h = await svc.save(meta: _fdMeta, currency: 'AED');
      p.os.failAfter = p.os.calls + 1; // one cancel lands
      await p.killed(() => svc.delete(h.id));
      expect(p.os.scheduled, hasLength(1));
      await p.restart();
      expect(await p.c.read(depositsProvider.future), isEmpty);
      expect(p.os.scheduled, isEmpty);
    });

    test('after the row is gone: the next start leaves it gone and drops '
        'the mark', () async {
      final p = await _Phone.open();
      final svc = p.c.read(depositServiceProvider);
      final h = await svc.save(meta: _fdMeta, currency: 'AED');
      p.holdKill.afterWrite = p.holdKill.writes + 1;
      await p.killed(() => svc.delete(h.id));
      expect(await p.marks(depositLedgerGroup), {h.id: LedgerMark.deleting});
      await p.restart();
      expect(await p.c.read(depositsProvider.future), isEmpty);
      expect(p.os.scheduled, isEmpty);
      expect(await p.marks(depositLedgerGroup), isEmpty);
    });

    test('a clean delete leaves no mark and no reminder', () async {
      final p = await _Phone.open();
      final svc = p.c.read(depositServiceProvider);
      final keep = await svc.save(meta: _fdMeta, currency: 'AED');
      final h = await svc.save(meta: _fdMeta, currency: 'INR');
      await svc.delete(h.id);
      expect(await p.marks(depositLedgerGroup), {
        keep.id: LedgerMark.scheduled,
      });
      expect(p.os.scheduled.keys.toSet(), {
        depositNotificationId(keep.id, 7),
        depositNotificationId(keep.id, 1),
      });
      await p.restart();
      expect(p.os.scheduled, await p.cleanReminders());
    });
  });

  group('orphan reminders: an item gone without its reminders', () {
    test('a deposit, a bond and a policy removed with their reminders left '
        'behind: app start clears every one and keeps the others', () async {
      final p = await _Phone.open();
      final fd = await p.c
          .read(depositServiceProvider)
          .save(meta: _fdMeta, currency: 'AED');
      final fdKeep = await p.c
          .read(depositServiceProvider)
          .save(meta: _fdMeta, currency: 'INR');
      final bond = await p.c
          .read(bondServiceProvider)
          .save(name: 'Example NCD', currency: 'INR', meta: _bondMeta);
      final pol = await p.c
          .read(insuranceServiceProvider)
          .savePolicy(_policy());
      final keepPol = await p.c
          .read(insuranceServiceProvider)
          .savePolicy(_policy(plan: 'Gold'));
      // Removed by a path that never tells the OS (an older build, a
      // restore, another screen).
      final holdings = p.c.read(holdingStoreProvider);
      await holdings.deleteHolding(fd.id);
      await holdings.deleteHolding(bond.id);
      await p.c.read(insuranceStoreProvider).deletePolicy(pol.id);
      expect(p.os.scheduled.containsKey(bondReminderId(bond.id)), isTrue);

      await p.restart();
      expect(p.os.scheduled, await p.cleanReminders());
      final ids = p.os.scheduled.keys.toSet();
      expect(ids.contains(depositNotificationId(fd.id, 7)), isFalse);
      expect(ids.contains(depositNotificationId(fd.id, 1)), isFalse);
      expect(ids.contains(bondReminderId(bond.id)), isFalse);
      for (final n in [
        depositNotificationId(fdKeep.id, 7),
        depositNotificationId(fdKeep.id, 1),
        ...InsuranceService.reminderIds(keepPol.id),
      ]) {
        expect(ids, contains(n));
      }
      expect(
        ids.intersection(InsuranceService.reminderIds(pol.id).toSet()),
        isEmpty,
      );
      expect((await p.marks(depositLedgerGroup)).keys, [fdKeep.id]);
      expect(await p.marks(bondLedgerGroup), isEmpty);
      expect((await p.marks(policyLedgerGroup)).keys, [keepPol.id]);
    });
  });

  test('a bond delete killed before its reminder is cancelled: the next '
      'start finishes the delete', () async {
    final p = await _Phone.open();
    final svc = p.c.read(bondServiceProvider);
    final b = await svc.save(
      name: 'Example NCD',
      currency: 'INR',
      meta: _bondMeta,
    );
    expect(p.os.scheduled, hasLength(1));
    p.os.failAfter = p.os.calls;
    await p.killed(() => svc.delete(b.id));
    await p.restart();
    expect(await p.c.read(bondsProvider.future), isEmpty);
    expect(p.os.scheduled, isEmpty);
    expect(p.os.scheduled, await p.cleanReminders());
  });

  group('a policy with a health top-up', () {
    Future<(InsurancePolicy, InsurancePolicy)> baseAndTopUp(_Phone p) async {
      final ins = p.c.read(insuranceServiceProvider);
      final base = await ins.savePolicy(_policy());
      final top = await ins.savePolicy(
        _policy(plan: 'Top up').copyWith(
          details: HealthCover(
            layer: HealthLayer.topUp,
            basePolicyId: base.id,
          ).writeTo(const {}),
        ),
      );
      expect(HealthCover.of(top).basePolicyId, base.id);
      return (base, top);
    }

    test('delete killed after the top-up is unlinked, before the base goes: '
        'nothing lands, and the next start finishes the delete', () async {
      final p = await _Phone.open();
      final (base, top) = await baseAndTopUp(p);
      p.insKill.afterWrite = p.insKill.writes + 1; // the unlink write
      await p.killed(
        () => p.c.read(insuranceServiceProvider).deletePolicy(base.id),
      );
      // One transaction: the unlink did not land on its own.
      final mid = await p.c.read(insuranceStoreProvider).policies();
      expect(mid, hasLength(2));
      expect(
        HealthCover.of(mid.firstWhere((x) => x.id == top.id)).basePolicyId,
        base.id,
      );
      await p.restart();
      final after = await p.c.read(policiesProvider.future);
      expect(after.map((x) => x.id), [top.id], reason: 'the top-up is kept');
      expect(HealthCover.of(after.single).basePolicyId, isNull);
      expect(p.os.scheduled, await p.cleanReminders());
      expect(
        p.os.scheduled.keys.toSet(),
        InsuranceService.reminderIds(top.id).toSet(),
      );
    });

    test('delete with its top-ups killed half way: both go on the next '
        'start', () async {
      final p = await _Phone.open();
      final (base, _) = await baseAndTopUp(p);
      p.os.failAfter = p.os.calls + 2;
      await p.killed(
        () => p.c
            .read(insuranceServiceProvider)
            .deletePolicy(base.id, deleteTopUps: true),
      );
      await p.restart();
      expect(await p.c.read(policiesProvider.future), isEmpty);
      expect(p.os.scheduled, isEmpty);
      expect(await p.marks(policyLedgerGroup), isEmpty);
    });

    test(
      'clean delete keeps and unlinks the top-up, with its reminders',
      () async {
        final p = await _Phone.open();
        final (base, top) = await baseAndTopUp(p);
        await p.c.read(insuranceServiceProvider).deletePolicy(base.id);
        final after = await p.c.read(policiesProvider.future);
        expect(after.single.id, top.id);
        expect(HealthCover.of(after.single).basePolicyId, isNull);
        expect(
          p.os.scheduled.keys.toSet(),
          InsuranceService.reminderIds(top.id).toSet(),
        );
        expect(await p.c.read(insuranceServiceProvider).claims(), isEmpty);
      },
    );
  });

  group('premiums fund', () {
    Future<(InsurancePolicy, PremiumFundResult, Transaction)> saving(
      _Phone p,
    ) async {
      final ins = p.c.read(insuranceServiceProvider);
      final pol = await ins.savePolicy(_policy());
      final prem = await p.c.read(premiumServiceProvider.future);
      final fund = await prem.saveMonthly(pol.id);
      final tx = await p.c
          .read(repositoryProvider)
          .addManualTransaction(
            merchant: 'EXAMPLE INSURER',
            amount: 4200,
            category: SpendCategory.defaults.firstWhere(
              (x) => x.id == 'health',
            ),
            date: dubai(2026, 12, 21),
          );
      return (pol, fund, tx);
    }

    Future<Transaction> txOf(_Phone p, String id) async =>
        (await p.c.read(repositoryProvider).transactions()).firstWhere(
          (x) => x.id == id,
        );

    test('a linked premium is filed under the fund and nothing stays '
        'pending', () async {
      final p = await _Phone.open();
      final (pol, fund, tx) = await saving(p);
      final prem = await p.c.read(premiumServiceProvider.future);
      await prem.confirmLink(pol.id, tx.id);
      expect((await txOf(p, tx.id)).category.id, fund.categoryId);
      final saved = await p.c.read(insuranceServiceProvider).policy(pol.id);
      expect(saved!.details[PremiumKeys.fundPending], isEmpty);
    });

    test('a premium moved out of the fund by hand stays where the person '
        'put it when the card opens again', () async {
      final p = await _Phone.open();
      final (pol, _, tx) = await saving(p);
      final prem = await p.c.read(premiumServiceProvider.future);
      await prem.confirmLink(pol.id, tx.id);
      final health = SpendCategory.defaults.firstWhere((x) => x.id == 'health');
      await p.c.read(repositoryProvider).recategorise(tx.id, health);
      await prem.state(pol.id);
      await p.restart();
      await (await p.c.read(premiumServiceProvider.future)).state(pol.id);
      expect((await txOf(p, tx.id)).category.id, 'health');
    });

    test('a link killed before the move and then unlinked: the next start '
        'does not move it', () async {
      final p = await _Phone.open();
      final (pol, _, tx) = await saving(p);
      final prem = await p.c.read(premiumServiceProvider.future);
      p.insKill.afterWrite = p.insKill.writes + 1;
      await p.killed(() => prem.confirmLink(pol.id, tx.id));
      await (await p.c.read(premiumServiceProvider.future))
          .unlink(pol.id, tx.id);
      await p.restart();
      await (await p.c.read(premiumServiceProvider.future)).state(pol.id);
      expect((await txOf(p, tx.id)).category.id, 'health');
    });

    test(
      'app start alone files a premium a kill left outside the fund',
      () async {
        final p = await _Phone.open();
        final (pol, fund, tx) = await saving(p);
        final prem = await p.c.read(premiumServiceProvider.future);
        p.insKill.afterWrite = p.insKill.writes + 1;
        await p.killed(() => prem.confirmLink(pol.id, tx.id));
        expect((await txOf(p, tx.id)).category.id, 'health');
        await p.restart(); // no card opened
        expect((await txOf(p, tx.id)).category.id, fund.categoryId);
      },
    );

    test('"Save for it monthly" killed after the mark: the next start sets '
        'the fund budget without being asked again', () async {
      final p = await _Phone.open();
      final ins = p.c.read(insuranceServiceProvider);
      final pol = await ins.savePolicy(_policy());
      final prem = await p.c.read(premiumServiceProvider.future);
      p.insKill.afterWrite = p.insKill.writes + 1;
      await p.killed(() => prem.saveMonthly(pol.id));
      await p.restart();
      final again = await p.c.read(premiumServiceProvider.future);
      final st = await again.state(pol.id);
      expect(st!.fundOn, isTrue);
      final plan = await p.c.read(budgetPlanServiceProvider).store.categories();
      final cat = (await p.c.read(repositoryProvider).categories()).firstWhere(
        (c) => c.label == premiumFundCategoryName,
      );
      expect(plan.firstWhere((c) => c.id == cat.id).cycleCostMinor, 420000);
    });
  });

  test('fund CAS import killed half way: none of the statement lands, and '
      'importing again saves all of it once', () async {
    final p = await _Phone.open();
    CasPreview preview() => CasPreview(
      candidates: [
        for (final (i, name) in [
          'Example Flexi Cap Fund',
          'Example Index Fund',
          'Example Liquid Fund',
        ].indexed)
          CasCandidate(
            name: name,
            units: 100.0 + i,
            avgCostNav: 50,
            nav: 60.0 + i,
            navDate: '2026-12-19',
          ),
      ],
      periodTo: '2026-12-19',
    );
    final cas = p.c.read(casImportServiceProvider);
    p.wealthStore.afterSave = 2;
    await p.killed(() => cas.apply(preview()));
    expect(await p.wealthStore.funds(), isEmpty, reason: 'part was imported');
    await p.restart();
    final r = await p.c.read(casImportServiceProvider).apply(preview());
    expect(r.added, 3);
    final funds = await p.wealthStore.funds();
    expect(funds.map((f) => f.name).toSet(), hasLength(3));
  });

  group('manual Mutual funds asset (#608)', () {
    test(
      'saved as Mutual funds, read back as Mutual funds after a restart',
      () async {
        final p = await _Phone.open();
        final a = await p.c
            .read(repositoryProvider)
            .addAsset(
              name: 'Example fund held elsewhere',
              kind: AssetKind.funds,
              value: 12500,
            );
        expect(a.kind, AssetKind.funds);
        final stored = await (p.db.select(
          p.db.assets,
        )..where((t) => t.id.equals(a.id))).getSingle();
        expect(stored.kind, 'fund');
        await p.restart();
        final back = (await p.c.read(assetsProvider.future))
            .firstWhere((x) => x.id == a.id);
        expect(back.kind, AssetKind.funds);
        expect(back.kind.label, 'Mutual funds');
        expect(back.value, 12500);
      },
    );

    test('every asset kind the add sheet offers maps both ways', () async {
      final p = await _Phone.open();
      final repo = p.c.read(repositoryProvider);
      final kinds = [
        for (final k in AssetKind.values)
          if (k != AssetKind.liability && k != AssetKind.insuranceValue) k,
      ];
      final ids = <String, AssetKind>{};
      for (final k in kinds) {
        final a = await repo.addAsset(
          name: 'Item ${k.name}',
          kind: k,
          value: 1,
        );
        ids[a.id] = k;
      }
      final back = {
        for (final a in await p.c.read(assetsProvider.future))
          if (ids.containsKey(a.id)) a.id: a.kind,
      };
      expect(back, ids);
    });
  });

  group('rate age (#606)', () {
    PriceQuote q(DateTime fetched, {String status = 'live'}) => PriceQuote(
      symbol: 'FX_INR_AED',
      price: 0.0433,
      status: status,
      quotedAt: fetched,
      fetchedAt: fetched,
    );
    final now = DateTime.utc(2026, 12, 22, 6);

    test('a live quote is current for a day, then approximate', () {
      expect(isFreshQuote(q(now), now), isTrue);
      expect(
        isFreshQuote(q(now.subtract(const Duration(hours: 23))), now),
        isTrue,
      );
      expect(isFreshQuote(q(now.subtract(quoteFreshFor)), now), isTrue);
      expect(
        isFreshQuote(
          q(now.subtract(quoteFreshFor + const Duration(minutes: 1))),
          now,
        ),
        isFalse,
      );
      expect(isFreshQuote(q(now, status: 'stale'), now), isFalse);
      expect(isFreshQuote(null, now), isFalse);
    });

    for (final (hours, approx) in [(2, false), (30, true)]) {
      test('a rupee asset on a rate got $hours hours ago is '
          '${approx ? '' : 'not '}marked about', () async {
        final p = await _Phone.open();
        final at = _now.subtract(Duration(hours: hours)).toUtc();
        await p.wealthStore.savePriceQuotes([q(at)]);
        final a = await p.c
            .read(repositoryProvider)
            .addAsset(
              name: 'Example rupee deposit',
              kind: AssetKind.fixedDeposit,
              value: 100000,
              currency: 'INR',
            );
        final back = (await p.c.read(assetsProvider.future))
            .firstWhere((x) => x.id == a.id);
        expect(back.value, closeTo(100000 * 0.0433, 1));
        expect(back.fxApprox, approx);
      });
    }
  });
}
