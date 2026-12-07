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
          preferred: g,
          people: const [SplitPick('Ali'), SplitPick('Sara')],
        );
        final parts = ['me', t.idOf('ali'), t.idOf('sara')];
        expect(
          t.group.id,
          isNot(g.id),
          reason: 'Ali’s own group stays you and Ali',
        );
        expect(t.group.name, 'Ali & Sara');

        // The sheet moves the split: out of the old group, into the new one.
        await ledger(f).deleteSplitExpense(g.id, e.id);
        await f.repo.addSplitExpense(
          t.group.id,
          SplitExpense(
            id: 'new1',
            title: e.title,
            paidBy: 'me',
            amount: 120,
            participants: parts,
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
          preferred: g,
          people: const [SplitPick('Sara')],
        );
        expect(t.group.members.map((m) => m.name), ['You', 'Sara']);
        await ledger(f).deleteSplitExpense(g.id, e.id);
        await f.repo.addSplitExpense(
          t.group.id,
          halfWith(
            dinner,
            SplitPerson(
              groupId: t.group.id,
              memberId: t.idOf('sara'),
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
          preferred: g,
          people: const [SplitPick('sara ')],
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
          preferred: g,
          people: const [
            SplitPick('Ali'),
            SplitPick('Omar'),
            SplitPick('Sara'),
          ],
        );
        expect(t.group.id, g.id);
        expect(t.group.members.map((m) => m.name), [
          'You',
          'Ali',
          'Omar',
          'Sara',
        ]);
        expect(t.ids.keys, unorderedEquals(['ali', 'omar', 'sara']));
      });

      test('split with people from different groups, no group picked: '
          'Ali (own group) + Omar (in Trip) + someone new', () async {
        final f = await Flow.open(now: dubai(2026, 12, 2, 9), payday: payday);
        await addSplitPerson(f.repo, 'Ali');
        await f.repo.createSplitGroup(
          name: 'Trip',
          members: const [
            NewGroupMember(name: 'Omar'),
            NewGroupMember(name: 'Zed'),
          ],
        );
        final dinner = await f.spend(
          'Dinner',
          400,
          'dining',
          at: dubai(2026, 12, 2, 8),
        );
        final t = await resolveSplitTarget(
          f.repo,
          groups: await f.repo.splitGroups(),
          people: const [
            SplitPick('Ali'),
            SplitPick('Omar'),
            SplitPick('Sara'),
          ],
        );
        expect(t.group.name, 'Ali, Omar & Sara');
        // Uneven: I had the big plate.
        final shares = sharesFrom(SplitMode.amounts, 400, {
          '': '160',
          'ali': '80',
          'omar': '80',
          'sara': '80',
        });
        expect(shares.problem, isNull);
        await f.repo.addSplitExpense(
          t.group.id,
          SplitExpense(
            id: 'new',
            title: 'Dinner',
            paidBy: 'me',
            amount: 400,
            participants: [
              for (final k in ['', 'ali', 'omar', 'sara']) t.idOf(k),
            ],
            shares: {
              for (final e in shares.shares!.entries) t.idOf(e.key): e.value,
            },
            date: dinner.date,
            transactionId: dinner.id,
          ),
        );
        f.refresh();
        expect((await f.c.read(budgetProvider.future)).spent, 160.0);
        final people = {
          for (final (m, v) in peopleBalances(await f.repo.splitGroups()))
            m.name: v,
        };
        expect(people, {'Ali': 80.0, 'Omar': 80.0, 'Sara': 80.0});

        // The same three again lands in the same group, not a new one.
        final again = await resolveSplitTarget(
          f.repo,
          groups: await f.repo.splitGroups(),
          people: const [
            SplitPick('sara'),
            SplitPick('Ali'),
            SplitPick('Omar'),
          ],
        );
        expect(again.group.id, t.group.id);
      });

      test('by percent: 50/30/20 of 333.33 adds up to the fils', () async {
        final r = sharesFrom(SplitMode.percent, 333.33, {
          '': '50',
          'a': '30',
          'b': '20',
        });
        expect(r.problem, isNull);
        final minor = [for (final v in r.shares!.values) (v * 100).round()];
        expect(minor.reduce((a, b) => a + b), 33333);
        expect(r.shares![''], closeTo(166.67, 0.011));
        expect(
          sharesFrom(SplitMode.percent, 100, {'': '50', 'a': '30'}).problem,
          '20% still to share out.',
        );
        expect(
          sharesFrom(SplitMode.amounts, 100, {'': '50', 'a': '30'}).problem,
          'AED 20.00 still to share out.',
        );
        expect(
          sharesFrom(SplitMode.amounts, 100, {'': '80', 'a': '30'}).problem,
          'Shares are AED 10.00 more than the total.',
        );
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
