import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/ai/ai_memory.dart';
import 'package:pulse/core/ai/assistant_mail.dart';
import 'package:pulse/core/ai/assistant_mail_answers.dart';
import 'package:pulse/core/ai/assistant_tools.dart';
import 'package:pulse/core/ai/assistant_wealth.dart';
import 'package:pulse/core/ai/assistant_wealth_providers.dart';
import 'package:pulse/core/ai/ask_currency.dart';
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/ai/sms_fallback.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/core/engine/receipts/mail_renewals.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/local/holding_store.dart';
import 'package:pulse/data/local/insurance_store.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/features/assistant/ask_start.dart';

import '../../ai/assistant_test.dart' show FakeServices;

/// Wealth and insurance questions in Ask Pulse (#584), from synthetic
/// holdings: the edges the journey test does not reach.
final _book = PriceBook([
  PriceQuote(symbol: 'FX_INR_AED', price: 0.044, fetchedAt: DateTime(2026)),
]);

// 22 Dec 2026, 10:00 in Dubai.
final _now = DateTime.utc(2026, 12, 22, 6);

class _Wealth implements AssistantWealth {
  _Wealth(this.items);
  final List<WealthLine> items;
  CalDate? askedFor;

  @override
  Future<List<WealthLine>> lines(CalDate today) async {
    askedFor = today;
    return items;
  }
}

void main() {
  AssistantEnv env(_Wealth? w, {HomeCurrency home = HomeCurrency.aed}) =>
      AssistantEnv(
        repo: MockPulseRepository(latency: Duration.zero),
        learned: LearnedTemplateStore(MemoryKvStore()),
        registry: ParserRegistry(fallback: GenericParser()),
        navigate: (_) {},
        services: FakeServices(),
        memory: AiMemory(MemoryKvStore()),
        money: HomeMoney(home, _book),
        wealth: w,
      );

  Future<String> ask(
    String q,
    _Wealth? w, {
    HomeCurrency home = HomeCurrency.aed,
  }) async {
    final model = FakeLocalModel(['{"say":"model"}']);
    final t = await Assistant(
      model: model,
      env: env(w, home: home),
    ).ask(q, now: _now);
    // ignore: avoid_print
    print('Q: $q\nA: ${t.say}');
    expect(t.proposals, isEmpty, reason: 'read only: $q');
    return t.say;
  }

  const fdA = WealthLine(
    kind: WealthKind.deposit,
    name: 'Example Bank fixed deposit',
    currency: 'AED',
    valueMinor: 10250000,
    maturesOn: CalDate(2027, 3, 1),
    maturityMinor: 10400000,
  );
  const fdB = WealthLine(
    kind: WealthKind.deposit,
    name: 'Example India Bank fixed deposit',
    currency: 'INR',
    valueMinor: 52000000,
    maturesOn: CalDate(2027, 1, 15),
    maturityMinor: 53500000,
  );
  const fdOld = WealthLine(
    kind: WealthKind.deposit,
    name: 'Old Bank fixed deposit',
    currency: 'AED',
    valueMinor: 5000000,
    maturesOn: CalDate(2026, 12, 1),
    maturityMinor: 5100000,
  );

  group('which questions are wealth questions', () {
    test('asks it answers', () {
      for (final q in [
        'when does my fd mature',
        'when do my fixed deposits mature',
        'how much is my car worth',
        'what is my car worth',
        'when is my health insurance renewal',
        'when does my car insurance renew',
        'when does my ppf mature',
        'when does my bond mature',
        'show my fds',
      ]) {
        expect(isWealthAsk(q), isTrue, reason: q);
      }
    });

    test('asks it leaves alone', () {
      for (final q in [
        'how much did i spend on my car',
        'how much did i spend on insurance this month',
        'add a fixed deposit',
        'delete my car',
        'update my health insurance renewal date',
        'what is due this week',
        'what is my net worth',
        'which card should i use at carrefour',
        'open your privacy policy',
        'how much did i spend on fuel for the car',
      ]) {
        expect(isWealthAsk(q), isFalse, reason: q);
      }
    });
  });

  group('deposits', () {
    test(
      'soonest first, matured ones last with the question to answer',
      () async {
        final w = _Wealth([fdA, fdOld, fdB]);
        final say = await ask('when do my FDs mature?', w);
        expect(w.askedFor, const CalDate(2026, 12, 22));
        final lines = say.split('\n');
        expect(
          lines.first,
          'You have 3 fixed deposits. The next one to mature:',
        );
        expect(
          lines[1],
          'Example India Bank fixed deposit matures on 15 Jan 2027, in 24 '
          'days, paying about ₹5,35,000 (about AED 23,540).',
        );
        expect(
          lines[2],
          'Example Bank fixed deposit matures on 1 Mar 2027, in 69 days, '
          'paying about AED 104,000.',
        );
        expect(
          lines[3],
          startsWith('Old Bank fixed deposit matured on 1 Dec 2026'),
        );
        expect(lines[3], contains('Renewed or paid out?'));
      },
    );

    test('with home INR the AED deposit shows rupees after it', () async {
      final say = await ask(
        'when does my fd mature',
        _Wealth([fdA]),
        home: HomeCurrency.inr,
      );
      expect(
        say,
        'Your Example Bank fixed deposit matures on 1 Mar 2027, in 69 days, '
        'paying about AED 104,000 (about ₹23,63,636).',
      );
    });

    test('what they are worth: a total in the home currency', () async {
      final say = await ask(
        'how much are my fixed deposits worth',
        _Wealth([fdA, fdB]),
        home: HomeCurrency.inr,
      );
      // 1,02,500 AED / 0.044 = ₹23,29,545; plus ₹5,20,000.
      expect(
        say,
        startsWith('Your fixed deposits are worth about ₹28,49,545 today'),
      );
      expect(say, contains('Example India Bank fixed deposit ₹5,20,000'));
    });

    test('none saved: says how to add one', () async {
      final say = await ask('when does my fd mature', _Wealth([]));
      expect(say, contains('no fixed deposits saved'));
    });
  });

  group('cars', () {
    test('no purchase details: the value alone', () async {
      final say = await ask(
        'how much is my car worth',
        _Wealth([
          const WealthLine(
            kind: WealthKind.car,
            name: 'Example Hatch',
            currency: 'AED',
            valueMinor: 4567890,
          ),
        ]),
      );
      expect(
        say,
        startsWith('Your Example Hatch is worth about AED 45,679 today.'),
      );
    });

    test('two vehicles, each with its own figure', () async {
      final say = await ask(
        'what are my cars worth',
        _Wealth([
          const WealthLine(
            kind: WealthKind.car,
            name: 'Car one',
            currency: 'AED',
            valueMinor: 5000000,
          ),
          const WealthLine(
            kind: WealthKind.car,
            name: 'Bike two',
            currency: 'INR',
            valueMinor: 9000000,
          ),
        ]),
      );
      expect(say, contains('You have 2 vehicles:'));
      expect(say, contains('Car one is worth about AED 50,000 today'));
      expect(
        say,
        contains('Bike two is worth about ₹90,000 (about AED 3,960) today'),
      );
    });

    test('none saved', () async {
      final say = await ask('how much is my car worth', _Wealth([]));
      expect(say, contains('no car saved'));
    });
  });

  group('insurance', () {
    const health = WealthLine(
      kind: WealthKind.policy,
      name: 'Example Health Gold',
      currency: 'AED',
      renewsOn: CalDate(2027, 2, 1),
      premiumMinor: 35000,
      premiumPerYear: 12,
      policyKind: 'health',
    );
    const term = WealthLine(
      kind: WealthKind.policy,
      name: 'Example Life Term',
      currency: 'INR',
      policyKind: 'life_term',
      premiumMinor: 1500000,
      premiumPerYear: 1,
    );

    test('monthly premium reads "a month"', () async {
      final say = await ask(
        'when is my health insurance renewal',
        _Wealth([health, term]),
      );
      expect(
        say,
        'Your health insurance: Example Health Gold renews on 1 Feb 2027, in '
        '41 days. Premium AED 350 a month.',
      );
    });

    test('no renewal date saved: says so and how to fix it', () async {
      final say = await ask(
        'when does my life insurance renew',
        _Wealth([health, term]),
      );
      expect(say, contains('Example Life Term has no renewal date saved'));
      expect(say, contains('Add the date on the policy in Wealth'));
      // Its own currency first, then the home currency.
      expect(
        say,
        'Your life insurance: Example Life Term has no renewal date saved. '
        'Premium ₹15,000 (about AED 660) a year. Add the date on the policy '
        'in Wealth and I will remind you.',
      );
    });

    test('a kind not held', () async {
      final say = await ask(
        'when is my travel insurance renewal',
        _Wealth([health]),
      );
      expect(say, contains('no travel insurance saved'));
    });

    test('a renewal already past says it was due', () async {
      final say = await ask(
        'when is my health insurance renewal',
        _Wealth([
          const WealthLine(
            kind: WealthKind.policy,
            name: 'Lapsed Health',
            currency: 'AED',
            renewsOn: CalDate(2026, 12, 10),
            policyKind: 'health',
          ),
        ]),
      );
      expect(
        say,
        contains('Lapsed Health was due to renew on 10 Dec 2026, 12 days ago'),
      );
    });
  });

  test('without a wealth reader the question goes on as before', () async {
    final model = FakeLocalModel(['{"say":"model answer"}']);
    final t = await Assistant(
      model: model,
      env: env(null),
    ).ask('when does my fd mature', now: _now);
    expect(t.say, 'model answer');
  });

  test('the store reader: values from the engine, names people know', () async {
    final holdings = MemoryHoldingStore();
    final insurance = MemoryInsuranceStore();
    await holdings.saveHolding(
      ManualHolding(
        id: 'fd1',
        kind: DepositMeta.kind,
        name: 'Example Bank',
        currency: 'AED',
        meta: const DepositMeta(
          bank: 'Example Bank',
          principalMinor: 10000000,
          rateBps: 500,
          startOn: CalDate(2026, 3, 1),
          maturesOn: CalDate(2027, 3, 1),
        ).toJson(),
      ),
    );
    await holdings.saveHolding(
      ManualHolding(
        id: 'ppf1',
        kind: RetirementMeta.kind,
        name: '',
        currency: 'INR',
        meta: const RetirementMeta(
          scheme: RetirementScheme.ppf,
          openedOn: CalDate(2020, 6, 10),
          balanceMinor: 1000000,
          balanceOn: CalDate(2026, 4, 1),
        ).toJson(),
      ),
    );
    await insurance.savePolicy(
      const InsurancePolicy(
        id: 'p1',
        kind: PolicyKind.lifeSavings,
        insurer: 'Example Life',
        planName: 'Saver',
        cashValueMinor: 250000,
        maturesOn: CalDate(2035, 1, 1),
      ),
    );
    final lines = await StoreAssistantWealth(
      holdings: holdings,
      insurance: insurance,
    ).lines(const CalDate(2026, 12, 22));
    final fd = lines.singleWhere((l) => l.kind == WealthKind.deposit);
    expect(fd.name, 'Example Bank fixed deposit');
    expect(fd.maturesOn, const CalDate(2027, 3, 1));
    expect(fd.maturityMinor, greaterThan(10000000));
    final ppf = lines.singleWhere((l) => l.kind == WealthKind.retirement);
    expect(ppf.name, 'PPF');
    expect(ppf.scheme, 'ppf');
    expect(ppf.maturesOn, const CalDate(2036, 4, 1));
    final pol = lines.singleWhere((l) => l.kind == WealthKind.policy);
    expect(pol.name, 'Example Life Saver');
    expect(pol.valueMinor, 250000);
    expect(pol.policyKind, 'life_savings');
  });

  group('start screen and mail in the home currency', () {
    Transaction tx(double amount) => Transaction(
      id: 't1',
      merchant: 'Example Mart',
      amount: amount,
      category: SpendCategory.groceries,
      date: DateTime(2026, 12, 20),
      source: TxSource.values.first,
      cardId: 'c1',
      accountLabel: 'Card',
      currency: 'INR',
      homeCurrency: 'INR',
    );

    test('INR: the biggest spend and the example read in rupees', () {
      final p = askTryPrompts(
        AskStartFacts(
          now: DateTime(2026, 12, 22),
          transactions: [tx(123456)],
          currency: 'INR',
        ),
      );
      expect(
        p.map((x) => x.hint).whereType<String>(),
        contains('Biggest so far: Example Mart, ₹1,23,456'),
      );
      expect(askSpendExample('INR'), '₹450 lunch');
      expect(askSpendExample('AED'), 'AED 45 lunch');
    });

    test(
      'INR: renewal emails in their own currency, totals in rupees',
      () async {
        final book = MailBook(
          mailboxConnected: true,
          renewals: [
            MailRenewal(
              merchant: 'Example Stream',
              dueOn: DateTime(2027, 1, 3),
              messageId: 'm1',
              seenOn: DateTime(2026, 12, 20),
              amountMinor: 64900,
              currency: 'INR',
            ),
            MailRenewal(
              merchant: 'Example Cloud',
              dueOn: DateTime(2027, 1, 9),
              messageId: 'm2',
              seenOn: DateTime(2026, 12, 20),
              amountMinor: 4400,
              currency: 'AED',
            ),
          ],
        );
        final t = await inAskCurrency(
          'INR',
          () => receiptsAnswer(
            book,
            recent: (_) async => const [],
            now: _now,
            money: HomeMoney(HomeCurrency.inr, _book),
          ),
        );
        expect(t.say, contains('Example Stream on 3 Jan (₹649)'));
        expect(t.say, contains('Example Cloud on 9 Jan (AED 44)'));
        expect(t.card!.currency, 'INR');
        // ₹649 + AED 44 / 0.044 = ₹649 + ₹1,000.
        expect(t.card!.totalMinor, 64900 + 100000);
      },
    );
  });
}
