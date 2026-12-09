import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/local/splits_store.dart' show NewGroupMember;
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/splits_util.dart';

import 'flow_harness.dart';

/// Journeys through the splits feature on the real ledger: split a payment
/// you made, log one a friend paid, settle up. The thing that matters is what
/// lands in spending and the budget, and that nothing is counted twice.
void main() {
  for (final payday in [1, 25]) {
    group('payday $payday', () {
      test('splitting my payment: only my share is spent; settling does not change it', () async {
        final f = await Flow.open(now: dubai(2026, 12, 2, 9), payday: payday);
        final dinner = await f.spend(
          'Dinner',
          120,
          'dining',
          at: dubai(2026, 12, 2, 8),
        );
        final g = await f.repo.createSplitGroup(
          name: 'Dinner club',
          members: const [NewGroupMember(name: 'Ali')],
        );
        final ali = g.members.last.id;
        await f.repo.addSplitExpense(
          g.id,
          SplitExpense(
            id: 'e1',
            title: 'Dinner',
            paidBy: 'me',
            amount: 120,
            participants: ['me', ali],
            date: dubai(2026, 12, 2, 8),
            transactionId: dinner.id,
          ),
        );
        f.refresh();
        expect((await f.c.read(budgetProvider.future)).spent, 60.0);
        expect((await f.c.read(budgetPlanProvider.future)).spentMinor, 6000);

        var group = (await f.repo.splitGroups()).single;
        expect(groupBalances(group)[ali], -60.0, reason: 'Ali owes me 60');

        // Ali pays me back; I confirm.
        final rec = await f.repo.markSettlementPaid(
          g.id,
          from: ali,
          to: 'me',
          amount: 60,
        );
        await f.repo.confirmSettlement(g.id, rec.id);
        group = (await f.repo.splitGroups()).single;
        expect(groupBalances(group)[ali]?.abs() ?? 0, lessThan(0.01));
        f.refresh();
        expect(
          (await f.c.read(budgetProvider.future)).spent,
          60.0,
          reason: 'getting paid back is not a refund of spending',
        );
        expect((await f.c.read(budgetPlanProvider.future)).spentMinor, 6000);
      });

      test(
        'a split a friend paid becomes my spending once, in the right cycle',
        () async {
          final f = await Flow.open(now: dubai(2026, 12, 2, 9), payday: payday);
          final g = await f.repo.createSplitGroup(
            name: 'Trip',
            members: const [
              NewGroupMember(name: 'Ali'),
              NewGroupMember(name: 'Sara'),
            ],
          );
          final ali = g.members.firstWhere((m) => m.name == 'Ali').id;
          final sara = g.members.firstWhere((m) => m.name == 'Sara').id;
          await f.repo.addSplitExpense(
            g.id,
            SplitExpense(
              id: 'e2',
              title: 'Hotel',
              paidBy: ali,
              amount: 300,
              participants: ['me', ali, sara],
              date: dubai(2026, 12, 2, 8),
            ),
          );
          // Reading the groups again (every time the Splits screen opens) must
          // not add the share a second time.
          await f.repo.splitGroups();
          await f.repo.splitGroups();
          f.refresh();
          final txs = await f.c.read(transactionsProvider.future);
          expect(txs.where((t) => t.merchant == 'Hotel'), hasLength(1));
          expect(txs.firstWhere((t) => t.merchant == 'Hotel').amount, 100.0);
          expect((await f.c.read(budgetProvider.future)).spent, 100.0);
          expect((await f.c.read(budgetPlanProvider.future)).spentMinor, 10000);

          // The person deletes that share: it stays deleted after a reload.
          await f.repo.deleteTransaction(
            txs.firstWhere((t) => t.merchant == 'Hotel').id,
          );
          await f.repo.splitGroups();
          f.refresh();
          expect((await f.c.read(budgetProvider.future)).spent, 0.0);
        },
      );

      test('a split payment still shows its real amount in Activity', () async {
        final f = await Flow.open(now: dubai(2026, 12, 2, 9), payday: payday);
        final dinner = await f.spend(
          'Dinner',
          120,
          'dining',
          at: dubai(2026, 12, 2, 8),
        );
        final g = await f.repo.createSplitGroup(
          name: 'Dinner club',
          members: const [NewGroupMember(name: 'Ali')],
        );
        await f.repo.addSplitExpense(
          g.id,
          SplitExpense(
            id: 'e1',
            title: 'Dinner',
            paidBy: 'me',
            amount: 120,
            participants: ['me', g.members.last.id],
            date: dubai(2026, 12, 2, 8),
            transactionId: dinner.id,
          ),
        );
        f.refresh();
        expect((await f.c.read(budgetProvider.future)).spent, 60.0);
        // The Activity list still shows the real 120 charged to the card.
        expect(
          (await f.c.read(transactionsProvider.future)).single.amount,
          120.0,
        );
      });
    });
  }
}
