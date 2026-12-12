import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/voice_entry.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/splits_util.dart';
import 'package:pulse/features/voice/voice_logger.dart';

import 'flow_harness.dart';

/// Log by voice, end to end on the real ledger: what was said lands in
/// transactions, budget, Home and Splits, and only my share counts.
void main() {
  for (final payday in [1, 25, 31]) {
    group('payday $payday', () {
      Future<VoiceSaved> say(Flow f, String words) async {
        final groups = await f.repo.splitGroups();
        final d = parseVoiceEntry(
          words,
          knownPeople: [for (final p in splitPeople(groups)) p.name],
        );
        expect(d.ready, isTrue, reason: words);
        final s = await saveVoiceDraft(
          f.repo,
          d,
          categories: await f.repo.categories(),
        );
        f.refresh();
        return s;
      }

      test(
        '"50 aed in carrefour" is AED 50 of groceries, everywhere',
        () async {
          final f = await Flow.open(now: dubai(2026, 12, 5, 9), payday: payday);
          final s = await say(f, '50 aed in carrefour');
          expect(s.headline, contains('Carrefour'));
          final txs = await f.c.read(transactionsProvider.future);
          final t = txs.single;
          expect(t.merchant, 'Carrefour');
          expect(t.amount, 50);
          expect(t.category.id, 'groceries');
          expect(toDubaiDate(t.date), f.today);
          expect((await f.c.read(budgetProvider.future)).spent, 50.0);
          expect((await f.c.read(budgetPlanProvider.future)).spentMinor, 5000);
          expect(
            (await f.c.read(currentFlexPlanProvider.future)).spentMinor,
            5000,
            reason: 'Home agrees with the Budget tab',
          );
        },
      );

      test(
        '"100 aed at vox split with kp equally": 50 mine, KP owes 50',
        () async {
          final f = await Flow.open(now: dubai(2026, 12, 5, 9), payday: payday);
          final s = await say(f, '100 aed at vox split with kp equally');
          expect(s.splitLine, 'Your share AED 50.00 · KP owes you AED 50.00');
          final txs = await f.c.read(transactionsProvider.future);
          final t = txs.single;
          expect(t.merchant, 'VOX Cinemas');
          expect(t.category.id, 'entertainment');
          expect(t.amount, 100, reason: 'the payment I made is the full 100');
          expect(
            (await f.c.read(budgetProvider.future)).spent,
            50.0,
            reason: 'only my share counts in the budget',
          );
          expect((await f.c.read(budgetPlanProvider.future)).spentMinor, 5000);
          final groups = await f.repo.splitGroups();
          final g = groups.single;
          final kp = g.members.firstWhere((m) => m.id != 'me');
          expect(kp.name, 'KP');
          expect(groupBalances(g)[kp.id], -50.0, reason: 'KP owes me 50');

          // Said again next day: the same KP, not a second KP group.
          f.setNow(dubai(2026, 12, 6, 9));
          await say(f, '60 at shake shack split with k p');
          final again = await f.repo.splitGroups();
          expect(again, hasLength(1));
          expect(groupBalances(again.single)[kp.id], -80.0);
        },
      );

      test(
        'KP paid: my share is my spending, once, under what was said',
        () async {
          final f = await Flow.open(now: dubai(2026, 12, 5, 9), payday: payday);
          final s = await say(f, 'kp paid 100 at vox split equally');
          expect(s.paidBy, 'KP');
          await f.repo.splitGroups();
          await f.repo.splitGroups();
          f.refresh();
          final txs = await f.c.read(transactionsProvider.future);
          expect(txs, hasLength(1));
          expect(txs.single.amount, 50);
          expect(txs.single.category.id, 'entertainment');
          expect((await f.c.read(budgetProvider.future)).spent, 50.0);
          final g = (await f.repo.splitGroups()).single;
          final kp = g.members.firstWhere((m) => m.id != 'me');
          expect(groupBalances(g)[kp.id], 50.0, reason: 'I owe KP 50');
        },
      );

      test('split three ways makes one group with both friends', () async {
        final f = await Flow.open(now: dubai(2026, 12, 5, 9), payday: payday);
        await say(f, '90 at nandos split between kp and ali');
        expect((await f.c.read(budgetProvider.future)).spent, 30.0);
        final g = (await f.repo.splitGroups()).single;
        expect(g.members, hasLength(3));
      });

      test(
        '"yesterday" on the first day of a cycle lands in the last cycle',
        () async {
          final day = payday;
          final f = await Flow.open(
            now: dubai(2026, 12, day, 9),
            payday: payday,
          );
          await say(f, '40 at lulu yesterday');
          final t = (await f.c.read(transactionsProvider.future)).single;
          expect(toDubaiDate(t.date), f.today.addDays(-1));
          final budget = await f.c.read(budgetPlanProvider.future);
          expect(budget.spentMinor, 0, reason: 'yesterday was last cycle');
        },
      );

      test('"100 at nandos split 70 30 with kp": KP owes 30', () async {
        final f = await Flow.open(now: dubai(2026, 12, 5, 9), payday: payday);
        final s = await say(f, '100 at nandos split 70 30 with kp');
        expect(s.myShare, 70);
        expect((await f.c.read(budgetProvider.future)).spent, 70.0);
        final g = (await f.repo.splitGroups()).single;
        final kp = g.members.firstWhere((m) => m.id != 'me');
        expect(groupBalances(g)[kp.id], -30.0, reason: 'KP owes me 30');
      });

      test('"kp owes me 30": none of it is my spending', () async {
        final f = await Flow.open(now: dubai(2026, 12, 5, 9), payday: payday);
        await say(f, 'kp owes me 30');
        expect((await f.c.read(budgetProvider.future)).spent, 0.0);
        final g = (await f.repo.splitGroups()).single;
        final kp = g.members.firstWhere((m) => m.id != 'me');
        expect(groupBalances(g)[kp.id], -30.0);
      });

      test('Undo takes back the payment and the split', () async {
        final f = await Flow.open(now: dubai(2026, 12, 5, 9), payday: payday);
        final s = await say(f, '100 at vox split with kp');
        await undoVoiceSaved(f.repo, s);
        f.refresh();
        expect(await f.c.read(transactionsProvider.future), isEmpty);
        expect((await f.c.read(budgetProvider.future)).spent, 0.0);
        final g = (await f.repo.splitGroups()).single;
        expect(g.expenses, isEmpty);
      });
    });
  }

  test('a currency other than AED is not saved by voice', () {
    expect(parseVoiceEntry('20 dollars at amazon').ready, isFalse);
  });

  test('income said out loud is income', () async {
    final f = await Flow.open(now: dubai(2026, 12, 5, 9), payday: 25);
    final d = parseVoiceEntry('received salary 15000');
    final s = await saveVoiceDraft(f.repo, d);
    expect(s.category, SpendCategory.salary);
    f.refresh();
    expect((await f.c.read(budgetProvider.future)).spent, 0.0);
  });
}
