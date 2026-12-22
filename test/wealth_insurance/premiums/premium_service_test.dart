import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/flex_budget.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/local/reminders.dart';
import 'package:pulse/data/premium_service.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/insurance/insurance_providers.dart';
import 'package:pulse/features/insurance/premium_providers.dart';

import '../../flows/flow_harness.dart';

final _now = dubai(2026, 12, 22);

Future<Flow> _open() => Flow.open(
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

extension on Flow {
  Future<PremiumService> get premiums => c.read(premiumServiceProvider.future);

  Future<InsurancePolicy> policy({
    String insurer = 'Sukoon Insurance',
    int premium = 420000,
    PremiumFrequency f = PremiumFrequency.yearly,
    CalDate start = const CalDate(2025, 12, 20),
    String currency = 'AED',
  }) => c
      .read(insuranceServiceProvider)
      .savePolicy(
        InsurancePolicy(
          id: '',
          kind: PolicyKind.health,
          insurer: insurer,
          premiumMinor: premium,
          premiumFrequency: f,
          startOn: start,
          renewsOn: const CalDate(2027, 12, 20),
          currency: currency,
        ),
      );

  Future<InsurancePolicy> reload(String id) async =>
      (await c.read(insuranceServiceProvider).policy(id))!;

  Future<_Spend> budget() async {
    refresh();
    final v = await c.read(budgetPlanProvider.future);
    return _Spend(v.spentMinor, {for (final r in v.rows) r.id: r.spentMinor});
  }
}

/// What the Budget tab has spent this month, in total and per category.
class _Spend {
  _Spend(this.spent, this.byCat);
  final int spent;
  final Map<String, int> byCat;
}

void main() {
  test(
    'first match waits for a yes; later sure matches link by themselves',
    () async {
      final f = await _open();
      final old = await f.spend(
        'SUKOON INSURANCE PJSC',
        4200,
        'health',
        at: dubai(2025, 12, 18),
      );
      final now = await f.spend(
        'SUKOON INS DUBAI',
        4200,
        'health',
        at: dubai(2026, 12, 20),
      );
      await f.spend('CARREFOUR', 4200, 'groceries', at: dubai(2026, 12, 20));
      final p = await f.policy();
      final svc = await f.premiums;

      expect(await svc.autoLink(), 0, reason: 'nothing links before a yes');
      final sugg = await svc.suggestions(p.id);
      expect({for (final s in sugg) s.debit.id}, {old.id, now.id});
      expect(linkedPremiumIds(await f.reload(p.id)), isEmpty);

      await svc.confirmLink(p.id, old.id);
      var saved = await f.reload(p.id);
      expect(linkedPremiumIds(saved), [old.id]);
      expect(saved.details[PremiumKeys.autoLink], true);

      final s = await svc.state(p.id);
      saved = await f.reload(p.id);
      expect(linkedPremiumIds(saved).toSet(), {old.id, now.id});
      expect(s!.linked.map((t) => t.id).toSet(), {old.id, now.id});
      expect(s.suggestion, isNull);
      expect(s.nextDue, const CalDate(2027, 12, 20));
    },
  );

  test(
    'an ignored payment is not offered again; one payment pays one policy',
    () async {
      final f = await _open();
      final t = await f.spend(
        'SUKOON INSURANCE',
        4200,
        'health',
        at: dubai(2026, 12, 19),
      );
      final a = await f.policy();
      final b = await f.policy(insurer: 'Sukoon');
      final svc = await f.premiums;
      await svc.ignore(a.id, t.id);
      expect(await svc.suggestions(a.id), isEmpty);
      expect((await svc.suggestions(b.id)).single.debit.id, t.id);
      await svc.confirmLink(b.id, t.id);
      await svc.confirmLink(a.id, t.id);
      expect(linkedPremiumIds(await f.reload(a.id)), [t.id]);
      expect(linkedPremiumIds(await f.reload(b.id)), isEmpty);
    },
  );

  test(
    'linking and saving monthly never change what the budget has spent',
    () async {
      final f = await _open();
      final t = await f.spend(
        'SUKOON INSURANCE',
        4200,
        'health',
        at: dubai(2026, 12, 20),
      );
      await f.spend('Pharmacy', 80, 'health', at: dubai(2026, 12, 10));
      await f.spend('Lulu', 300, 'groceries', at: dubai(2026, 12, 12));
      final p = await f.policy();
      final svc = await f.premiums;

      final before = await f.budget();
      expect(before.spent, 458000);

      await svc.confirmLink(p.id, t.id);
      final linked = await f.budget();
      expect(linked.spent, before.spent);
      expect(linked.byCat, before.byCat, reason: 'a link only tags the row');
      expect((await f.repo.transactions()).length, 3);

      final r = await svc.saveMonthly(p.id);
      final after = await f.budget();
      expect(after.spent, before.spent, reason: 'still counted once');
      expect(after.byCat['health'], 8000);
      expect(after.byCat[r.categoryId], 420000);
      expect((await f.repo.transactions()).length, 3);
    },
  );

  test('save monthly makes one sinking fund at a twelfth of the year', () async {
    final f = await _open();
    final p = await f.policy();
    final half = await f.policy(
      insurer: 'Orient',
      premium: 150000,
      f: PremiumFrequency.halfYearly,
    );
    final svc = await f.premiums;

    final first = await svc.saveMonthly(p.id);
    expect(first.created, isTrue);
    expect(first.monthlyMinor, 35000);
    final again = await svc.saveMonthly(p.id);
    expect(again.created, isFalse);
    expect(again.categoryId, first.categoryId);

    var plan = (await f.c.read(budgetPlanServiceProvider).store.categories())
        .firstWhere((c) => c.id == first.categoryId);
    expect(plan.group, BudgetGroup.nonMonthly);
    expect(plan.cycleMonths, 12);
    expect(plan.cycleCostMinor, 420000);
    final cats = (await f.repo.categories()).where(
      (c) => c.label == premiumFundCategoryName,
    );
    expect(cats.length, 1);

    f.refresh();
    var view = await f.c.read(budgetPlanProvider.future);
    expect(view.row(first.categoryId)!.fund!.contributionMinor, 35000);

    // A six monthly premium of AED 1,500 adds AED 250 a month to the same fund.
    final second = await svc.saveMonthly(half.id);
    expect(second.monthlyMinor, 25000);
    expect(second.categoryId, first.categoryId);
    plan = (await f.c.read(budgetPlanServiceProvider).store.categories())
        .firstWhere((c) => c.id == first.categoryId);
    expect(plan.cycleCostMinor, 720000);
    f.refresh();
    view = await f.c.read(budgetPlanProvider.future);
    expect(view.row(first.categoryId)!.fund!.contributionMinor, 60000);
    expect(
      (await f.repo.categories())
          .where((c) => c.label == premiumFundCategoryName)
          .length,
      1,
    );

    await svc.stopSaving(half.id);
    plan = (await f.c.read(budgetPlanServiceProvider).store.categories())
        .firstWhere((c) => c.id == first.categoryId);
    expect(plan.cycleCostMinor, 420000);
  });

  test('an INR premium is saved for in AED at the cached rate', () async {
    final f = await _open();
    final p = await f.policy(
      insurer: 'HDFC ERGO',
      premium: 2500000,
      currency: 'INR',
    );
    final r = await (await f.premiums).saveMonthly(p.id);
    // INR 25,000 a year x 0.044 = AED 1,100 a year, AED 91.67 a month.
    expect(r.monthlyMinor, 9167);
  });

  test('monthly premiums need no fund', () async {
    final f = await _open();
    final p = await f.policy(premium: 35000, f: PremiumFrequency.monthly);
    final svc = await f.premiums;
    expect((await svc.state(p.id))!.canSaveMonthly, isFalse);
    expect(() => svc.saveMonthly(p.id), throwsA(isA<PremiumFundException>()));
  });

  test(
    'a missed premium gives a kind note once the grace has passed',
    () async {
      final f = await _open();
      final t = await f.spend(
        'SUKOON INSURANCE',
        4200,
        'health',
        at: dubai(2025, 11, 29),
      );
      final p = await f.policy(start: const CalDate(2025, 11, 30));
      final svc = await f.premiums;
      await svc.confirmLink(p.id, t.id);
      final notes = await svc.notes();
      expect(notes.single.dueOn, const CalDate(2026, 11, 30));
      expect(notes.single.text, contains('AED 4,200'));
      expect(notes.single.text, contains('30 Nov 2026'));
      expect((await svc.state(p.id))!.note, isNotNull);
    },
  );
}
