// The app is killed in the middle of a save (swiped away, out of memory, the
// phone dies). Each new save path must leave the database either fully as it
// was or fully saved, and the next app start must leave the reminders
// exactly as a clean save would have.
//
// "Killed" is simulated on the real on-device stores over a real database:
// a store or the OS reminders throw at a chosen point and nothing after it
// runs. A restart is a new provider graph over the same database, with the
// OS reminders kept (they live outside the app), followed by what the app
// does on every open.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/depository_cas.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/holding_store.dart';
import 'package:pulse/data/local/insurance_store.dart';
import 'package:pulse/data/local/reminders.dart' show Reminders;
import 'package:pulse/data/models.dart';
import 'package:pulse/data/premium_service.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/insurance/insurance_providers.dart';
import 'package:pulse/features/insurance/premium_providers.dart';
import 'package:pulse/features/wealth/bond_providers.dart';
import 'package:pulse/features/wealth/deposit_providers.dart';
import 'package:pulse/features/wealth/depository_import.dart';

import '../../flows/flow_harness.dart' show dubai;
import 'killing_stores.dart';
import 'support.dart';

final _now = dubai(2026, 12, 22, 10);

/// Known failures are skipped so the suite stays green; run them with
/// `--dart-define=RUN_KNOWN_FAILURES=true` to see them fail.
const _runKnown = bool.fromEnvironment('RUN_KNOWN_FAILURES');
String? _known(String why) => _runKnown ? null : why;

/// One phone: its database and its OS reminders survive a kill; the app
/// (the provider graph) does not.
class _Phone {
  _Phone(this.db);
  final PulseDatabase db;
  final os = KillableReminders();
  final holdKill = Killer();
  final insKill = Killer();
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
    p.c = _graph(p, p.os);
    return p;
  }

  static ProviderContainer _graph(_Phone p, Reminders reminders) {
    final c = ProviderContainer(
      overrides: [
        databaseHolderProvider.overrideWith(() => DatabaseHolder(p.db)),
        analyticsProvider.overrideWithValue(NoopAnalytics()),
        remindersProvider.overrideWithValue(reminders),
        holdingStoreProvider.overrideWith(
          (ref) => KillingHoldingStore(LocalHoldingStore(p.db), p.holdKill),
        ),
        insuranceStoreProvider.overrideWith(
          (ref) => KillingInsuranceStore(LocalInsuranceStore(p.db), p.insKill),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  /// What every app open does for the new kinds (app.dart _refreshWealth).
  static Future<void> appStart(ProviderContainer c) async {
    await c.read(wealthServiceProvider).rescheduleReminders();
    await rescheduleDepositReminders(
      c.read(holdingStoreProvider),
      c.read(remindersProvider),
    );
    await c.read(bondServiceProvider).rescheduleReminders();
    await c.read(insuranceServiceProvider).rescheduleAll();
  }

  /// The app comes back after a kill: nothing fails any more.
  Future<void> restart() async {
    holdKill.reset();
    insKill.reset();
    os.failAfter = null;
    c.dispose();
    c = _graph(this, os);
    await appStart(c);
  }

  /// The reminders a phone holds when every save went through cleanly: the
  /// same database, an empty OS, one app start.
  Future<Map<int, String>> cleanReminders() async {
    final fresh = KillableReminders();
    final c2 = _graph(this, fresh);
    await appStart(c2);
    c2.dispose();
    return fresh.scheduled;
  }

  /// Arms the kill: [run] must throw [Killed].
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

  Future<List<Map<String, Object?>>> rows(String table) async => [
    for (final r
        in await db.customSelect('SELECT * FROM "$table" ORDER BY id').get())
      Map.of(r.data),
  ];
}

const _fdMeta = DepositMeta(
  bank: 'Example Bank',
  principalMinor: 10000000,
  rateBps: 525,
  startOn: CalDate(2026, 1, 20),
  maturesOn: CalDate(2027, 1, 20),
);

InsurancePolicy _policy({CalDate renews = const CalDate(2027, 1, 30)}) =>
    InsurancePolicy(
      id: '',
      kind: PolicyKind.health,
      insurer: 'Example Insurer',
      planName: 'Silver',
      premiumMinor: 420000,
      startOn: const CalDate(2026, 1, 30),
      renewsOn: renews,
    );

void main() {
  late DateTime Function() prev;
  setUp(() {
    prev = AppClock.source;
    AppClock.source = () => _now;
  });
  tearDown(() => AppClock.source = prev);

  group('holding save', () {
    test('killed before the write: nothing saved, no reminder', () async {
      final p = await _Phone.open();
      p.holdKill.beforeWrite = 1;
      await p.killed(
        () => p.c
            .read(depositServiceProvider)
            .save(meta: _fdMeta, currency: 'AED'),
      );
      expect(await p.rows('assets'), isEmpty);
      expect(p.os.scheduled, isEmpty);
      await p.restart();
      expect(await p.c.read(depositsProvider.future), isEmpty);
      expect(p.os.scheduled, isEmpty);
    });

    test('killed after the write, between its two reminders: the deposit is '
        'whole and the next start schedules both', () async {
      final p = await _Phone.open();
      // Two cancels, then the first schedule lands, the second does not.
      p.os.failAfter = 3;
      await p.killed(
        () => p.c
            .read(depositServiceProvider)
            .save(meta: _fdMeta, currency: 'AED'),
      );
      final rows = await p.rows('assets');
      expect(rows, hasLength(1));
      final h = (await p.c.read(holdingStoreProvider).holdings()).single;
      expect(h.deposit?.toJson(), _fdMeta.toJson(), reason: 'all terms kept');
      expect(h.valueMinor, isNotNull);
      expect(p.os.scheduled, hasLength(1), reason: 'half the reminders');

      await p.restart();
      expect(p.os.scheduled, await p.cleanReminders());
      expect(p.os.scheduled.keys.toSet(), {
        depositNotificationId(h.id, 7),
        depositNotificationId(h.id, 1),
      });
    });

    test('a car: killed after the write leaves one whole row', () async {
      final p = await _Phone.open();
      p.holdKill.afterWrite = 1;
      const car = VehicleMeta(
        make: 'Example',
        model: 'Hatch',
        purchasePriceMinor: 8000000,
        purchasedOn: CalDate(2024, 3, 1),
      );
      await p.killed(
        () => p.c
            .read(holdingStoreProvider)
            .saveHolding(
              ManualHolding(
                id: '',
                kind: VehicleMeta.kind,
                name: 'Example Hatch',
                valueMinor: 7000000,
                meta: car.toJson(),
              ),
            ),
      );
      await p.restart();
      final h = (await p.c.read(holdingStoreProvider).holdings()).single;
      expect(h.vehicle?.toJson(), car.toJson());
      final a = (await p.c.read(assetsProvider.future))
          .firstWhere((a) => a.kind == AssetKind.vehicle);
      expect(a.value, greaterThan(0));
    });
  });

  group('deposit renew', () {
    test('killed after the renewed term is written: renewed once, not '
        'twice, reminders for the new maturity', () async {
      final p = await _Phone.open();
      final svc = p.c.read(depositServiceProvider);
      await svc.save(
        currency: 'AED',
        meta: const DepositMeta(
          bank: 'Example Bank',
          principalMinor: 10000000,
          rateBps: 500,
          startOn: CalDate(2025, 12, 1),
          maturesOn: CalDate(2026, 12, 1),
        ),
      );
      final matured = (await svc.deposits()).single;
      expect(matured.matured, isTrue);
      p.os.failAfter = p.os.calls + 2; // the cancels land, no schedule does
      await p.killed(() => svc.renew(matured));

      await p.restart();
      final after = await p.c.read(depositsProvider.future);
      expect(after, hasLength(1));
      expect(after.single.meta.startOn, const CalDate(2026, 12, 1));
      expect(after.single.meta.maturesOn, const CalDate(2027, 12, 1));
      expect(after.single.matured, isFalse, reason: 'no second renew offered');
      expect(p.os.scheduled, await p.cleanReminders());
      expect(p.os.scheduled, hasLength(2));
    });
  });

  group('delete', () {
    test(
      'a deposit deleted, killed before its reminders are cancelled: the '
      'next start leaves no reminder for it',
      () async {
        final p = await _Phone.open();
        final svc = p.c.read(depositServiceProvider);
        final h = await svc.save(meta: _fdMeta, currency: 'AED');
        expect(p.os.scheduled, hasLength(2));
        p.os.failAfter = p.os.calls; // the delete lands, no cancel does
        await p.killed(() => svc.delete(h.id));
        await p.restart();
        expect(await p.c.read(depositsProvider.future), isEmpty);
        expect(
          p.os.scheduled,
          await p.cleanReminders(),
          reason: 'a deleted deposit must not remind about its maturity',
        );
      },
      skip: _known(
        'FAILS (reported): DepositService.delete deletes the row, then '
        'cancels; rescheduleAll only walks live deposits, so a kill in '
        'between leaves "matures in 7 days" reminders for a deleted deposit',
      ),
    );

    test(
      'a policy deleted, killed before its reminders are cancelled: the next '
      'start leaves no reminder for it',
      () async {
        final p = await _Phone.open();
        final ins = p.c.read(insuranceServiceProvider);
        final pol = await ins.savePolicy(_policy());
        expect(p.os.scheduled, isNotEmpty);
        p.os.failAfter = p.os.calls;
        await p.killed(() => ins.deletePolicy(pol.id));
        await p.restart();
        expect(await p.c.read(policiesProvider.future), isEmpty);
        expect(p.os.scheduled, await p.cleanReminders());
      },
      skip: _known(
        'FAILS (reported): InsuranceService.deletePolicy deletes, then '
        'cancels; rescheduleAll only walks live policies, so a kill in '
        'between leaves renewal reminders for a deleted policy',
      ),
    );
  });

  group('policy save', () {
    test('new policy killed between its reminders: whole policy, the next '
        'start schedules the rest', () async {
      final p = await _Phone.open();
      p.os.failAfter = 3 + 1; // three cancels, one schedule
      await p.killed(
        () => p.c.read(insuranceServiceProvider).savePolicy(_policy()),
      );
      final saved = (await p.c.read(insuranceStoreProvider).policies()).single;
      expect(saved.renewsOn, const CalDate(2027, 1, 30));
      expect(saved.premiumMinor, 420000);
      await p.restart();
      expect(p.os.scheduled, await p.cleanReminders());
      expect(
        p.os.scheduled,
        hasLength(3),
        reason: '30 days, 7 days and 1 day before',
      );
    });

    test('renewal date moved, killed before the old reminders are replaced: '
        'the next start reminds about the new date only', () async {
      final p = await _Phone.open();
      final ins = p.c.read(insuranceServiceProvider);
      final pol = await ins.savePolicy(_policy());
      final oldOnes = Map.of(p.os.scheduled);
      p.os.failAfter = p.os.calls; // the row lands, no reminder call does
      await p.killed(
        () => ins.savePolicy(pol.copyWith(renewsOn: const CalDate(2027, 3, 1))),
      );
      expect(p.os.scheduled, oldOnes, reason: 'still the old date');
      await p.restart();
      expect(p.os.scheduled, await p.cleanReminders());
      for (final v in p.os.scheduled.values) {
        expect(v, contains('1 Mar 2027'));
      }
    });

    test('policy killed before the write: nothing saved', () async {
      final p = await _Phone.open();
      p.insKill.beforeWrite = 1;
      await p.killed(
        () => p.c.read(insuranceServiceProvider).savePolicy(_policy()),
      );
      expect(await p.rows('insurance_policies'), isEmpty);
      expect(p.os.scheduled, isEmpty);
    });

    test('claim: before the write nothing, after it one whole claim', () async {
      final p = await _Phone.open();
      final ins = p.c.read(insuranceServiceProvider);
      final pol = await ins.savePolicy(_policy());
      final claim = InsuranceClaim(
        id: '',
        policyId: pol.id,
        member: 'Self',
        claimedOn: const CalDate(2026, 12, 10),
        amountClaimedMinor: 125000,
        amountApprovedMinor: 100000,
        status: ClaimStatus.approved,
      );
      p.insKill.beforeWrite = p.insKill.writes + 1;
      await p.killed(() => ins.saveClaim(claim));
      expect(await p.rows('insurance_claims'), isEmpty);
      await p.restart();
      p.insKill.afterWrite = 1;
      await p.killed(() => ins.saveClaim(claim));
      await p.restart();
      final c = (await p.c.read(insuranceServiceProvider).claims()).single;
      expect(c.amountClaimedMinor, 125000);
      expect(c.amountApprovedMinor, 100000);
      expect(c.status, ClaimStatus.approved);
    });
  });

  group('premium link', () {
    Future<(String, String)> twoPoliciesOnePayment(_Phone p) async {
      final repo = p.c.read(repositoryProvider);
      final cats = await repo.categories();
      final health = [
        ...SpendCategory.defaults,
        ...cats,
      ].firstWhere((x) => x.id == 'health');
      final tx = await repo.addManualTransaction(
        merchant: 'EXAMPLE INSURER',
        amount: 4200,
        category: health,
        date: dubai(2026, 12, 18),
      );
      final ins = p.c.read(insuranceServiceProvider);
      final a = await ins.savePolicy(_policy());
      final b = await ins.savePolicy(_policy().copyWith(planName: 'Gold'));
      final prem = await p.c.read(premiumServiceProvider.future);
      await prem.confirmLink(a.id, tx.id);
      return (a.id, b.id);
    }

    Future<Set<String>> linkedTo(_Phone p, String policyId) async {
      final pol = await p.c.read(insuranceServiceProvider).policy(policyId);
      return linkedPremiumIds(pol!).toSet();
    }

    test(
      'moving a payment to another policy, killed after the first write: '
      'it stays with one of them',
      () async {
        final p = await _Phone.open();
        final (a, b) = await twoPoliciesOnePayment(p);
        final tx = (await linkedTo(p, a)).single;
        p.insKill.afterWrite = p.insKill.writes + 1;
        final prem = await p.c.read(premiumServiceProvider.future);
        await p.killed(() => prem.confirmLink(b, tx));
        await p.restart();
        final onA = await linkedTo(p, a), onB = await linkedTo(p, b);
        expect(
          onA.contains(tx) || onB.contains(tx),
          isTrue,
          reason: 'the payment is linked to neither policy after the kill',
        );
      },
      skip: _known(
        'FAILS (reported): PremiumService.confirmLink saves the old policy '
        '(link removed) and the new one (link added) as two writes with no '
        'transaction; a kill in between leaves the premium linked to neither',
      ),
    );

    test(
      '"Save for it monthly" killed after the policy is marked: trying '
      'again sets the fund up',
      () async {
        final p = await _Phone.open();
        final ins = p.c.read(insuranceServiceProvider);
        final pol = await ins.savePolicy(_policy());
        final prem = await p.c.read(premiumServiceProvider.future);
        p.insKill.afterWrite = p.insKill.writes + 1;
        await p.killed(() => prem.saveMonthly(pol.id));
        await p.restart();
        final again = await p.c.read(premiumServiceProvider.future);
        final r = await again.saveMonthly(pol.id);
        final plan = await p.c
            .read(budgetPlanServiceProvider)
            .store
            .categories();
        final fund = plan.where((c) => c.id == r.categoryId).firstOrNull;
        expect(
          fund,
          isNotNull,
          reason: 'the premiums fund has no budget line at all',
        );
        expect(
          fund!.cycleCostMinor,
          420000,
          reason: 'the fund budget never got the yearly premium',
        );
      },
      skip: _known(
        'FAILS (reported): saveMonthly marks the policy first, then sets the '
        'fund budget; after a kill in between, trying again returns early '
        '("already saved for") and never sets the fund budget',
      ),
    );
  });

  test(
    'a premium linked while saving monthly, killed before it moves into the '
    'fund: the next start files it under the fund',
    () async {
      final p = await _Phone.open();
      final ins = p.c.read(insuranceServiceProvider);
      final pol = await ins.savePolicy(_policy());
      final prem = await p.c.read(premiumServiceProvider.future);
      final fund = await prem.saveMonthly(pol.id);
      final repo = p.c.read(repositoryProvider);
      final health = SpendCategory.defaults.firstWhere((x) => x.id == 'health');
      final tx = await repo.addManualTransaction(
        merchant: 'EXAMPLE INSURER',
        amount: 4200,
        category: health,
        date: dubai(2026, 12, 21),
      );
      // The link is written; the move into the fund never runs.
      p.insKill.afterWrite = p.insKill.writes + 1;
      await p.killed(() => prem.confirmLink(pol.id, tx.id));
      await p.restart();
      final again = await p.c.read(premiumServiceProvider.future);
      await again.state(pol.id); // the policy card opens
      final t = (await p.c.read(repositoryProvider).transactions()).firstWhere(
        (x) => x.id == tx.id,
      );
      expect(
        t.category.id,
        fund.categoryId,
        reason:
            'the premium is spent from Health, not from the fund saved for it',
      );
    },
    skip: _known(
      'FAILS (reported): confirmLink saves the link, then moves the payment '
      'into the premiums fund; after a kill in between nothing moves it on '
      'the next start, so the premium counts against Health and the fund '
      'is never drawn',
    ),
  );

  group('depository CAS import', () {
    Future<DepositoryPreview> preview(_Phone p) async {
      final cas = parseDepositoryCas(
        File('test/fixtures/depository_cas/nsdl_synthetic.txt')
            .readAsStringSync(),
      );
      return p.c.read(depositoryImportServiceProvider).preview(cas);
    }

    test('killed half way and imported again: no duplicates, same result as '
        'one clean import', () async {
      final clean = await _Phone.open();
      await clean.c
          .read(depositoryImportServiceProvider)
          .apply(await preview(clean));
      final want = {
        for (final h
            in await clean.c
                .read(holdingStoreProvider)
                .holdings(kind: BondMeta.kind))
          h.bond!.isin: h.valueMinor,
      };
      expect(want.length, greaterThan(2));

      final p = await _Phone.open();
      p.holdKill.afterWrite = 2;
      await p.killed(
        () async =>
            p.c.read(depositoryImportServiceProvider).apply(await preview(p)),
      );
      await p.restart();
      await p.c.read(depositoryImportServiceProvider).apply(await preview(p));
      final got = {
        for (final h
            in await p.c
                .read(holdingStoreProvider)
                .holdings(kind: BondMeta.kind))
          h.bond!.isin: h.valueMinor,
      };
      expect(got, want);
      expect(p.os.scheduled, await p.cleanReminders());
    });

    test(
      'killed half way: all of the statement or none of it',
      () async {
        final p = await _Phone.open();
        final pv = await preview(p);
        p.holdKill.afterWrite = 2;
        await p.killed(
          () => p.c.read(depositoryImportServiceProvider).apply(pv),
        );
        final n =
            (await p.c.read(holdingStoreProvider).holdings(kind: BondMeta.kind))
                .length;
        expect(n == 0 || n == pv.rows.length, isTrue, reason: '$n saved');
      },
      skip: _known(
        'FAILS (reported): DepositoryImportService.apply saves bond by '
        'bond with no transaction; a kill half way leaves part of the '
        'statement imported (importing again heals it, see above)',
      ),
    );
  });
}
