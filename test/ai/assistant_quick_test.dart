import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/ai/ai_memory.dart';
import 'package:pulse/core/ai/assistant_quick.dart'
    show
        DueItem,
        cashbackAnswer,
        categoryLeftAnswer,
        dueSoonAnswer,
        goalDelayLine,
        goalsAnswer,
        monthCompareAnswer,
        unusualAnswer,
        utilisationAnswer;
import 'package:pulse/core/ai/assistant_services.dart'
    show GoalBrief, GoalStatusLine;
import 'package:pulse/core/ai/assistant_tools.dart';
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/ai/sms_fallback.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/data/card_ranking.dart' show CardStanding;
import 'package:pulse/data/insights.dart' show SafeToSpend, computeSafeToSpend;
import 'package:pulse/data/mock_repository.dart';

import 'assistant_test.dart' show FakeServices;

/// Tester report 2026-12-07 (fifth try): on the phone Ask Pulse answered
/// "hi" and nothing else; every real question ended with "I could not
/// finish that" and only "Thinking" showed. Everyday asks are now answered
/// by rules from the real numbers, with visible steps, and the model is
/// never asked for them. FakeLocalModel() with no answers throws if asked.
void main() {
  late MockPulseRepository repo;
  late List<String> opened;
  late List<String> steps;

  var goals = <GoalBrief>[];
  var status = <GoalStatusLine>[];

  Assistant build() => Assistant(
    model: FakeLocalModel(),
    env: AssistantEnv(
      repo: repo,
      learned: LearnedTemplateStore(MemoryKvStore()),
      registry: ParserRegistry(fallback: GenericParser()),
      navigate: opened.add,
      services: FakeServices(goals: goals, status: status),
      memory: AiMemory(MemoryKvStore()),
    ),
  );

  setUp(() {
    repo = MockPulseRepository(latency: Duration.zero);
    opened = [];
    steps = [];
    goals = [];
    status = [];
  });

  Future<AssistantTurn> ask(String q) async {
    final turn = await build().ask(q, onStep: steps.add);
    // ignore: avoid_print
    print(
      "Q: $q\nA: ${turn.say}${turn.proposals.map((p) => "\n  -> ${p.summary}").join()}\n  steps: $steps",
    );
    expect(turn.say, isNot(contains('could not finish')), reason: q);
    expect(turn.say, isNot(contains('not sure how')), reason: q);
    expect(turn.say, isNot(contains('could not run')), reason: q);
    return turn;
  }

  const questions = <String, List<String>>{
    'How much did I spend on food this month?': ['You spent AED', 'Groceries'],
    'how much did i spend at talabat': ['Talabat', 'payment'],
    'What did I spend this week?': ['You spent AED', 'last 7 days'],
    'what did I spend today': ['You spent AED', 'today'],
    'How much can I spend today?': ['free until month end'],
    'how is my budget doing': ['This month you have spent', 'days left'],
    'which card should I use at carrefour': ['Use ', '% back'],
    'best card for travel': ['Use ', 'travel'],
    'when are my cards due': ['••4821'],
    'show my last payments': ['Your last', 'Talabat'],
    'what is my net worth': ['net worth is AED'],
    'which subscriptions should I look at': ['ubscriptions'],
  };

  for (final e in questions.entries) {
    test('answers "${e.key}" from the numbers, with a step shown', () async {
      final turn = await ask(e.key);
      for (final want in e.value) {
        expect(turn.say, contains(want), reason: '${e.key} -> ${turn.say}');
      }
      expect(turn.proposals, isEmpty);
      expect(steps, isNotEmpty, reason: 'no progress step for ${e.key}');
    });
  }

  test('can I afford an amount: yes, almost or not yet, and a card', () async {
    repo = _SafeRepo(today: 200, available: 3000, daysLeft: 11);
    final yes = await ask('can I afford 150 at carrefour');
    expect(yes.say, startsWith('Yes. AED 150.00 fits'));
    expect(yes.say, contains('Pay with '));
    expect(yes.proposals, isEmpty);

    final almost = await ask('can I spend 1,000 on dining');
    expect(almost.say, startsWith('Almost.'));
    // 2,000 left over the 10 days after today.
    expect(almost.say, contains('about AED 200.00 a day'));
    expect(almost.say, contains('free until month end, 11 days away'));

    final no = await ask('can i afford aed 4,000');
    expect(no.say, startsWith('Not yet. AED 4,000 is more than the AED 3,000'));
  });

  test('a spend that does not fit today says what it does to a goal', () async {
    repo = _SafeRepo(today: 200, available: 3000, daysLeft: 11);
    goals = [const GoalBrief(name: 'Japan trip', monthlyMinor: 100000)];
    final yes = await ask('can I afford 150');
    expect(yes.say, isNot(contains('Japan trip')));

    final almost = await ask('can I spend 1,000');
    expect(almost.say, startsWith('Almost.'));
    expect(
      almost.say,
      endsWith(
        'Taken from your Japan trip savings instead, it would push that '
        'goal back about 4 weeks.',
      ),
    );
  });

  test('the goal delay reads in weeks, then months', () {
    const g = GoalBrief(name: 'Car', monthlyMinor: 100000);
    expect(goalDelayLine(100, g), contains('about a week'));
    expect(goalDelayLine(1000, g), contains('about 4 weeks'));
    expect(goalDelayLine(5000, g), contains('about 5 months'));
  });

  test('how much cashback this month is answered from the cards', () async {
    // The answer-card follow-up chip wording must route by rules too
    // (FakeLocalModel throws if the model is asked).
    final chip = await ask('What is my cashback so far?');
    expect(
      chip.say,
      anyOf(startsWith('You have earned about AED'), startsWith('No cashback')),
    );
    final turn = await ask('how much cashback did I earn this month');
    expect(
      turn.say,
      anyOf(startsWith('You have earned about AED'), startsWith('No cashback')),
    );
    expect(turn.proposals, isEmpty);
    expect(steps, contains('Adding up cashback on your cards'));
  });

  test('the cashback answer: total first, then each card', () async {
    final cards = await repo.myCards();
    CardStanding st(int i, double r) =>
        CardStanding(card: cards[i], spend: 0, share: 0, rewards: r, count: 0);
    expect(
      cashbackAnswer([st(1, 34), st(0, 50.4)]),
      'You have earned about AED 84 back this month: '
      '${cards[0].name} AED 50, ${cards[1].name} AED 34.',
    );
    expect(
      cashbackAnswer([st(0, 12), st(1, 0)]),
      'You have earned about AED 12 back this month, all on ${cards[0].name}.',
    );
    expect(cashbackAnswer([st(0, 0)]), startsWith('No cashback yet'));
  });

  test('how are my goals doing: a line per goal with its pace', () async {
    status = [
      const GoalStatusLine(
        name: 'Japan trip',
        paydown: false,
        currentMinor: 300000,
        targetMinor: 1000000,
        pace: 'onTrack',
        targetDate: CalDate(2027, 6, 1),
      ),
      const GoalStatusLine(
        name: 'FAB card',
        paydown: true,
        currentMinor: 200000,
        targetMinor: 500000,
        pace: 'behind',
        targetDate: CalDate(2027, 3, 1),
        projected: CalDate(2027, 5, 1),
      ),
    ];
    final turn = await ask('how are my goals doing');
    expect(
      turn.say,
      'Japan trip: AED 3,000 of AED 10,000 (30%), on track for 1 Jun 2027.\n'
      'FAB card: AED 2,000 of AED 5,000 paid off (40%), behind; at this pace '
      'it lands 1 May 2027.',
    );
    expect(steps, contains('Checking your goals'));
    expect(turn.proposals, isEmpty);
  });

  test('goals: none yet, and the other paces', () {
    expect(goalsAnswer(const []), startsWith('You have no goals yet.'));
    GoalStatusLine g(String pace, {CalDate? projected}) => GoalStatusLine(
      name: 'Car',
      paydown: false,
      currentMinor: 50000,
      targetMinor: 100000,
      pace: pace,
      projected: projected,
    );
    expect(goalsAnswer([g('done')]), endsWith('(50%), done.'));
    expect(goalsAnswer([g('paused')]), endsWith(', paused.'));
    expect(goalsAnswer([g('noPace')]), endsWith(', no monthly amount yet.'));
    expect(
      goalsAnswer([g('noDeadline', projected: const CalDate(2027, 2, 1))]),
      endsWith(', at this pace done by 1 Feb 2027.'),
    );
    expect(
      goalsAnswer([g('noDeadline')]),
      'Car: AED 500.00 of AED 1,000 (50%).',
    );
  });

  test('not known is never answered as AED 0 (#728)', () async {
    repo = _FixedSafe(
      computeSafeToSpend(
        cash: double.infinity,
        budgetLeft: double.infinity,
        bills: 0,
        cardDues: 0,
        goals: 0,
        daysLeft: 12,
      ),
    );
    for (final question in [
      'how much can I spend today',
      'can I afford 150',
      'when is payday',
    ]) {
      final turn = await ask(question);
      expect(turn.say, contains('bank balance or budget'), reason: question);
      expect(turn.say, isNot(contains('AED 0')), reason: question);
      expect(turn.say, isNot(contains('already take')), reason: question);
      expect(turn.card, isNull);
    }
  });

  test('nothing free: says what used it up, not always bills (#728)', () async {
    repo = _FixedSafe(
      computeSafeToSpend(
        cash: 5000,
        budgetLeft: 0,
        bills: 0,
        cardDues: 0,
        goals: 0,
        daysLeft: 12,
      ),
    );
    final turn = await ask('how much can I spend today');
    expect(turn.say, contains('budget is used up'));
    expect(turn.say, isNot(contains('card dues')));
  });

  test('"1.5k" reads as 1,500', () async {
    repo = _SafeRepo(today: 200, available: 3000, daysLeft: 11);
    final turn = await ask('can I afford 1.5k');
    expect(turn.say, contains('AED 1,500'));
  });

  test(
    'can I afford with no amount is still the safe-to-spend answer',
    () async {
      final turn = await ask('can I afford it');
      expect(turn.say, isNot(startsWith('Yes.')));
    },
  );

  test('who owes me money: the Splits balances, never the model', () async {
    // Release QA 2026-12-09: the model gave up on this after 39 seconds.
    final turn = await ask('who owes me money');
    expect(turn.say, anyOf(contains('owes you AED'), contains('settled')));
    expect(turn.proposals, isEmpty);
    expect(steps, contains('Looking at your splits'));
  });

  test('what do I owe on my cards is still about card dues', () async {
    final turn = await ask('what do i owe on my cards');
    expect(turn.say, isNot(contains('settled')));
    expect(turn.say, isNot(contains('owes you')));
  });

  test('payday questions get the date, the days and what is free', () async {
    for (final q in [
      'when is my next payday',
      'when do i get paid',
      'how many days to payday',
    ]) {
      final turn = await ask(q);
      expect(
        turn.say,
        anyOf(startsWith('Payday is '), contains('by calendar month')),
        reason: q,
      );
      expect(
        turn.say,
        anyOf(contains('free after bills'), contains('already take')),
        reason: q,
      );
      expect(turn.proposals, isEmpty);
    }
    expect(steps, contains('Checking your pay cycle'));
  });

  test(
    'how much do I owe: one total across the cards, then each card',
    () async {
      for (final q in ['how much do i owe', 'what is my total card balance']) {
        final turn = await ask(q);
        expect(turn.say, startsWith('You owe AED'), reason: q);
        expect(turn.say, contains('••4821'), reason: q);
      }
    },
  );

  test('last month is answered for last month, not this month', () async {
    final now = await ask('what did i spend on dining this month');
    final last = await ask('what did i spend on dining last month');
    expect(now.say, contains('this month'));
    expect(last.say, contains('last month'));
    expect(last.say, isNot(contains('this month')));
  });

  test('how much is left in groceries answers for groceries', () async {
    final turn = await ask('how much is left in groceries');
    expect(turn.say, contains('Groceries'));
    expect(turn.say, isNot(contains('free until payday')));
    expect(steps.last, contains('Groceries'));
  });

  test('the category left answer: left and per day, over, or no budget', () {
    expect(
      categoryLeftAnswer('Groceries', planned: 1500, spent: 900, daysLeft: 20),
      'You have AED 600.00 left in Groceries: AED 900.00 of AED 1,500 '
      'spent this month, about AED 30.00 a day for the 20 days left.',
    );
    expect(
      categoryLeftAnswer('Dining', planned: 800, spent: 950, daysLeft: 5),
      'Dining is AED 150.00 over its AED 800.00 budget this month.',
    );
    expect(
      categoryLeftAnswer('Pets', planned: 0, spent: 40, daysLeft: 5),
      startsWith('Pets has no budget yet.'),
    );
  });

  test('what is due this week is a rule answer, never the model', () async {
    for (final q in ['what is due this week', 'what bills are coming up']) {
      final turn = await ask(q);
      expect(turn.say, anyOf(contains('is due'), startsWith('Nothing is due')));
    }
    // The real steps, in order, for each question (#402 transparency).
    expect(steps, [
      'Checking your cards',
      'Checking your subscriptions',
      'Adding up what is due',
      'Checking your cards',
      'Checking your subscriptions',
      'Adding up what is due',
    ]);
  });

  test('the due soon answer: total, then soonest first, in the window', () {
    final now = DateTime(2026, 12, 12, 9);
    final items = <DueItem>[
      (what: 'Netflix', amount: 55, on: DateTime(2026, 12, 18)),
      (what: 'Cashback Card ••0937', amount: 3190, on: DateTime(2026, 12, 12)),
      (what: 'Old', amount: 10, on: DateTime(2026, 12, 10)),
      (what: 'Far', amount: 10, on: DateTime(2027, 1, 20)),
    ];
    expect(
      dueSoonAnswer(items, now, days: 7),
      'AED 3,245 is due this week:\n'
      '12 Dec: Cashback Card ••0937, AED 3,190\n'
      '18 Dec: Netflix, AED 55.00',
    );
    expect(
      dueSoonAnswer(const [], now, days: 14),
      'Nothing is due in the next 14 days.',
    );
  });

  test('compare this month to last month is a rule answer', () async {
    for (final q in [
      'compare this month to last month',
      'am i spending more than last month',
    ]) {
      final turn = await ask(q);
      expect(turn.say, contains('by the same day last month'), reason: q);
      expect(turn.say, contains('Last month came to'), reason: q);
    }
    expect(steps, contains('Comparing this month with last month'));
  });

  test('the month comparison: more, less or about the same', () {
    expect(
      monthCompareAnswer(
        thisMonth: 1200,
        lastToSameDay: 1000,
        lastWhole: 3000,
        days: 12,
      ),
      'In the first 12 days of this month you spent AED 1,200, against '
      'AED 1,000 by the same day last month, AED 200.00 more. Last month '
      'came to AED 3,000 in all.',
    );
    expect(
      monthCompareAnswer(
        thisMonth: 800,
        lastToSameDay: 1000,
        lastWhole: 3000,
        days: 12,
      ),
      contains('AED 200.00 less.'),
    );
    expect(
      monthCompareAnswer(
        thisMonth: 1010,
        lastToSameDay: 1000,
        lastWhole: 3000,
        days: 1,
      ),
      allOf(contains('first day'), contains('about the same.')),
    );
  });

  test('credit utilisation is a rule answer from the card limits', () async {
    for (final q in [
      'what is my credit utilisation',
      'how much of my limits am i using',
    ]) {
      final turn = await ask(q);
      expect(turn.say, startsWith('You are using AED'), reason: q);
      expect(turn.say, contains('••4821'), reason: q);
    }
    expect(steps, contains('Checking your card limits'));
  });

  test('the utilisation answer: total, highest card first, what to pay', () {
    expect(
      utilisationAnswer([
        (what: 'A ••1111', balance: 2000, limit: 10000),
        (what: 'B ••2222', balance: 6000, limit: 10000),
      ]),
      'You are using AED 8,000 of AED 20,000 in limits (40%). Paying '
      'AED 3,000 off B ••2222 would bring it under 30%, a common rule of '
      'thumb for card use.\n'
      'B ••2222: AED 6,000 of AED 10,000 (60%)\n'
      'A ••1111: AED 2,000 of AED 10,000 (20%)',
    );
    expect(
      utilisationAnswer([(what: 'A', balance: 100, limit: 10000)]),
      contains('Every card is under 30%'),
    );
    expect(utilisationAnswer(const []), startsWith('None of your cards'));
  });

  test('any unusual payments is a rule answer, never the model', () async {
    final turn = await ask('any unusual payments');
    expect(
      turn.say,
      anyOf(contains('worth a look'), startsWith('Nothing looks unusual')),
    );
    expect(steps, contains('Looking for unusual payments'));
  });

  test('unusual: a repeated charge and a payment far above the usual', () {
    final now = DateTime(2026, 12, 12, 9);
    final payments = <DueItem>[
      for (var m = 1; m <= 4; m++)
        (what: 'Carrefour', amount: 120, on: DateTime(2026, 8 + m, 3)),
      (what: 'Carrefour', amount: 900, on: DateTime(2026, 12, 5)),
      (what: 'Netflix', amount: 55, on: DateTime(2026, 12, 8, 10)),
      (what: 'NETFLIX', amount: 55, on: DateTime(2026, 12, 9, 9)),
      (what: 'Old double', amount: 20, on: DateTime(2026, 10, 1)),
      (what: 'Old double', amount: 20, on: DateTime(2026, 10, 1)),
    ];
    expect(
      unusualAnswer(payments, now),
      '2 payments in the last 30 days are worth a look:\n'
      'Netflix: AED 55.00 twice, on 8 Dec and 9 Dec. Worth checking it was '
      'not charged twice.\n'
      'Carrefour: AED 900.00 on 5 Dec, against a usual AED 120.00.',
    );
    expect(
      unusualAnswer(payments.take(4).toList(), now),
      startsWith('Nothing looks unusual'),
    );
  });

  test('open Budget opens it', () async {
    final turn = await ask('open budget');
    expect(opened, ['budget']);
    expect(turn.say, contains('Budget'));
  });

  test('show me the cards screen opens Cards', () async {
    await ask('show me the cards screen');
    expect(opened, ['cards']);
  });

  test('add 50 at Carrefour proposes the payment, nothing saved yet', () async {
    final before = (await repo.transactions()).length;
    final turn = await ask('add 50 at Carrefour');
    expect(turn.proposals, hasLength(1));
    expect(turn.proposals.single.summary, contains('50.00'));
    expect(turn.proposals.single.summary, contains('Carrefour'));
    expect((await repo.transactions()).length, before);
    await build().apply(turn.proposals);
    expect((await repo.transactions()).length, before + 1);
  });

  test('I spent 30 on coffee proposes a payment', () async {
    final turn = await ask('I spent 30 on coffee');
    expect(turn.proposals.single.summary, contains('30.00'));
  });

  // Muse #281: currency/date/split used to be parsed then dropped.
  test('foreign currency is never booked as dirhams', () async {
    final turn = await ask('paid 20 dollars at amazon');
    expect(turn.proposals, isEmpty);
    expect(turn.say, contains('USD'));
  });

  test('yesterday + split proposes my share on yesterday', () async {
    final turn = await ask('paid 100 at vox yesterday split with kp');
    expect(turn.proposals, hasLength(1));
    expect(turn.proposals.single.summary, contains('50.00'));
    expect(turn.proposals.single.summary, contains('Split with'));
    await build().apply(turn.proposals);
    final tx = (await repo.transactions()).firstWhere(
      (t) => t.note?.contains('Split with') ?? false,
    );
    expect(tx.amount, 50);
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    expect(tx.date.day, yesterday.day);
    expect(tx.date.month, yesterday.month);
  });

  // Muse #307: saying the card lands the payment on it, not as cash.
  test('paid on my mashreq card proposes it on that card', () async {
    final turn = await ask('paid 45 at costa on my mashreq card');
    expect(turn.proposals, hasLength(1));
    expect(turn.proposals.single.summary, contains('Mashreq'));
    await build().apply(turn.proposals);
    final tx = (await repo.transactions()).firstWhere(
      (t) => t.merchant.contains('Costa'),
    );
    // The person's own Mashreq card in the demo data.
    expect(tx.cardId, 'mashreq-cb');
  });

  test('words-only amount proposes a payment', () async {
    final turn = await ask('add fifty dirhams at carrefour');
    expect(turn.proposals.single.summary, contains('50.00'));
  });

  test('an offer phrased as an add books nothing', () async {
    final turn = await ask('add 100 cashback offer');
    expect(turn.proposals, isEmpty);
  });

  // A loan payment is a real payment; only a loan *offer* is an advert.
  test('paid car loan proposes a payment', () async {
    final turn = await ask('paid 2000 car loan');
    expect(turn.proposals, hasLength(1));
    expect(turn.proposals.single.summary, contains('2000.00'));
  });

  test('a loan offer phrased as an add books nothing', () async {
    final turn = await ask('add 80000 loan offer');
    expect(turn.proposals, isEmpty);
  });

  test(
    'move my last Starbucks payment to Groceries proposes the move',
    () async {
      final turn = await ask('move my last Starbucks payment to groceries');
      expect(turn.proposals.single.summary, contains('Starbucks'));
      expect(turn.proposals.single.summary, contains('Groceries'));
    },
  );

  test('set my groceries budget to 1,500 proposes it', () async {
    final turn = await ask('set my groceries budget to 1,500');
    expect(turn.proposals.single.summary, contains('Groceries'));
    expect(turn.proposals.single.summary, contains('1500'));
  });

  test(
    'add a Pets category and set its budget to 300: two changes that apply',
    () async {
      final turn = await ask('Add a Pets category and set its budget to 300');
      expect(turn.proposals, hasLength(2));
      expect(await build().apply(turn.proposals), 2);
      expect((await repo.categories()).any((c) => c.label == 'Pets'), isTrue);
    },
  );

  test('remember that I get paid on the 25th', () async {
    final turn = await ask('remember that I get paid on the 25th');
    expect(turn.proposals, hasLength(1));
  });

  test('a change to subscriptions is not answered with the list', () async {
    for (final q in [
      'netflix is not a subscription',
      'cancel my spotify subscription',
    ]) {
      final m = FakeLocalModel(['{"say":"Sure."}']);
      final a = Assistant(
        model: m,
        env: AssistantEnv(
          repo: repo,
          learned: LearnedTemplateStore(MemoryKvStore()),
          registry: ParserRegistry(fallback: GenericParser()),
          navigate: opened.add,
          services: FakeServices(),
          memory: AiMemory(MemoryKvStore()),
        ),
      );
      await a.ask(q);
      expect(m.prompts, hasLength(1), reason: q);
    }
  });

  test('should I lower my dining budget: pace and a number', () async {
    final turn = await ask('Should I lower my dining budget?');
    expect(turn.say, contains('At this pace you will spend about'));
    expect(turn.say, contains('budget to'));
    expect(turn.proposals, isEmpty);
  });

  test('why is my spending so high: answered from the numbers', () async {
    final turn = await ask('Why is my spending so high this month?');
    expect(turn.say, contains('This month you have spent'));
    expect(turn.say, contains('Most went to'));
    expect(turn.proposals, isEmpty);
  });

  test('a question never comes back as a change to confirm', () async {
    final m = FakeLocalModel([
      '{"tool":"set_budget","args":{"category":"groceries","amount":100}}',
      '{"say":"Groceries is your biggest category."}',
    ]);
    final a = Assistant(
      model: m,
      env: AssistantEnv(
        repo: repo,
        learned: LearnedTemplateStore(MemoryKvStore()),
        registry: ParserRegistry(fallback: GenericParser()),
        navigate: opened.add,
        services: FakeServices(),
        memory: AiMemory(MemoryKvStore()),
      ),
    );
    final turn = await a.ask('is groceries my biggest category?');
    expect(turn.proposals, isEmpty);
    expect(turn.say, 'Groceries is your biggest category.');
  });

  test('something rules do not know goes to the model', () async {
    final m = FakeLocalModel(['{"say":"Sure."}']);
    final a = Assistant(
      model: m,
      env: AssistantEnv(
        repo: repo,
        learned: LearnedTemplateStore(MemoryKvStore()),
        registry: ParserRegistry(fallback: GenericParser()),
        navigate: opened.add,
        services: FakeServices(),
        memory: AiMemory(MemoryKvStore()),
      ),
    );
    final turn = await a.ask(
      'explain how cashback caps work',
      onStep: steps.add,
    );
    expect(turn.say, 'Sure.');
    expect(m.prompts, hasLength(1));
    expect(steps, contains('Thinking on this phone'));
  });

  test('a model that keeps calling the same tool gets an answer from what it found', () async {
    final m = FakeLocalModel([
      '{"tool":"list_categories","args":{}}',
      '{"tool":"list_categories","args":{}}',
    ]);
    final a = Assistant(
      model: m,
      env: AssistantEnv(
        repo: repo,
        learned: LearnedTemplateStore(MemoryKvStore()),
        registry: ParserRegistry(fallback: GenericParser()),
        navigate: opened.add,
        services: FakeServices(),
        memory: AiMemory(MemoryKvStore()),
      ),
    );
    final turn = await a.ask('tell me about my columns', onStep: steps.add);
    expect(turn.say, startsWith('Here is what I found'));
    expect(turn.say, contains('Groceries'));
    expect(steps, contains('Checking your categories'));
  });

  // Simulator run 3: the model's last look-up was shown as raw
  // "merchant:Carrefour, amount:214.50, ..." lines.
  test('payments the model found read as date, shop and amount', () async {
    final m = FakeLocalModel([
      '{"tool":"search_transactions","args":{"category":"groceries"}}',
      '{"tool":"search_transactions","args":{"category":"groceries"}}',
    ]);
    final a = Assistant(
      model: m,
      env: AssistantEnv(
        repo: repo,
        learned: LearnedTemplateStore(MemoryKvStore()),
        registry: ParserRegistry(fallback: GenericParser()),
        navigate: opened.add,
        services: FakeServices(),
        memory: AiMemory(MemoryKvStore()),
      ),
    );
    final turn = await a.ask('is groceries my biggest category?');
    // ignore: avoid_print
    print(turn.say);
    expect(turn.say, isNot(contains('merchant:')));
    expect(turn.say, isNot(contains('amount:')));
    expect(turn.say, contains('AED'));
  });
}

class _SafeRepo extends MockPulseRepository {
  _SafeRepo({
    required this.today,
    required this.available,
    required this.daysLeft,
  }) : super(latency: Duration.zero);
  final double today, available;
  final int daysLeft;

  @override
  Future<SafeToSpend> safeToSpend() async => SafeToSpend(
    today: today,
    available: available,
    bills: 0,
    cardDues: 0,
    goals: 0,
    daysLeft: daysLeft,
  );
}

class _FixedSafe extends MockPulseRepository {
  _FixedSafe(this.value) : super(latency: Duration.zero);
  final SafeToSpend value;

  @override
  Future<SafeToSpend> safeToSpend() async => value;
}
