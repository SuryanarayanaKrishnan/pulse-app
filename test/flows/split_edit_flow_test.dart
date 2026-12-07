import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/local/splits_store.dart' show NewGroupMember;
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/repository.dart';
import 'package:pulse/data/splits_util.dart';
import 'package:pulse/features/splits/quick_split.dart';

import 'flow_harness.dart';

/// Fixing a split after saving it (surya, 2026-12-07: "I can't add new
/// people, re-split or modify a wrongly split transaction"). What matters is
/// what lands in spending and the budget after the fix, and that the old
/// split leaves nothing behind.
void main() {
  for (final payday in [1, 25]) {
    group('payday $payday', () {
      Future<(Flow, Transaction, SplitGroup)> splitDinnerWithAli() async {
        final f = await Flow.open(now: dubai(2026, 12, 2, 9), payday: payday);
        final dinner = await f.spend(
          'Dinner',
          120,
          'dining',
          at: dubai(2026, 12, 2, 8),
        );
        final ali = await addSplitPerson(f.repo, 'Ali');
        await splitHalfWith(f.repo, dinner, ali);
        f.refresh();
        expect((await f.c.read(budgetProvider.future)).spent, 60.0);
        final g = (await f.repo.splitGroups()).single;
        return (f, dinner, g);
      }

      SplitLedger ledger(Flow f) => f.repo as SplitLedger;

      test(
        'wrong amount: fixing it changes what Ali owes and my spend',
        () async {
          final (f, dinner, g) = await splitDinnerWithAli();
          final e = g.expenses.single;
          // Only 90 of it was shared (my 30 dessert was mine alone).
          await ledger(f).updateSplitExpense(
            g.id,
            SplitExpense(
              id: e.id,
              title: e.title,
              paidBy: 'me',
              amount: 120,
              participants: e.participants,
              shares: {'me': 75, e.participants.last: 45},
              date: e.date,
              transactionId: dinner.id,
            ),
          );
          f.refresh();
          final after = (await f.repo.splitGroups()).single;
          expect(after.expenses, hasLength(1));
          expect(groupBalances(after)['me'], 45.0);
          expect((await f.c.read(budgetProvider.future)).spent, 75.0);
          expect((await f.c.read(budgetPlanProvider.future)).spentMinor, 7500);
        },
      );

      test('re-split with one more person (someone new): a three-way split, '
          'Ali group untouched', () async {
        final (f, dinner, g) = await splitDinnerWithAli();
        final e = g.expenses.single;
        final t = await resolveSplitTarget(
          f.repo,
          groups: await f.repo.splitGroups(),
          group: g,
          picked: {...e.participants},
          paidBy: 'me',
          newNames: const ['Sara'],
        );
        expect(
          t.group.id,
          isNot(g.id),
          reason: 'Ali’s own group stays you and Ali',
        );
        expect(t.group.name, 'Ali & Sara');
        expect(t.participants, hasLength(3));
        // The sheet moves the split: out of the old group, into the new one.
        await ledger(f).deleteSplitExpense(g.id, e.id);
        await f.repo.addSplitExpense(
          t.group.id,
          SplitExpense(
            id: 'new1',
            title: e.title,
            paidBy: t.paidBy,
            amount: 120,
            participants: t.participants,
            date: e.date,
            transactionId: dinner.id,
          ),
        );
        f.refresh();
        final groups = await f.repo.splitGroups();
        expect(groups.firstWhere((x) => x.id == g.id).expenses, isEmpty);
        expect(groups.firstWhere((x) => x.id == g.id).members, hasLength(2));
        expect((await f.c.read(budgetProvider.future)).spent, 40.0);
        final people = {for (final (m, v) in peopleBalances(groups)) m.name: v};
        expect(people, {'Ali': 40.0, 'Sara': 40.0});
        // Activity still shows the real 120 once.
        final txs = await f.c.read(transactionsProvider.future);
        expect(txs.where((x) => x.merchant == 'Dinner'), hasLength(1));
        expect(txs.single.amount, 120.0);
      });

      test('split with the wrong person: moving it to Sara (new) leaves Ali at zero', () async {
        final (f, dinner, g) = await splitDinnerWithAli();
        final e = g.expenses.single;
        final t = await resolveSplitTarget(
          f.repo,
          groups: await f.repo.splitGroups(),
          group: g,
          picked: {'me'},
          paidBy: 'me',
          newNames: const ['Sara'],
        );
        expect(t.group.members.map((m) => m.name), ['You', 'Sara']);
        await ledger(f).deleteSplitExpense(g.id, e.id);
        await f.repo.addSplitExpense(
          t.group.id,
          halfWith(
            dinner,
            SplitPerson(
              groupId: t.group.id,
              memberId: t.participants.last,
              name: 'Sara',
            ),
          ),
        );
        f.refresh();
        final people = {
          for (final (m, v) in peopleBalances(await f.repo.splitGroups()))
            m.name: v,
        };
        expect(people, {'Sara': 60.0});
        expect((await f.c.read(budgetProvider.future)).spent, 60.0);

        // Typing Sara again reuses her group, never a second "Sara".
        final again = await resolveSplitTarget(
          f.repo,
          groups: await f.repo.splitGroups(),
          group: g,
          picked: {'me'},
          paidBy: 'me',
          newNames: const ['sara '],
        );
        expect(again.group.id, t.group.id);
        expect(await f.repo.splitGroups(), hasLength(2));
      });

      test('adding someone new in a real group adds them to it', () async {
        final f = await Flow.open(now: dubai(2026, 12, 2, 9), payday: payday);
        final g = await f.repo.createSplitGroup(
          name: 'Trip',
          members: const [
            NewGroupMember(name: 'Ali'),
            NewGroupMember(name: 'Omar'),
          ],
        );
        final t = await resolveSplitTarget(
          f.repo,
          groups: await f.repo.splitGroups(),
          group: g,
          picked: {...g.members.map((m) => m.id)},
          paidBy: 'me',
          newNames: const ['Sara'],
        );
        expect(t.group.id, g.id);
        expect(t.group.members.map((m) => m.name), [
          'You',
          'Ali',
          'Omar',
          'Sara',
        ]);
        expect(t.participants, hasLength(4));
      });

      test('remove split: my payment counts in full again', () async {
        final (f, dinner, g) = await splitDinnerWithAli();
        await ledger(f).deleteSplitExpense(g.id, g.expenses.single.id);
        f.refresh();
        expect((await f.c.read(budgetProvider.future)).spent, 120.0);
        expect(peopleBalances(await f.repo.splitGroups()), isEmpty);
      });

      test(
        'a friend paid: fixing the amount or payer keeps my share right',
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
          final saved = await f.repo.addSplitExpense(
            g.id,
            SplitExpense(
              id: 'new-hotel',
              title: 'Hotel',
              paidBy: ali,
              amount: 300,
              participants: ['me', ali, sara],
              date: dubai(2026, 12, 2, 8),
            ),
          );
          f.refresh();
          expect((await f.c.read(budgetProvider.future)).spent, 100.0);

          // It was 450, not 300.
          await ledger(f).updateSplitExpense(
            g.id,
            SplitExpense(
              id: saved.id,
              title: 'Hotel Dubai',
              paidBy: ali,
              amount: 450,
              participants: ['me', ali, sara],
              date: saved.date,
            ),
          );
          await f.repo.splitGroups(); // reloading must not double it
          f.refresh();
          var txs = await f.c.read(transactionsProvider.future);
          expect(txs, hasLength(1));
          expect(txs.single.amount, 150.0);
          expect(txs.single.merchant, 'Hotel Dubai');
          expect((await f.c.read(budgetProvider.future)).spent, 150.0);

          // Actually I paid it (on my card, which logs it by itself): my
          // "share" line goes, Ali and Sara owe me.
          await ledger(f).updateSplitExpense(
            g.id,
            SplitExpense(
              id: saved.id,
              title: 'Hotel Dubai',
              paidBy: 'me',
              amount: 450,
              participants: ['me', ali, sara],
              date: saved.date,
            ),
          );
          await f.repo.splitGroups();
          f.refresh();
          txs = await f.c.read(transactionsProvider.future);
          expect(txs, isEmpty);
          expect(
            groupBalances((await f.repo.splitGroups()).single)['me'],
            300.0,
          );

          // Back to Ali paying, then removed: my share goes with it.
          await ledger(f).updateSplitExpense(
            g.id,
            SplitExpense(
              id: saved.id,
              title: 'Hotel Dubai',
              paidBy: ali,
              amount: 450,
              participants: ['me', ali, sara],
              date: saved.date,
            ),
          );
          f.refresh();
          expect((await f.c.read(budgetProvider.future)).spent, 150.0);
          await ledger(f).deleteSplitExpense(g.id, saved.id);
          await f.repo.splitGroups();
          f.refresh();
          expect(await f.c.read(transactionsProvider.future), isEmpty);
          expect((await f.c.read(budgetProvider.future)).spent, 0.0);
        },
      );

      test('a share I deleted stays deleted when the split is fixed', () async {
        final f = await Flow.open(now: dubai(2026, 12, 2, 9), payday: payday);
        final g = await f.repo.createSplitGroup(
          name: 'Ali',
          members: const [NewGroupMember(name: 'Ali')],
        );
        final ali = g.members.last.id;
        final saved = await f.repo.addSplitExpense(
          g.id,
          SplitExpense(
            id: 'new-x',
            title: 'Taxi',
            paidBy: ali,
            amount: 40,
            participants: ['me', ali],
            date: dubai(2026, 12, 2, 8),
          ),
        );
        f.refresh();
        final share = (await f.c.read(transactionsProvider.future)).single;
        await f.repo.deleteTransaction(share.id);
        await ledger(f).updateSplitExpense(
          g.id,
          SplitExpense(
            id: saved.id,
            title: 'Taxi',
            paidBy: ali,
            amount: 60,
            participants: ['me', ali],
            date: saved.date,
          ),
        );
        await f.repo.splitGroups();
        f.refresh();
        expect(await f.c.read(transactionsProvider.future), isEmpty);
      });
    });
  }
}
