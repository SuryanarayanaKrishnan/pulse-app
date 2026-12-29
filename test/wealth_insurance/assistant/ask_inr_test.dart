import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/ai/ai_memory.dart';
import 'package:pulse/core/ai/ask_currency.dart';
import 'package:pulse/core/ai/assistant_tools.dart';
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/ai/sms_fallback.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';

import '../../ai/assistant_test.dart' show FakeServices;

/// Ask Pulse in the home currency (#584). Synthetic rates: 1 INR = 0.044
/// AED, 1 USD = 3.6725 AED.
final _book = PriceBook([
  PriceQuote(symbol: 'FX_INR_AED', price: 0.044, fetchedAt: DateTime(2026)),
  PriceQuote(symbol: 'FX_USD_AED', price: 3.6725, fetchedAt: DateTime(2026)),
]);

HomeMoney _home(HomeCurrency h) => HomeMoney(h, _book);

/// Records what a confirmed add booked.
class _Repo extends MockPulseRepository {
  _Repo() : super(latency: Duration.zero);
  final booked = <String>[];

  /// The currency each booked payment was kept in (null: the home one).
  final bookedIn = <String?>[];
  final budgets = <String>[];

  @override
  Future<Transaction> addManualTransaction({
    required String merchant,
    required double amount,
    required SpendCategory category,
    DateTime? date,
    String? note,
    String? accountId,
    String? currency,
  }) async {
    booked.add('$merchant $amount ${category.label} ${note ?? ''}'.trim());
    bookedIn.add(currency);
    return super.addManualTransaction(
      merchant: merchant,
      amount: amount,
      category: category,
      date: date,
      note: note,
      accountId: accountId,
      currency: currency,
    );
  }

  @override
  Future<void> setBudget(SpendCategory category, double monthly) async {
    budgets.add('${category.label} $monthly');
    return super.setBudget(category, monthly);
  }
}

void main() {
  late _Repo repo;

  setUp(() => repo = _Repo());

  AssistantEnv env({HomeMoney? money}) => AssistantEnv(
    repo: repo,
    learned: LearnedTemplateStore(MemoryKvStore()),
    registry: ParserRegistry(fallback: GenericParser()),
    navigate: (_) {},
    services: FakeServices(),
    memory: AiMemory(MemoryKvStore()),
    money: money,
  );

  Future<AssistantTurn> ask(String q, {HomeMoney? money}) async {
    final turn = await Assistant(
      model: FakeLocalModel(),
      env: env(money: money),
    ).ask(q);
    // ignore: avoid_print
    print(
      'Q[${money?.code ?? 'none'}]: $q\nA: ${turn.say}'
      '${turn.proposals.map((p) => '\n  -> ${p.summary}').join()}',
    );
    return turn;
  }

  String one(AssistantTurn t) {
    expect(t.proposals, hasLength(1), reason: t.say);
    return t.proposals.single.summary;
  }

  group('formatting', () {
    test('AED strings are exactly the ones Ask Pulse always printed', () {
      expect(askMoney(1234.5), 'AED 1,235');
      expect(askMoney(45.5), 'AED 45.50');
      expect(askMoney(-12), '-AED 12.00');
      expect(askMinor(124000), 'AED 1,240');
      expect(askMinor(23050), 'AED 230.50');
      expect(askMinor(123456789), 'AED 1,234,567.89');
      expect(askProposalAmount(45, 'AED'), '45.00 AED');
      expect(askProposalWhole(1500, 'AED'), '1500 AED');
    });

    test('INR uses ₹ and lakh grouping', () async {
      await inAskCurrency('INR', () async {
        expect(askMoney(123456), '₹1,23,456');
        expect(askMoney(450.5), '₹450.50');
        expect(askMinor(1234567800), '₹1,23,45,678');
        expect(askMinor(23050), '₹230.50');
        expect(askMinor(-100000), '-₹1,000');
      });
      expect(askProposalAmount(123456, 'INR'), '₹1,23,456.00');
      expect(askProposalWhole(200000, 'INR'), '₹2,00,000');
      // Outside an answer it is AED again.
      expect(askCurrency, 'AED');
    });

    test('lakh and crore read as numbers', () {
      expect(expandIndianUnits('2 lakh'), '200000');
      expect(expandIndianUnits('₹1.5 lakhs rent'), '₹150000 rent');
      expect(expandIndianUnits('3 lac'), '300000');
      expect(expandIndianUnits('1 crore'), '10000000');
      expect(expandIndianUnits('2.25 cr'), '22500000');
      expect(expandIndianUnits('1,50,000'), '1,50,000');
      expect(askPhraseAmount('2 lakh'), 200000);
      expect(askPhraseAmount('1.5k'), 1500);
      expect(askPhraseAmount('1500'), 1500);
      expect(askPhraseAmount('lakh'), isNull);
    });

    test('currency words', () {
      for (final w in ['₹500', 'rs. 500', 'Rs 500', '500 rupees', 'INR 500']) {
        expect(askNamedCurrency(w), 'INR', reason: w);
      }
      for (final w in ['aed 50', '50 dhs', '50 dirhams', 'AED50']) {
        expect(askNamedCurrency(w), w == 'AED50' ? null : 'AED', reason: w);
      }
      expect(askNamedCurrency('USD 20'), 'USD');
      expect(askNamedCurrency(r'$20'), 'USD');
      expect(askNamedCurrency('500 at carrefour'), isNull);
      expect(askNamedCurrency('hrs and rsvp'), isNull);
    });
  });

  group('quick add', () {
    test('AED home: unchanged (no currency, aed, dhs, dirhams)', () async {
      for (final q in [
        'spent 45 at Carrefour',
        'spent aed 45 at Carrefour',
        'spent 45 dhs at Carrefour',
        'spent 45 dirhams at Carrefour',
      ]) {
        final withHome = one(await ask(q, money: _home(HomeCurrency.aed)));
        final without = one(await ask(q));
        expect(withHome, without, reason: q);
        expect(withHome, startsWith('Add 45.00 AED at "Carrefour"'));
      }
    });

    test('INR home: inr, rs, rs., ₹, rupees and lakh book in rupees', () async {
      final cases = {
        'spent ₹450 at Example Cafe': 'Add ₹450.00 at "Example Cafe"',
        'spent rs. 1,200 at Example Mart': 'Add ₹1,200.00 at "Example Mart"',
        'spent rs 1200 at Example Mart': 'Add ₹1,200.00 at "Example Mart"',
        'spent 999 rupees at Example Store': 'Add ₹999.00 at "Example Store"',
        'spent inr 75 at Example Tea': 'Add ₹75.00 at "Example Tea"',
        'spent 300 at Example Bakery': 'Add ₹300.00 at "Example Bakery"',
        'paid 2 lakh rupees at Example Builders':
            'Add ₹2,00,000.00 at "Example Builders"',
        'paid ₹1.5 lakh at Example Builders':
            'Add ₹1,50,000.00 at "Example Builders"',
      };
      for (final e in cases.entries) {
        final s = one(await ask(e.key, money: _home(HomeCurrency.inr)));
        expect(s, startsWith(e.value), reason: e.key);
        expect(s, isNot(contains('AED')), reason: e.key);
        expect(s, isNot(contains('converted')), reason: e.key);
      }
    });

    test('INR home: the confirmed add books the rupee amount', () async {
      final t = await ask(
        'spent ₹450 at Example Cafe',
        money: _home(HomeCurrency.inr),
      );
      await t.proposals.single.apply();
      expect(repo.booked.single, startsWith('Example Cafe 450.0 '));
    });

    // #633 (owner, Dec 23): AED or INR said is kept as said; the proposal
    // shows the home-currency figure beside it before anything is added.
    test(
      'the other of AED and INR is kept as said, both figures shown',
      () async {
        // AED home, rupees said: 1,000 × 0.044 = AED 44.
        final a = await ask(
          'spent ₹1000 at Example Cafe',
          money: _home(HomeCurrency.aed),
        );
        expect(one(a), startsWith('Add ₹1,000.00 at "Example Cafe"'));
        expect(one(a), contains('about 44.00 AED at today\'s rate'));
        await a.proposals.single.apply();
        expect(repo.booked.single, startsWith('Example Cafe 1000.0 '));
        expect(repo.bookedIn.single, 'INR');
        // INR home, dirhams said: 44 / 0.044 = ₹1,000.
        final turn = await ask(
          'spent aed 44 at Example Cafe',
          money: _home(HomeCurrency.inr),
        );
        expect(one(turn), startsWith('Add 44.00 AED at "Example Cafe"'));
        expect(one(turn), contains('about ₹1,000.00 at today\'s rate'));
        await turn.proposals.single.apply();
        expect(repo.booked.last, startsWith('Example Cafe 44.0 '));
        expect(repo.bookedIn.last, 'AED');
      },
    );

    test('any other currency is converted, both figures shown', () async {
      // AED home, dollars said: 20 × 3.6725 = AED 73.45.
      final a = await ask(
        'spent 20 usd at Example Shop',
        money: _home(HomeCurrency.aed),
      );
      expect(one(a), startsWith('Add 73.45 AED at "Example Shop"'));
      expect(one(a), contains('Paid USD 20.00, about 73.45 AED'));
      await a.proposals.single.apply();
      expect(repo.bookedIn.single, isNull);
    });

    test(
      'no rate: still kept as said, never as the same home number',
      () async {
        final t = await ask('spent ₹1000 at Example Cafe');
        expect(one(t), startsWith('Add ₹1,000.00 at "Example Cafe"'));
        expect(one(t), contains('listed but not added into your AED totals'));
        await t.proposals.single.apply();
        expect(repo.bookedIn.single, 'INR');
      },
    );
  });

  group('budgets', () {
    test('INR home: lakh, rs., ₹ and rupees', () async {
      final cases = {
        'set groceries budget to 2 lakh':
            'Set the Groceries budget to ₹2,00,000 a month',
        'set groceries budget to rs. 20,000':
            'Set the Groceries budget to ₹20,000 a month',
        'set my groceries budget to ₹1.5 lakh':
            'Set the Groceries budget to ₹1,50,000 a month',
        'set the budget for groceries to 25000 rupees':
            'Set the Groceries budget to ₹25,000 a month',
        'set groceries budget to inr 30000':
            'Set the Groceries budget to ₹30,000 a month',
      };
      for (final e in cases.entries) {
        final t = await ask(e.key, money: _home(HomeCurrency.inr));
        expect(one(t), e.value, reason: e.key);
      }
      final t = await ask(
        'set groceries budget to 2 lakh',
        money: _home(HomeCurrency.inr),
      );
      await t.proposals.single.apply();
      expect(repo.budgets.single, 'Groceries 200000.0');
    });

    test('AED home: aed, dhs and dirhams, text unchanged', () async {
      for (final q in [
        'set groceries budget to 1500',
        'set groceries budget to aed 1500',
        'set groceries budget to 1500 dhs',
        'set groceries budget to 1,500 dirhams',
      ]) {
        final withHome = one(await ask(q, money: _home(HomeCurrency.aed)));
        expect(withHome, 'Set the Groceries budget to 1500 AED a month');
        expect(one(await ask(q)), withHome, reason: q);
      }
    });

    test('a budget in another currency is not set', () async {
      final t = await ask(
        'set groceries budget to 2 lakh rupees',
        money: _home(HomeCurrency.aed),
      );
      expect(t.proposals, isEmpty);
      expect(t.say, contains('Budgets are kept in AED'));
      final u = await ask(
        'set groceries budget to aed 1500',
        money: _home(HomeCurrency.inr),
      );
      expect(u.proposals, isEmpty);
      expect(u.say, contains('Budgets are kept in INR'));
    });

    test('new category with a budget in lakh', () async {
      final t = await ask(
        'add a Schools category with a budget of 1 lakh',
        money: _home(HomeCurrency.inr),
      );
      expect(t.proposals.map((p) => p.summary), [
        contains('Schools'),
        'Set the Schools budget to ₹1,00,000 a month',
      ]);
    });
  });

  group('replies', () {
    // Asks answered from totals: with AED home the text is identical to an
    // env with no home currency at all (how every existing test runs).
    const asks = [
      'How much can I spend today?',
      'how is my budget doing',
      'How much did I spend on food this month?',
      'what is my net worth',
      'can i afford 800 at ikea',
      'how much is left in groceries',
      'how does this month compare to last month',
    ];

    test('AED home: identical text and cards', () async {
      for (final q in asks) {
        final a = await ask(q, money: _home(HomeCurrency.aed));
        final b = await ask(q);
        expect(a.say, b.say, reason: q);
        expect(a.card?.currency ?? 'AED', 'AED', reason: q);
        expect(a.card?.totalMinor, b.card?.totalMinor, reason: q);
      }
    });

    test('INR home: totals in ₹, never AED', () async {
      for (final q in asks) {
        final t = await ask(q, money: _home(HomeCurrency.inr));
        expect(t.say, contains('₹'), reason: q);
        // Afford names a card; card rewards stay in AED, the card's own.
        if (!q.startsWith('can i afford')) {
          expect(t.say, isNot(contains('AED')), reason: q);
        }
        if (t.card != null) expect(t.card!.currency, 'INR', reason: q);
      }
    });

    test(
      'INR home: split balances stay in the group currency (#632)',
      () async {
        // The demo groups were made before #632, so they stay AED groups.
        final t = await ask(
          'who owes me money',
          money: _home(HomeCurrency.inr),
        );
        expect(t.say, contains('AED'));
        expect(t.say, isNot(contains('₹')));
        final a = await ask(
          'who owes me money',
          money: _home(HomeCurrency.aed),
        );
        expect(t.say, a.say);
      },
    );

    test('INR home: card balances stay in AED, the cards\' currency', () async {
      final t = await ask(
        'what do i owe on my cards',
        money: _home(HomeCurrency.inr),
      );
      expect(t.say, contains('AED'));
      expect(t.say, isNot(contains('₹')));
      expect(t.card?.currency ?? 'AED', 'AED');
    });

    test('INR home: one payment shows in its own currency', () async {
      final t = await ask('my recent payments', money: _home(HomeCurrency.inr));
      // The mock ledger is in dirhams: each payment keeps AED, as charged.
      expect(t.say, contains('AED'));
    });

    test('the prompt names the home currency only when it is not AED', () {
      final aed = assistantPrompt('add 50 lunch', const []);
      expect(assistantPrompt('add 50 lunch', const [], currency: 'AED'), aed);
      expect(aed, isNot(contains('home currency')));
      final inr = assistantPrompt('add 50 lunch', const [], currency: 'INR');
      expect(inr, contains('Amounts are in INR (the home currency)'));
      expect(inr.length, lessThanOrEqualTo(assistantPromptMaxChars));
    });

    test('model-made proposals use the home currency too', () async {
      final model = FakeLocalModel([
        '{"tool":"set_budget","args":{"category":"Groceries","monthly":200000}}',
        '{"say":"ok"}',
      ]);
      final t = await Assistant(
        model: model,
        env: env(money: _home(HomeCurrency.inr)),
      ).ask('please make groceries two hundred thousand monthly');
      expect(
        t.proposals.single.summary,
        'Set the Groceries budget to ₹2,00,000 a month',
      );
      expect(model.prompts.first, contains('Amounts are in INR'));
    });
  });
}
