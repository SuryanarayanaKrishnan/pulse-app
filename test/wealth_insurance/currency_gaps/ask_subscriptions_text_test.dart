import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/ai/ai_memory.dart';
import 'package:pulse/core/ai/assistant_services.dart';
import 'package:pulse/core/ai/assistant_tools.dart';
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/ai/sms_fallback.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/data/mock_repository.dart';

import '../../ai/assistant_test.dart' show FakeServices;

/// #634: the words of Ask Pulse's subscriptions answer (kept in the chat
/// history and read out by voice) and what the model reads from the tool
/// carry the home currency, like the card and the Subscriptions screen.
/// Synthetic rate: 1 INR = 0.044 AED.
final _book = PriceBook([
  PriceQuote(symbol: 'FX_INR_AED', price: 0.044, fetchedAt: DateTime(2026)),
]);

void main() {
  late FakeServices services;
  setUp(
    () => services = FakeServices()
      ..subs = [
        const SubLine(
          key: 'netflix',
          merchant: 'Netflix',
          cadence: 'monthly',
          amountMinor: 64900,
          nextOn: '2027-01-05',
          flags: ['priceRise'],
        ),
        const SubLine(
          key: 'cloud',
          merchant: 'Example Cloud',
          cadence: 'half_yearly',
          amountMinor: 1234550,
          nextOn: '2027-03-01',
        ),
      ],
  );

  AssistantEnv env(HomeCurrency h) => AssistantEnv(
    repo: MockPulseRepository(latency: Duration.zero),
    learned: LearnedTemplateStore(MemoryKvStore()),
    registry: ParserRegistry(fallback: GenericParser()),
    navigate: (_) {},
    services: services,
    memory: AiMemory(MemoryKvStore()),
    money: HomeMoney(h, _book),
  );

  test('INR home: the sentence says ₹ with Indian grouping', () async {
    final t = await Assistant(
      model: FakeLocalModel(),
      env: env(HomeCurrency.inr),
    ).ask('what are my subscriptions');
    expect(t.say, contains('Netflix ₹649 monthly, next 5 Jan (price went up)'));
    expect(t.say, contains('Example Cloud ₹12,345.50 half yearly, next 1 Mar'));
    expect(t.say, isNot(contains('AED')));
    expect(t.card?.currency, 'INR');
  });

  test('AED home: the sentence says AED', () async {
    final t = await Assistant(
      model: FakeLocalModel(),
      env: env(HomeCurrency.aed),
    ).ask('what are my subscriptions');
    expect(t.say, contains('Netflix AED 649 monthly'));
    expect(t.card?.currency, 'AED');
  });

  test('the model reads the currency beside each amount', () async {
    final m = FakeLocalModel([
      '{"tool":"list_subscriptions","args":{}}',
      '{"say":"ok"}',
    ]);
    await Assistant(model: m, env: env(HomeCurrency.inr)).ask('x');
    expect(m.prompts.last, contains('Netflix 649 INR monthly'));
  });
}
