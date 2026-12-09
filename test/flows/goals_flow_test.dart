import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/goals.dart' show GoalKind;
import 'package:pulse/data/goal_models.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';

import 'flow_harness.dart';

/// A goal's monthly set-aside comes off safe-to-spend until the person has put
/// that money aside this budget month. "This month" is the pay cycle: money
/// moved the week before payday is this cycle's, not last month's.
void main() {
  for (final (payday, on, expectReserved) in [
    (1, const CalDate(2026, 12, 1), 0.0), // calendar month, done this month
    (1, const CalDate(2026, 11, 28), 2000.0), // last month's: reserve again
    (25, const CalDate(2026, 11, 28), 0.0), // same cycle as 2 Dec: done
    (25, const CalDate(2026, 11, 20), 2000.0), // the cycle before: reserve
  ]) {
    test(
      'payday $payday, contributed ${on.toIso()}: reserves AED $expectReserved on 2 Dec',
      () async {
        final f = await Flow.open(now: dubai(2026, 12, 2, 9), payday: payday);
        await f.repo.addBankAccount(
          bank: 'Mashreq',
          name: 'Neo',
          kind: BankAccountKind.current,
          balance: 20000,
        );
        final goals = f.c.read(goalServiceProvider);
        await goals.save(
          GoalRecord(
            id: 'g1',
            name: 'Holiday',
            kind: GoalKind.save,
            targetMinor: 10000000,
            monthlyMinor: 200000,
            createdAt: dubai(2026, 10, 1),
          ),
        );
        await goals.contribute('g1', 200000, on: on);
        final safe = await f.repo.safeToSpend();
        expect(safe.goals, expectReserved);
      },
    );
  }
}
