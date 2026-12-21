import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/goals.dart' show GoalKind;
import 'package:pulse/core/engine/pay_cycle.dart';
import 'package:pulse/core/engine/salary_sorter.dart';
import 'package:pulse/data/goal_models.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/salary_sorter.dart';

import 'flow_harness.dart';

Transaction _salary(String id, double amount, DateTime at) => Transaction(
  id: id,
  merchant: 'Acme Trading LLC',
  amount: amount,
  category: SpendCategory.salary,
  date: at,
  source: TxSource.sms,
  cardId: 'acct',
  accountLabel: 'Current',
  isIncome: true,
);

void main() {
  group('latestLanding', () {
    const cycle = PayCycleInfo(25, PayCycleSource.detected);
    test('pay that lands a day early opens the coming period', () {
      final l = latestLanding(
        [_salary('s', 18500, dubai(2026, 11, 24))],
        cycle,
        const CalDate(2026, 11, 26),
      )!;
      expect(l.on, const CalDate(2026, 11, 24));
      expect(l.nextPayday, const CalDate(2026, 12, 25));
      expect(l.key, '2026-11-01');
      expect(l.amountMinor, 1850000);
    });
    test('the planned credit for a typed salary is not a landing', () {
      expect(
        latestLanding(
          [_salary('salary-plan-2026-11', 18500, dubai(2026, 11, 25))],
          cycle,
          const CalDate(2026, 11, 26),
        ),
        isNull,
      );
    });
    test('once the next payday comes, the old salary is done', () {
      expect(
        latestLanding(
          [_salary('s', 18500, dubai(2026, 11, 25))],
          cycle,
          const CalDate(2026, 12, 25),
        ),
        isNull,
      );
    });
    test('calendar months use the same day next month', () {
      final l = latestLanding(
        [_salary('s', 18500, dubai(2026, 11, 28))],
        PayCycleInfo.calendar,
        const CalDate(2026, 11, 29),
      )!;
      expect(l.nextPayday, const CalDate(2026, 12, 28));
    });
  });

  test('salary lands: the plan uses the person\'s own cards and goals, '
      'and saving moves no money', () async {
    final kv = MemoryKvStore();
    final f = await Flow.open(
      now: dubai(2026, 11, 26, 9),
      payday: 25,
      overrides: [kvStoreProvider.overrideWithValue(kv)],
    );
    await f.repo.addCard(
      catalogId: 'enbd-skywards-infinite',
      last4: '4421',
      limit: 30000,
      owed: 3120.50,
      statementDay: 18,
      dueDay: 12,
    );
    await f.repo.addManualTransaction(
      merchant: 'Acme Trading LLC',
      amount: 18500,
      category: await f.category('salary'),
      date: dubai(2026, 11, 25, 8),
    );
    await f.c
        .read(goalServiceProvider)
        .save(
          GoalRecord(
            id: 'g1',
            name: 'Emergency fund',
            kind: GoalKind.save,
            targetMinor: 3000000,
            monthlyMinor: 150000,
            createdAt: dubai(2026, 10, 1),
          ),
        );
    f.refresh();
    final s = (await f.c.read(salarySorterProvider.future))!;
    expect(s.landing.amountMinor, 1850000);
    expect(s.landing.nextPayday, const CalDate(2026, 12, 25));
    final p = s.plan;
    expect(p.saved, isFalse);
    expect(p.inBucket(SortBucket.cards).single.amountMinor, 312050);
    expect(p.inBucket(SortBucket.goals).single.amountMinor, 150000);
    expect(p.spendingMinor, 1850000 - 312050 - 150000);

    final before = (await f.c.read(transactionsProvider.future)).length;
    await f.c
        .read(salaryPlansProvider.notifier)
        .save(
          p.withAmount('goal:g1', 200000).savedOn(DateTime.utc(2026, 11, 26)),
        );
    f.c.invalidate(salarySorterProvider);
    final again = (await f.c.read(salarySorterProvider.future))!;
    expect(again.plan.saved, isTrue);
    expect(again.plan.inBucket(SortBucket.goals).single.amountMinor, 200000);
    expect(kv.data[salaryPlansKey], contains('2026-11-01'));
    // Nothing moved: no new payments and the goal holds nothing yet.
    f.refresh();
    expect((await f.c.read(transactionsProvider.future)).length, before);
    expect(
      (await f.c.read(goalServiceProvider).view('g1'))!.state.currentMinor,
      0,
    );
  });
}
