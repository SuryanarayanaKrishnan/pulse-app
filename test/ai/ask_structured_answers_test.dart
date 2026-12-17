import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/ai/ai_memory.dart';
import 'package:pulse/core/ai/answer_card.dart';
import 'package:pulse/core/ai/assistant_tools.dart';
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/ai/sms_fallback.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/data/mock_repository.dart';

import 'assistant_test.dart' show FakeServices;

/// #501 / #503: the common Ask Pulse questions come back as structured
/// answers (typed AnswerCard), answered by rules from the records, with the
/// plain sentence kept as the fallback. The card's numbers are the
/// sentence's numbers. Synthetic demo data only; the model is never asked.
void main() {
  late MockPulseRepository repo;

  Future<AssistantTurn> ask(String q) => Assistant(
    model: FakeLocalModel(),
    env: AssistantEnv(
      repo: repo,
      learned: LearnedTemplateStore(MemoryKvStore()),
      registry: ParserRegistry(fallback: GenericParser()),
      navigate: (_) {},
      services: FakeServices(),
      memory: AiMemory(MemoryKvStore()),
    ),
  ).ask(q);

  setUp(() => repo = MockPulseRepository(latency: Duration.zero));

  const kinds = <String, AnswerKind>{
    'Which subscriptions should I look at?': AnswerKind.subscriptions,
    'How much did I spend on food this month?': AnswerKind.payments,
    'how much did i spend at talabat': AnswerKind.payments,
    'What did I spend this week?': AnswerKind.payments,
    'where is my money going': AnswerKind.spend,
    'how is my budget doing': AnswerKind.spend,
    'compare this month to last month': AnswerKind.compare,
    'can I afford 150 at carrefour': AnswerKind.afford,
    'How much can I spend today?': AnswerKind.safeToSpend,
    'what do I owe on my cards': AnswerKind.balances,
    'when did I last pay talabat': AnswerKind.transaction,
    'show my last payments': AnswerKind.payments,
    'How much cashback did I earn this month?': AnswerKind.cashback,
    'which card should I use for dining': AnswerKind.bestCard,
  };

  for (final e in kinds.entries) {
    test('"${e.key}" is a structured ${e.value.name} answer', () async {
      final turn = await ask(e.key);
      final card = turn.card;
      expect(card, isNotNull, reason: '${e.key} -> ${turn.say}');
      expect(card!.kind, e.value);
      expect(card.leadParts.any((p) => p.bold), isTrue);
      expect(card.workings, isNotEmpty);
      expect(card.followUps.length, inInclusiveRange(1, 3));
      expect(turn.say, isNotEmpty, reason: 'text stays as the fallback');
      expect(turn.proposals, isEmpty);
    });
  }

  test('the due list and its sentence agree to the fils', () async {
    final turn = await ask("What's due in the next 14 days?");
    final card = turn.card;
    if (card == null) {
      expect(turn.say, startsWith('Nothing is due'));
      return;
    }
    expect(card.kind, AnswerKind.due);
    expect(card.listTitle, 'Coming up');
    final said = RegExp(r'^AED ([\d,]+(?:\.\d+)?)').firstMatch(turn.say)!;
    expect(
      card.totalMinor,
      (double.parse(said[1]!.replaceAll(',', '')) * 100).round(),
    );
  });

  test('a shop with no payments stays a plain answer', () async {
    final turn = await ask('when did I last pay examplezzz');
    expect(turn.card, isNull);
    expect(turn.say, contains('no payment at "examplezzz"'));
  });

  test('payments at a shop: the card total is the sentence total', () async {
    final turn = await ask('how much did i spend at talabat');
    final card = turn.card!;
    final said = RegExp(r'AED ([\d,]+(?:\.\d+)?)').firstMatch(turn.say)!;
    final minor = (double.parse(said[1]!.replaceAll(',', '')) * 100).round();
    expect(card.totalMinor, minor);
  });
}
