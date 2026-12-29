import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/engine/plan_currency.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/data/budget_plan_service.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/local/budget_plan_store.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/goal_store.dart';
import 'package:pulse/data/plan_currency_service.dart';
import 'package:pulse/data/salary_sorter.dart';

import 'plan_seed.dart';

/// Synthetic only. Reading, converting and writing the plans in the real
/// database, in one transaction (#631).
void main() {
  late PulseDatabase db;
  late MemoryKvStore kv;
  final now = DateTime.utc(2026, 12, 23, 8);
  PriceBook book([double inr = 0.0425]) => PriceBook([
    PriceQuote(
      symbol: 'FX_INR_AED',
      price: inr,
      status: 'live',
      quotedAt: now.subtract(const Duration(hours: 2)),
      fetchedAt: now.subtract(const Duration(hours: 1)),
    ),
  ]);

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = PulseDatabase(NativeDatabase.memory());
    kv = MemoryKvStore();
    await seedPlans(db, kv: kv);
  });
  tearDown(() => db.close());

  PlanCurrencyService service({DateTime Function()? clock}) =>
      PlanCurrencyService(db, kv, clock: clock ?? () => now);

  Future<PlanSwitchPreview> preview(
    PlanCurrencyService s, {
    String home = 'AED',
    String to = 'INR',
    PriceBook? prices,
  }) => s.preview(
    home: home,
    to: to,
    book: prices ?? book(),
    month: month,
    categoryLabel: (id) => id,
  );

  test('AED to INR converts every plan figure, in the database and the '
      'saved salary plan', () async {
    final s = service();
    final p = await preview(s);
    expect(p.from, 'AED');
    expect(p.rate, closeTo(1 / 0.0425, 1e-9));
    expect(p.rateFresh, isTrue);
    expect(p.nothingToConvert, isFalse);
    await s.apply(p);

    final after = await storedPlans(db, kv);
    expect(after['limits'], {
      'groceries|2026-11-01': 3529400,
      'groceries|$month': 3764700,
      'rent|$month': 14705900,
      'dining|$month': 2117600,
    });
    expect(after['cycle'], {'travel': 70588200});
    expect(after['moves'], {
      'mv_mine': 470600,
      'mv_joint': 30000,
    }, reason: 'the household joint move is the partner\'s too: untouched');
    final goals = after['goals']! as Map;
    expect(goals['g_car'], [141176500, 28235294, 7058800]);
    expect((goals['g_card'] as List)[0], 0);
    expect((after['salary']! as Map)['amountMinor'], 35294100);
    expect((after['salary']! as Map)['day'], 1, reason: 'payday unchanged');

    final plans = SalaryPlans.fromJson(
      jsonDecode(after['salaryPlans']! as String),
    );
    expect(plans.currency, 'INR');
    final plan = plans.plans[month]!;
    expect(plan.salaryMinor, 35294118);
    expect(plan.lines.first.amountMinor, 14705882);
    expect(plan.lines.first.suggestedMinor, 14117647);
    expect(plan.lines.first.title, 'Rent', reason: 'only amounts change');
    expect(plan.savedAt, DateTime.utc(2026, 12, 1, 9));

    expect(await db.setting(plansCurrencyKey), 'INR');
    final j = await s.journal();
    expect(j!.done, isFalse, reason: 'done once the home currency is saved');
    expect(j.from, 'AED');
    expect(j.to, 'INR');
    await s.finish();
    expect(
      (await s.journal())!.done,
      isFalse,
      reason: 'the phone has not kept the new home currency yet',
    );
    kv.data[HomeCurrencyController.storageKey] = 'INR';
    await s.finish();
    expect((await s.journal())!.done, isTrue);
  });

  test('the preview lists what applying changes, value for value', () async {
    final s = service();
    final p = await preview(s);
    final rows = {for (final c in p.changes) c.key: c};
    expect(rows['limit|groceries']!.beforeMinor, 160000);
    expect(rows['limit|groceries']!.afterMinor, 3764700);
    expect(rows['salary']!.afterMinor, 35294100);
    expect(
      rows['goal|g_car|current']!.afterMinor,
      convertMinor(1800000, 1 / 0.0425),
    );
    expect(rows['splan|$month']!.afterMinor, 35294118);
    await s.apply(p);
    final b = LocalBudgetPlanStore(db);
    final limits = await b.limits();
    expect(
      BudgetPlanService.effectiveLimit(
        [for (final l in limits) l],
        'groceries',
        month,
      ),
      rows['limit|groceries']!.afterMinor,
    );
  });

  test('never twice: once converted there is nothing left to convert, and an '
      'old preview applied again changes nothing', () async {
    final s = service();
    final p = await preview(s);
    await s.apply(p);
    final once = await storedPlans(db, kv);
    final again = await preview(s, home: 'AED');
    expect(again.from, 'INR', reason: 'the ledger knows its plans are INR');
    expect(again.nothingToConvert, isTrue);
    await expectLater(s.apply(p), throwsA(isA<PlanChangedError>()));
    expect(await storedPlans(db, kv), once);
  });

  test('a figure changed after the preview: nothing applied', () async {
    final s = service();
    final p = await preview(s);
    final before = await storedPlans(db, kv);
    await LocalBudgetPlanStore(db).saveLimit('rent', month, 650000);
    final edited = await storedPlans(db, kv);
    expect(edited, isNot(before));
    await expectLater(s.apply(p), throwsA(isA<PlanChangedError>()));
    expect(await storedPlans(db, kv), edited);
    expect(await db.setting(plansCurrencyKey), isNull);
    expect(await s.journal(), isNull);
  });

  test(
    'a failure part way through the transaction rolls every figure back',
    () async {
      var calls = 0;
      // The preview reads the clock once; the second read is inside the
      // transaction, after every figure was written.
      final s = service(
        clock: () {
          calls++;
          if (calls == 2) throw StateError('stopped mid-switch');
          return now;
        },
      );
      final before = await storedPlans(db, kv);
      final p = await preview(s);
      await expectLater(s.apply(p), throwsStateError);
      expect(await storedPlans(db, kv), before);
      expect(await db.setting(plansCurrencyKey), isNull);
      expect(await s.journal(), isNull);
    },
  );

  test('killed after the transaction: the next start finishes the switch and '
      'converts nothing again', () async {
    final s = service();
    await s.apply(await preview(s));
    // The app died here: no home currency saved, and say the salary plan
    // write was lost too.
    await kv.remove(salaryPlansKey);
    await seedSalaryPlanOnly(kv);
    final converted = await storedPlans(db);

    final resumed = await resumePlanCurrencySwitch(db, kv);
    expect(resumed?.code, 'INR');
    expect(kv.data[HomeCurrencyController.storageKey], 'INR');
    final plans = SalaryPlans.fromJson(jsonDecode(kv.data[salaryPlansKey]!));
    expect(plans.currency, 'INR');
    expect(plans.plans[month]!.salaryMinor, 35294118);
    expect((await s.journal())!.done, isTrue);
    expect(await storedPlans(db), converted, reason: 'no second conversion');

    expect(await resumePlanCurrencySwitch(db, kv), isNull);
    expect(await storedPlans(db), converted);
  });

  test('switching straight back restores exact figures; a day later at a new '
      'rate it converts back at that rate', () async {
    final original = await storedPlans(db, kv);
    final s = service();
    Future<void> saved(String code) async {
      kv.data[HomeCurrencyController.storageKey] = code;
      await s.finish();
    }

    await s.apply(await preview(s));
    await saved('INR');
    final back = await preview(s, home: 'INR', to: 'AED');
    expect(back.from, 'INR');
    expect(back.restored, isTrue);
    await s.apply(back);
    await saved('AED');
    expect(await storedPlans(db, kv), {
      ...original,
      // Stamped with its currency now; the figures are the same.
      'salaryPlans': jsonEncode(
        SalaryPlans.fromJson(jsonDecode(original['salaryPlans']! as String))
            .toJsonWith('AED'),
      ),
    });

    // Again, but the rate moves before the way back.
    await s.apply(await preview(s, home: 'AED'));
    await saved('INR');
    final later = await preview(s, home: 'INR', to: 'AED', prices: book(0.044));
    expect(later.restored, isFalse);
    await s.apply(later);
    final limits = {
      for (final l in await LocalBudgetPlanStore(db).limits())
        '${l.categoryId}|${l.month}': l.limitMinor,
    };
    expect(limits['rent|$month'], convertWhole(14705900, 0.044));
    final car = (await LocalGoalStore(
      db,
    ).goals()).firstWhere((g) => g.id == 'g_car');
    expect(car.targetMinor, convertWhole(141176500, 0.044));
  });

  test('a marker left without an open switch never decides: the figures '
      'are in the home currency shown when they were typed', () async {
    // A plain switch whose home currency write was lost, or a restored
    // backup: the ledger says INR, the phone still shows AED.
    await db.putSetting(plansCurrencyKey, 'INR');
    final s = service();
    expect(await s.plansCurrency('AED'), 'AED');
    final p = await preview(s);
    expect(p.from, 'AED');
    expect(p.nothingToConvert, isFalse, reason: 'not relabelled as rupees');
    await s.apply(p);
    expect(
      (await storedPlans(db))['limits'],
      containsPair('groceries|$month', 3764700),
    );

    // Same once a switch is finished: the home currency shown decides.
    kv.data[HomeCurrencyController.storageKey] = 'INR';
    await s.finish();
    expect((await s.journal())!.done, isTrue);
    expect(await s.plansCurrency('INR'), 'INR');
    expect(await s.plansCurrency('AED'), 'AED');
  });

  test('a preview worked out before another switch went through is '
      'refused, even when its figures still match', () async {
    final s = service();
    final toInr = await preview(s);
    await s.apply(toInr);
    kv.data[HomeCurrencyController.storageKey] = 'INR';
    await s.finish();
    final back = await preview(s, home: 'INR', to: 'AED');
    await s.apply(back);
    kv.data[HomeCurrencyController.storageKey] = 'AED';
    await s.finish();
    // Straight back restored the exact dirham figures, so the first preview's
    // pairs match again; it is still a different switch.
    final now = await storedPlans(db);
    await expectLater(s.apply(toInr), throwsA(isA<PlanChangedError>()));
    expect(await storedPlans(db), now);
  });

  test('no rate: the preview says so and nothing can be applied', () async {
    final s = service();
    final p = await preview(s, prices: PriceBook(const []));
    expect(p.noRate, isTrue);
    await s.apply(p);
    expect(await db.setting(plansCurrencyKey), isNull);
  });

  test('a stale rate is flagged, with the day it was saved', () async {
    final s = service();
    final old = PriceBook([
      PriceQuote(
        symbol: 'FX_INR_AED',
        price: 0.0425,
        status: 'live',
        fetchedAt: DateTime.utc(2026, 12, 1),
      ),
    ]);
    final p = await preview(s, prices: old);
    expect(p.rateFresh, isFalse);
    expect(p.rateAt, DateTime.utc(2026, 12, 1));
  });

  test('an empty ledger has nothing to convert', () async {
    final empty = PulseDatabase(NativeDatabase.memory());
    addTearDown(empty.close);
    final p = await PlanCurrencyService(empty, MemoryKvStore()).preview(
      home: 'AED',
      to: 'INR',
      book: book(),
      month: month,
      categoryLabel: (id) => id,
    );
    expect(p.nothingToConvert, isTrue);
  });
}

extension on SalaryPlans {
  Map<String, Object?> toJsonWith(String currency) => SalaryPlans(
    plans: plans,
    dismissed: dismissed,
    currency: currency,
  ).toJson();
}

/// The salary plan as it was before the switch (the converted write lost).
Future<void> seedSalaryPlanOnly(KvStore kv) async {
  final db = PulseDatabase(NativeDatabase.memory());
  try {
    await seedPlans(db, kv: kv);
  } finally {
    await db.close();
  }
}
