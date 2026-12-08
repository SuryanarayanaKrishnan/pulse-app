import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/ai/ai_memory.dart';
import 'package:pulse/core/ai/assistant_catalog.dart';
import 'package:pulse/core/ai/assistant_tools.dart';
import 'package:pulse/core/ai/engine/edge_engine.dart';
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/ai/sms_fallback.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/data/mock_repository.dart';

import 'assistant_test.dart' show FakeServices;

/// Tester report 2026-12-06 (#208): Ask Pulse answered "I did not understand
/// that" to "hi" with the model downloaded. Every tool in one prompt was
/// about 6,000 characters (~1,850 tokens) and the model's window is 1,280
/// tokens for prompt and answer together, so the model never saw the end of
/// its instructions. These tests keep every prompt inside the window.
void main() {
  Assistant build(FakeLocalModel m) => Assistant(
    model: m,
    env: AssistantEnv(
      repo: MockPulseRepository(latency: Duration.zero),
      learned: LearnedTemplateStore(MemoryKvStore()),
      registry: ParserRegistry(fallback: GenericParser()),
      navigate: (_) {},
      services: FakeServices(),
      memory: AiMemory(MemoryKvStore()),
    ),
  );

  // Tokens are at least ~3 characters for this text, so this many
  // characters plus the answer fits the model's 1,280-token window.
  final window = EdgeEngine().maxContextTokens;
  final maxPromptTokens = assistantPromptMaxChars ~/ 3;

  test('the budget leaves room for the answer in the model window', () {
    expect(maxPromptTokens + assistantAnswerTokens, lessThanOrEqualTo(window));
  });

  test(
    'all tools together never fit, which is why they are chosen per ask',
    () {
      final all = assistantPrompt('x', const [], tools: assistantTools);
      expect(all.length, lessThanOrEqualTo(assistantPromptMaxChars));
      // Cut down to fit, so not every tool is in it.
      final everyLine = assistantTools
          .map((t) => '- ${t.name}(')
          .every(all.contains);
      expect(everyLine, isFalse);
    },
  );

  const asks = [
    'x',
    'hi',
    'how much did I spend on food this month',
    'move my last Starbucks payment to Eating out',
    'which card should I use at Carrefour',
    'split dinner 300 with Ahmed and Sara',
    'add a Pets category and set its budget to 300',
    'which subscriptions should I look at',
    'plan 200 USD of VOO on the 5th every month',
    'show me the Budget screen',
    'remember that I get paid on the 25th',
    'teach Pulse this bank text: Purchase of AED 50 at LULU card 1234',
  ];

  test('every prompt fits, even with long step results and memory', () {
    final longSteps = [
      for (var i = 0; i < 6; i++) 'list_categories -> ${'Food, ' * 200}',
    ];
    final mem = 'note: ${'paid on the 25th. ' * 60}';
    for (final a in asks) {
      for (final steps in [const <String>[], longSteps]) {
        final p = assistantPrompt(a, steps, memory: mem);
        expect(p.length, lessThanOrEqualTo(assistantPromptMaxChars), reason: a);
        expect(p, contains('Request: '), reason: a);
        expect(p.trimRight(), endsWith('JSON:'), reason: a);
      }
    }
  });

  test('the right tools are offered for common asks', () {
    Set<String> names(String a) => {for (final t in toolsFor(a)) t.name};
    expect(
      names('move my last Starbucks payment to Eating out'),
      contains('move_transaction'),
    );
    expect(
      names('which card should I use at Carrefour'),
      contains('best_card_for'),
    );
    expect(
      names('split dinner 300 with Ahmed and Sara'),
      contains('split_transaction'),
    );
    expect(
      names('add a Pets category and set its budget to 300'),
      containsAll(['create_category', 'set_budget']),
    );
    expect(
      names('which subscriptions should I look at'),
      contains('list_subscriptions'),
    );
    expect(names('show me the Budget screen'), contains('open_screen'));
    expect(names('remember that I get paid on the 25th'), contains('remember'));
    expect(
      names('how much did I spend on food this month'),
      contains('search_transactions'),
    );
    for (final a in asks) {
      expect(
        toolsFor(a).length,
        inInclusiveRange(1, assistantMaxToolsInPrompt),
      );
    }
  });

  test(
    'a tool not offered in the prompt still runs when the model names it',
    () async {
      final m = FakeLocalModel([
        '{"tool":"list_categories","args":{}}',
        '{"say":"done"}',
      ]);
      final turn = await build(m)
          .ask('plan 200 USD of VOO on the 5th every month');
      expect(turn.say, 'done');
      expect(m.prompts.last, contains('list_categories ->'));
    },
  );

  test(
    '"hi" and "hi wassup" get a friendly answer without the model',
    () async {
      for (final a in [
        'hi',
        'hi wassup',
        'Hello!',
        'hey there',
        'thanks',
        'what can you do?',
      ]) {
        final m = FakeLocalModel(); // throws if asked
        final turn = await build(m).ask(a);
        expect(m.prompts, isEmpty, reason: a);
        expect(turn.say, isNot(contains('did not')), reason: a);
        expect(turn.say.length, greaterThan(3), reason: a);
      }
      expect(smallTalkReply('hi move my last payment to food'), isNull);
      expect(smallTalkReply('how much did I spend'), isNull);
    },
  );

  test(
    'a plain-words answer from the model is shown, not a dead end',
    () async {
      final m = FakeLocalModel(['You spent the most on groceries this month.']);
      final turn = await build(m).ask('explain my money habits');
      expect(turn.say, 'You spent the most on groceries this month.');
    },
  );

  test(
    'junk from the model gets a helpful line, never "did not understand"',
    () async {
      final m = FakeLocalModel(['{{{ ]]] 1 2 3']);
      final turn = await build(m).ask('explain my money habits');
      expect(turn.say, isNot(contains('did not understand')));
      expect(turn.say, contains('Try'));
    },
  );
}
