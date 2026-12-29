import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/ai/assistant_providers.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/voice_command.dart';
import 'package:pulse/core/engine/voice_entry.dart';
import 'package:pulse/core/engine/types.dart' show TxnSource;
import 'package:pulse/data/local/ingest_pipeline.dart' show IngestInput;
import 'package:pulse/data/local/splits_store.dart' show NewGroupMember;
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/repository.dart';
import 'package:pulse/data/splits_util.dart';
import 'package:pulse/features/voice/voice_actions.dart';
import 'package:pulse/features/voice/voice_ask.dart';
import 'package:pulse/features/voice/voice_context.dart';
import 'package:pulse/features/voice/voice_logger.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../flows/flow_harness.dart';

/// What each spoken command does to the real on-device ledger, and that Undo
/// puts it back. The words are not read here: the command is given.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Flow f;

  /// Pro with no AI model on the phone: the rules alone must do.
  var access = AssistantAccess.needsModel;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    access = AssistantAccess.needsModel;
    f = await Flow.open(
      now: dubai(2026, 12, 5, 9),
      payday: 1,
      overrides: [assistantAccessProvider.overrideWith((ref) => access)],
    );
  });

  VoiceSession session() => f.c.read(voiceSessionProvider);

  Future<VoiceOutcome> run(
    VoiceCommand cmd, {
    Transaction? target,
    bool asked = false,
  }) async {
    final w = await loadVoiceWorld(f.c);
    final out = await VoiceActions(
      repo: f.repo,
      session: session(),
      context: w.context,
      cards: w.cards,
      bookRate: w.bookRate,
    ).carryOut(cmd, target: target, asked: asked);
    f.refresh();
    return out;
  }

  Future<VoiceDone> did(VoiceCommand cmd, {Transaction? target}) async {
    final out = await run(cmd, target: target);
    expect(out, isA<VoiceDone>(), reason: '$out');
    return out as VoiceDone;
  }

  Future<VoiceSaved> say(String words) async {
    final w = await loadVoiceWorld(f.c);
    final s = await saveVoiceDraft(
      f.repo,
      parseVoiceEntry(words, knownPeople: w.context.people, spoken: true),
      categories: await f.repo.categories(),
    );
    session().logged([s.txId]);
    f.refresh();
    return s;
  }

  /// Everything the screens show, without the raw rows.
  Future<Map<String, Object?>> totals() async {
    f.refresh();
    f.c
      ..invalidate(assetsProvider)
      ..invalidate(netWorthProvider)
      ..invalidate(myCardsProvider)
      ..invalidate(splitGroupsProvider);
    final cash = await f.c.read(cashflowProvider.future);
    return {
      'budget': (await f.c.read(budgetProvider.future)).spent,
      'plan': (await f.c.read(budgetPlanProvider.future)).spentMinor,
      'home': (await f.c.read(currentFlexPlanProvider.future)).spentMinor,
      'cashSpend': cash.months.last.spend,
      'cashIncome': cash.months.last.income,
      'worth': (await f.c.read(netWorthProvider.future)).total,
    };
  }

  /// The ledger and the splits as a person would list them.
  Future<List<String>> ledger() async => [
    for (final t in await f.repo.transactions())
      '${t.merchant}|${t.amount}|${t.category.id}|${t.isIncome}|'
          '${toDubaiDate(t.date)}|${t.cardId}|${t.excluded}|${t.categoryByYou}',
    for (final g in await f.repo.splitGroups()) ...[
      for (final e in g.expenses)
        'split ${e.title} ${e.amount} ${e.paidBy} ${e.participants.length} '
            '${e.shares?.values.toList()}',
      for (final s in g.settlements) 'paid ${s.amount} ${s.status.name}',
    ],
  ]..sort();

  /// Added yesterday, so what is said today counts on their balance.
  Future<(BankAccount, BankAccount)> accounts() async {
    f.setNow(dubai(2026, 12, 4));
    final a = await f.repo.addBankAccount(
      bank: 'Mashreq',
      name: 'Current',
      kind: BankAccountKind.current,
      balance: 5000,
    );
    final b = await f.repo.addBankAccount(
      bank: 'Wio',
      name: 'Savings',
      kind: BankAccountKind.savings,
      balance: 100,
    );
    f.setNow(dubai(2026, 12, 5, 9));
    return (a, b);
  }

  Future<double> balance(String id) async =>
      (await f.repo.bankAccounts()).firstWhere((a) => a.id == id).balance;

  group('between own accounts', () {
    VoiceCommand move(String? from, String? to, {double? amount = 2000}) =>
        VoiceCommand(
          intent: VoiceIntent.transfer,
          transcript: 'moved 2000 to savings',
          amount: amount,
          fromAccountId: from,
          toAccountId: to,
        );

    test('is never spending or income, moves both balances, undoes', () async {
      final (a, b) = await accounts();
      await say('50 at carrefour');
      final before = await totals();
      final rows = await ledger();

      final d = await did(move(a.id, b.id));
      expect(d.title, 'Moved');
      expect(d.headline, 'AED 2,000.00 · Mashreq Current to Wio Savings');
      expect(await totals(), before, reason: 'no total counts it');
      expect(await balance(a.id), 3000);
      expect(await balance(b.id), 2100);

      await d.undo!();
      expect(await ledger(), rows);
      expect(await balance(a.id), 5000);
      expect(await balance(b.id), 100);
    });

    test('a missing amount or account is asked for, nothing saved', () async {
      final (a, b) = await accounts();
      final rows = await ledger();
      expect(
        (await run(move(a.id, b.id, amount: null)) as VoiceNeeds).command.ask,
        VoiceAsk.amount,
      );
      final need = await run(move(null, b.id)) as VoiceNeeds;
      expect(need.command.ask, VoiceAsk.account);
      expect(need.command.options, contains(a.id));
      expect(need.command.options, isNot(contains(b.id)));
      expect(await run(move(a.id, a.id)), isA<VoiceNotDone>());
      expect(await ledger(), rows);

      // Tapping the account finishes it.
      final d = await did(need.command.withAccount(a.id));
      expect(d.headline, contains('Mashreq Current to Wio Savings'));
    });

    test('money sent away is never recorded as moved to Cash', () async {
      final only = await f.repo.addBankAccount(
        bank: 'Mashreq',
        name: 'Current',
        kind: BankAccountKind.current,
        balance: 5000,
      );
      f.refresh();
      final out = await run(move(only.id, null, amount: 500), asked: true);
      expect(out, isA<VoiceNeeds>());
      expect(await f.repo.transactions(), isEmpty);
    });

    test('cash to an account needs no cash pot first', () async {
      final (a, _) = await accounts();
      final d = await did(move(a.id, cashAccountKey, amount: 500));
      expect(d.headline, 'AED 500.00 · Mashreq Current to Cash');
      expect(await balance(a.id), 4500);
      expect((await totals())['budget'], 0);
    });

    test(
      '"undo that" right after takes the move back, not a payment',
      () async {
        final (a, b) = await accounts();
        await say('50 at carrefour');
        final rows = await ledger();
        await did(move(a.id, b.id));
        final d = await did(
          const VoiceCommand(
            intent: VoiceIntent.deleteLast,
            transcript: 'undo that',
          ),
        );
        expect(d.title, 'Undone');
        expect(await ledger(), rows);
        await d.undo!();
        expect(await balance(b.id), 2100, reason: 'the undo can be undone');
      },
    );
  });

  group('card bill', () {
    test('is a payment into the card, not spending, and undoes', () async {
      f.setNow(dubai(2026, 12, 4));
      final card = await f.repo.addCard(
        catalogId: 'adcb-365-cashback',
        last4: '4321',
        owed: 900,
      );
      f.setNow(dubai(2026, 12, 5, 9));
      final before = await totals();
      final rows = await ledger();
      final d = await did(
        VoiceCommand(
          intent: VoiceIntent.payCardBill,
          transcript: 'paid my adcb card 400',
          amount: 400,
          cardId: card.id,
        ),
      );
      expect(d.title, 'Bill paid');
      final after = await totals();
      for (final k in ['budget', 'plan', 'home', 'cashSpend', 'cashIncome']) {
        expect(after[k], before[k], reason: k);
      }
      expect((await f.repo.myCards()).single.balance, 500);

      final again = await did(
        VoiceCommand(
          intent: VoiceIntent.payCardBill,
          transcript: 'paid my adcb card 400',
          amount: 400,
          cardId: card.id,
        ),
      );
      expect(again.title, 'Already paid');
      expect(again.undo, isNull);

      await d.undo!();
      expect(await ledger(), rows);
    });

    test('no card or no amount asks; "in full" uses what is due', () async {
      final card = await f.repo.addCard(
        catalogId: 'adcb-365-cashback',
        last4: '4321',
        owed: 900,
      );
      VoiceCommand bill({String? id, bool full = false}) => VoiceCommand(
        intent: VoiceIntent.payCardBill,
        transcript: 'paid the card',
        cardId: id,
        fullBill: full,
      );
      final need = await run(bill(full: true)) as VoiceNeeds;
      expect(need.command.ask, VoiceAsk.card);
      expect(need.command.options, [card.id]);
      expect(
        (await run(bill(id: card.id)) as VoiceNeeds).command.ask,
        VoiceAsk.amount,
      );
      expect(await f.repo.transactions(), isEmpty);
      final d = await did(need.command.withCard(card.id));
      expect(d.headline, startsWith('AED 900.00'));
    });
  });

  group('settle', () {
    VoiceCommand settle(String? who, double? amount, {bool incoming = true}) =>
        VoiceCommand(
          intent: VoiceIntent.settle,
          transcript: 'kp paid me back',
          person: who,
          amount: amount,
          incoming: incoming,
        );

    test('they paid me back: square, not income, and undoes', () async {
      await say('100 at vox split with kp');
      final before = await totals();
      final rows = await ledger();
      final d = await did(settle('kp', null));
      expect(d.headline, 'AED 50.00 from KP');
      expect(d.lines, ['You and KP are square']);
      expect(peopleBalances(await f.repo.splitGroups()), isEmpty);
      final after = await totals();
      for (final k in ['budget', 'plan', 'home', 'cashSpend', 'cashIncome']) {
        expect(after[k], before[k], reason: k);
      }
      await d.undo!();
      expect(await ledger(), rows);
      expect(peopleBalances(await f.repo.splitGroups()).single.$2, 50);
    });

    test('part of it leaves the rest owed; too much is owed back', () async {
      await say('100 at vox split with kp');
      expect((await did(settle('KP', 20))).lines, ['KP owes you AED 30.00']);
      expect((await did(settle('KP', 40))).lines, ['You owe KP AED 10.00']);
      expect(peopleBalances(await f.repo.splitGroups()).single.$2, -10);
    });

    test('I paid them back: not spending twice, and undoes', () async {
      await say('kp paid 100 at vox split equally');
      final before = await totals();
      final rows = await ledger();
      final d = await did(settle('KP', 50, incoming: false));
      expect(d.headline, 'AED 50.00 to KP');
      expect(d.lines, ['You and KP are square']);
      expect((await totals())['budget'], before['budget']);
      await d.undo!();
      expect(await ledger(), rows);
    });

    test('nothing open: said plainly, and only an amount is saved', () async {
      final none = await run(settle('Omar', null));
      expect((none as VoiceNotDone).why, 'Omar does not owe you anything.');
      expect(await f.repo.transactions(), isEmpty);
      final d = await did(settle('Omar', 150));
      expect(d.title, 'Recorded');
      expect((await f.repo.transactions()).single.category.id, 'other_income');
      await d.undo!();
      expect(await f.repo.transactions(), isEmpty);
    });

    test('nobody named: asks, with the people who owe me', () async {
      await say('100 at vox split with kp');
      final need = await run(settle(null, 50)) as VoiceNeeds;
      expect(need.command.ask, VoiceAsk.person);
      expect(need.command.options, ['KP']);
    });
  });

  group('rupees and dirhams apart (#632)', () {
    Future<SplitGroup> kpGroup(String currency) => f.repo.createSplitGroup(
      name: 'KP',
      emoji: '🙂',
      members: const [NewGroupMember(name: 'KP')],
      currency: currency,
    );
    Future<SplitGroup> only() async => (await f.repo.splitGroups()).single;

    test('a dirham split in a rupee group is kept in rupees', () async {
      await kpGroup('INR');
      await say('spent 100 on lunch split with KP');
      var g = await only();
      final e = g.expenses.single;
      expect(e.originalCurrency, 'AED');
      expect(e.originalAmount, 100);
      final rate = (await loadVoiceWorld(f.c)).bookRate!('AED', 'INR')!;
      expect(e.amount, closeTo(100 * rate, 0.01));

      // "Make it 60" moves the rupee figure by the same rate.
      await did(
        const VoiceCommand(
          intent: VoiceIntent.correctLast,
          transcript: 'make it 60',
          correction: VoiceCorrection(amount: 60),
        ),
      );
      g = await only();
      expect(g.expenses.single.amount, closeTo(60 * rate, 0.01));
      expect(g.expenses.single.originalAmount, 60);

      // Their half, said in dirhams, squares the rupee group.
      final done = await did(
        const VoiceCommand(
          intent: VoiceIntent.settle,
          transcript: 'KP paid me back',
          person: 'KP',
        ),
      );
      expect(done.headline, 'AED 30.00 from KP');
      g = await only();
      expect(g.settlements.single.amount, closeTo(30 * rate, 0.02));
      expect(myTotals([g]).$1, lessThan(0.01));
      await done.undo!();
      expect((await only()).settlements, isEmpty);
    });

    test('part of it, over a dirham and a rupee group', () async {
      await kpGroup('INR');
      await say('spent 100 on lunch split with KP');
      final aed = await f.repo.createSplitGroup(
        name: 'Trip',
        emoji: '🙂',
        members: const [NewGroupMember(name: 'KP')],
        currency: 'AED',
      );
      await f.repo.addSplitExpense(
        aed.id,
        SplitExpense(
          id: 'x',
          title: 'Taxi',
          paidBy: 'me',
          amount: 40,
          participants: [for (final m in aed.members) m.id],
          date: dubai(2026, 12, 4, 9),
        ),
      );
      f.refresh();
      final done = await did(
        const VoiceCommand(
          intent: VoiceIntent.settle,
          transcript: 'KP paid me 60',
          person: 'KP',
          amount: 60,
        ),
      );
      expect(done.lines.single, 'KP owes you AED 10.00');
      for (final g in await f.repo.splitGroups()) {
        final left = myTotals([g]).$1;
        expect(left, g.currency == 'INR' ? lessThan(0.02) : closeTo(10, 0.01));
      }
    });
  });

  group('the last payment', () {
    const undoThat = VoiceCommand(
      intent: VoiceIntent.deleteLast,
      transcript: 'undo that',
    );
    VoiceCommand fix(VoiceCorrection c) => VoiceCommand(
      intent: VoiceIntent.correctLast,
      transcript: 'make it 60',
      correction: c,
    );
    VoiceCommand split(List<String> who, [Map<String, double>? shares]) =>
        VoiceCommand(
          intent: VoiceIntent.splitLast,
          transcript: 'split that with kp',
          people: who,
          shares: shares ?? const {},
        );

    test('split: half each, then unequal, and undo at each step', () async {
      await say('100 at vox');
      final plain = await ledger();
      final a = await did(split(['KP']));
      expect(a.lines.first, 'Your share AED 50.00 · KP owes you AED 50.00');
      expect(a.lines.last, 'KP is new · added to Splits');
      expect((await totals())['budget'], 50);
      final half = await ledger();
      final b = await did(split(['KP'], {'KP': 30}));
      expect(b.lines.first, 'Your share AED 70.00 · KP owes you AED 30.00');
      expect((await totals())['budget'], 70);
      await b.undo!();
      expect(await ledger(), half);
      await a.undo!();
      expect(await ledger(), plain);
      expect(await run(split(['KP'], {'KP': 130})), isA<VoiceNotDone>());
      expect(await ledger(), plain);
    });

    test('correct: amount, shop, category, day and card, before and after, '
        'and one undo puts all of it back', () async {
      final card = await f.repo.addCard(
        catalogId: 'adcb-365-cashback',
        last4: '4321',
      );
      await say('50 at carrefour split with kp');
      final rows = await ledger();
      final d = await did(
        fix(
          VoiceCorrection(
            amount: 60,
            merchant: 'Lulu',
            categoryId: 'shopping',
            daysAgo: 1,
            cardId: card.id,
          ),
        ),
      );
      expect(d.changes.map((c) => c.label), [
        'Amount',
        'Shop',
        'Category',
        'Day',
        'Paid with',
      ]);
      expect(d.changes.first.before, 'AED 50.00');
      expect(d.changes.first.after, 'AED 60.00');
      expect(d.changes[3].before, '5 Dec');
      expect(d.changes[3].after, '4 Dec');
      final t = (await f.repo.transactions()).single;
      expect(
        (t.merchant, t.amount, t.category.id, t.cardId),
        ('Lulu', 60.0, 'shopping', card.id),
      );
      expect(
        peopleBalances(await f.repo.splitGroups()).single.$2,
        30,
        reason: 'the split follows the new amount',
      );
      await d.undo!();
      expect(await ledger(), rows);
    });

    test('already right changes nothing', () async {
      await say('50 at carrefour');
      final rows = await ledger();
      final d = await did(fix(const VoiceCorrection(amount: 50)));
      expect(d.title, 'Already right');
      expect(d.undo, isNull);
      expect(await ledger(), rows);
    });

    test(
      'undo that: the payment and its split go, and can come back',
      () async {
        await say('100 at vox split with kp');
        final rows = await ledger();
        final d = await did(undoThat);
        expect(d.title, 'Removed');
        expect(await f.repo.transactions(), isEmpty);
        expect(peopleBalances(await f.repo.splitGroups()), isEmpty);
        await d.undo!();
        expect(await ledger(), rows);
      },
    );

    test('undo that for what a friend paid, and back', () async {
      await say('kp paid 100 at vox split equally');
      final rows = await ledger();
      final d = await did(undoThat);
      expect(await f.repo.transactions(), isEmpty);
      await d.undo!();
      expect(await ledger(), rows);
    });

    test('undo right after a fix takes the fix back, "delete" the '
        'payment', () async {
      await say('50 at carrefour');
      final rows = await ledger();
      await did(fix(const VoiceCorrection(amount: 60)));
      final d = await did(undoThat);
      expect(d.changes.single.after, 'AED 50.00');
      expect(await ledger(), rows);
      await did(fix(const VoiceCorrection(amount: 60)));
      await did(
        const VoiceCommand(
          intent: VoiceIntent.deleteLast,
          transcript: 'delete that',
        ),
      );
      expect(await f.repo.transactions(), isEmpty);
    });

    test('nothing said yet: a hand entry of the last 10 minutes, else it '
        'asks which one', () async {
      await f.spend('Costa', 18, 'dining');
      expect(session().hasLast(await f.repo.transactions()), isTrue);
      f.setNow(dubai(2026, 12, 5, 9, 11));
      expect(session().hasLast(await f.repo.transactions()), isFalse);
      final rows = await ledger();
      final need = await run(undoThat) as VoiceNeeds;
      expect(need.command.ask, VoiceAsk.target);
      expect(need.payments.single.merchant, 'Costa');
      expect(await ledger(), rows);
      await did(undoThat, target: need.payments.single);
      expect(await f.repo.transactions(), isEmpty);
    });

    test('what the bank reported is never removed', () async {
      await f.repo.addCard(catalogId: 'adcb-365-cashback', last4: '4321');
      await f.c
          .read(ingestPipelineProvider)!
          .ingest(
            IngestInput(
              channel: TxnSource.sms,
              rawText:
                  'Purchase of AED 75.00 with Credit Card ending 4321 at '
                  'CARREFOUR, DUBAI.',
              sender: 'ADCB',
              receivedAt: f.now,
            ),
          );
      final bank = (await f.repo.transactions()).single;
      expect(bank.source.automatic, isTrue);
      // Not "the last one" on its own.
      expect(session().hasLast([bank]), isFalse);
      expect(
        await run(undoThat),
        isA<VoiceNotDone>(),
        reason: 'and not offered as a choice',
      );
      // Said on top of it: the words joined the bank's payment.
      final s = await say('75 at carrefour');
      expect(s.txId, bank.id);
      expect(
        ((await run(undoThat)) as VoiceNotDone).why,
        contains('Your bank reported'),
      );
      await undoVoiceSaved(f.repo, s);
      expect(await f.repo.transactions(), hasLength(1));
    });
  });

  group('app changes', () {
    Future<VoiceConfirm> propose(
      String what,
      String name,
      double? amount,
    ) async {
      final out = await VoiceAsking(f.c).change(
        VoiceCommand(
          intent: VoiceIntent.appChange,
          transcript: '$what $name $amount',
          changeWhat: what,
          changeName: name,
          amount: amount,
        ),
      );
      expect(out, isA<VoiceConfirm>(), reason: '$out');
      return out as VoiceConfirm;
    }

    Future<double> groceries() async =>
        (await f.repo.budgetOverview()).lines
            .where((l) => l.category.id == 'groceries')
            .firstOrNull
            ?.planned ??
        0;

    test('a budget: proposed, then set, then back', () async {
      await f.repo.setBudget(SpendCategory.groceries, 800);
      final c = await propose('budget', 'groceries', 1500);
      expect(c.changes.single.summary, contains('Groceries'));
      expect(c.changes.single.summary, contains('1500'));
      expect(await groceries(), 800, reason: 'nothing until the yes');
      final d = await VoiceAsking(f.c).apply(c) as VoiceDone;
      expect(await groceries(), 1500);
      await d.undo!();
      expect(await groceries(), 800);
    });

    test('a category and a goal', () async {
      final c = await propose('category', 'Pets', null);
      bool has(List<SpendCategory> l) => l.any((x) => x.label == 'Pets');
      expect(has(await f.repo.categories()), isFalse);
      final d = await VoiceAsking(f.c).apply(c) as VoiceDone;
      expect(has(await f.repo.categories()), isTrue);
      await d.undo!();
      expect(has(await f.repo.categories()), isFalse);

      final goals = f.c.read(goalServiceProvider).store;
      final g = await propose('goal', 'japan trip', 10000);
      expect(
        g.changes.single.summary,
        'Add a goal: Japan trip, save AED 10,000.00',
      );
      expect(await goals.goals(), isEmpty);
      final gd = await VoiceAsking(f.c).apply(g) as VoiceDone;
      expect((await goals.goals()).single.targetMinor, 1000000);
      await gd.undo!();
      expect(await goals.goals(), isEmpty);
    });

    test('a budget with no amount asks for it', () async {
      final out = await VoiceAsking(f.c).change(
        const VoiceCommand(
          intent: VoiceIntent.appChange,
          transcript: 'set a groceries budget',
          changeWhat: 'budget',
          changeName: 'groceries',
        ),
      );
      expect((out as VoiceNeeds).command.ask, VoiceAsk.amount);
    });
  });

  test('a question changes nothing', () async {
    await say('50 at carrefour');
    final rows = await ledger();
    final out = await VoiceAsking(f.c)
        .answer('how much did I spend on groceries this month');
    expect((out as VoiceAnswer).card, isNotNull);
    expect(out.say, contains('50'));
    expect(await ledger(), rows);
  });

  test('without Pro, questions and app changes go to Ask Pulse', () async {
    access = AssistantAccess.needsPlus;
    f.c.invalidate(assistantAccessProvider);
    final q = await VoiceAsking(f.c).answer('how much did I spend');
    expect((q as VoiceHandOver).question, 'how much did I spend');
    final c = await VoiceAsking(f.c).change(
      const VoiceCommand(
        intent: VoiceIntent.appChange,
        transcript: 'set groceries to 1500',
        changeWhat: 'budget',
        changeName: 'groceries',
        amount: 1500,
      ),
    );
    expect(c, isA<VoiceHandOver>());
  });
}
