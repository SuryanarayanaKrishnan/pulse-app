// Free questions: which ones count, and that the count is kept (#730).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/ai/ai_providers.dart';
import 'package:pulse/core/ai/ask_history.dart';
import 'package:pulse/core/ai/ask_trial.dart';
import 'package:pulse/core/ai/assistant_mail.dart';
import 'package:pulse/core/ai/assistant_providers.dart';
import 'package:pulse/core/ai/assistant_tools.dart' show rulesOnlyNoAnswer;
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/assistant/ask_start.dart';
import 'package:pulse/features/auth/session.dart';

import 'assistant_test.dart' show FakeServices;

class _NoCards extends MockPulseRepository {
  _NoCards() : super(latency: Duration.zero);
  @override
  Future<List<CreditCard>> myCards() async => const [];
  @override
  Future<List<BestCardPick>> bestCard(SpendCategory c, double amount) async =>
      const [];
}

class _NoMail implements AssistantMail {
  @override
  Future<MailBook> read() async => const MailBook();
}

void main() {
  late MemoryKvStore kv;
  late FakeLocalModel model;
  setUp(() {
    kv = MemoryKvStore();
    model = FakeLocalModel();
  });

  Future<ProviderContainer> app({
    AssistantAccess access = AssistantAccess.needsPlus,
    MockPulseRepository? repo,
    SessionController? session,
  }) async {
    final c = ProviderContainer(
      overrides: [
        repositoryProvider.overrideWithValue(
          repo ?? MockPulseRepository(latency: Duration.zero),
        ),
        kvStoreProvider.overrideWithValue(kv),
        assistantAccessProvider.overrideWithValue(access),
        aiLocalModelProvider.overrideWithValue(model),
        assistantMailProvider.overrideWithValue(_NoMail()),
        assistantServicesProvider.overrideWithValue(FakeServices()),
        sessionProvider.overrideWithValue(
          session ??
              SessionController(
                onboarded: true,
                signedIn: true,
                connected: true,
              ),
        ),
      ],
    );
    addTearDown(c.dispose);
    c.listen(freeAsksLeftProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    return c;
  }

  Future<String> ask(ProviderContainer c, String q) async {
    await c.read(assistantChatProvider.notifier).send(q);
    return c.read(assistantChatProvider).lines.last.text;
  }

  test('three answers, then no more, and a restart keeps the count', () async {
    final c = await app();
    expect(c.read(freeAsksLeftProvider), freeAskQuestions);
    expect(freeAskQuestions, 3);
    for (var i = 1; i <= 3; i++) {
      expect(await ask(c, 'what can I spend today'), contains('AED'));
      expect(c.read(freeAsksLeftProvider), 3 - i);
    }
    final lines = c.read(assistantChatProvider).lines.length;
    await c.read(assistantChatProvider.notifier).send('when is payday');
    expect(c.read(assistantChatProvider).lines, hasLength(lines));
    expect(model.prompts, isEmpty, reason: 'rules only');

    final again = await app();
    expect(again.read(freeAsksLeftProvider), 0);
  });

  test('a question without a useful answer is not counted', () async {
    final c = await app();
    expect(await ask(c, 'write me a poem about camels'), rulesOnlyNoAnswer);
    await ask(c, 'hi');
    await ask(c, 'thanks');
    await ask(c, 'open budget');
    await ask(c, 'how much did I spend at Zzyzx Nowhere');
    expect(c.read(freeAsksLeftProvider), 3);
    expect(model.prompts, isEmpty);

    final empty = await app(repo: _NoCards());
    expect(
      await ask(empty, 'which card should I use for dining'),
      contains('Add your cards first'),
    );
    expect(empty.read(freeAsksLeftProvider), 3);
  });

  test('a stopped question is not counted', () async {
    final c = await app();
    final chat = c.read(assistantChatProvider.notifier);
    final sent = chat.send('what can I spend today');
    chat.cancelAsk();
    await sent;
    expect(c.read(freeAsksLeftProvider), 3);
  });

  test('with the paid plan nothing is counted', () async {
    for (final a in [AssistantAccess.ready, AssistantAccess.needsModel]) {
      final c = await app(access: a);
      await ask(c, 'what can I spend today');
      expect(c.read(freeAsksLeftProvider), 3);
    }
  });

  test('paid, model not there yet: everyday questions still work', () async {
    final c = await app(access: AssistantAccess.needsModel);
    expect(await ask(c, 'what can I spend today'), contains('AED'));
    expect(await ask(c, 'write me a poem'), rulesOnlyNoAnswer);
    expect(model.prompts, isEmpty);
  });

  test('demo: free, not counted, not saved, gone when the demo ends', () async {
    final session = SessionController(
      onboarded: true,
      signedIn: true,
      connected: true,
      demo: true,
    );
    final c = await app(session: session);
    for (var i = 0; i < 5; i++) {
      await ask(c, 'what can I spend today');
    }
    expect(c.read(freeAsksLeftProvider), 3);
    expect(await AskHistory(kv).all(), isEmpty);
    expect(c.read(assistantChatProvider).lines, isNotEmpty);
    session.leaveDemo();
    expect(c.read(assistantChatProvider).lines, isEmpty);
  });

  // People without the plan tap these first.
  test('every suggested question is answered without the model', () async {
    final now = DateTime.now();
    final mock = MockPulseRepository(latency: Duration.zero);
    final cards = await mock.myCards();
    final txs = (await mock.transactionsPage(limit: 100)).items;
    final asks = {
      for (final cs in [const <CreditCard>[], cards.take(1).toList(), cards])
        for (final t in [const <Transaction>[], txs])
          for (final subs in [0, 2])
            for (final p in askTryPrompts(
              AskStartFacts(
                now: now,
                cards: cs,
                transactions: t,
                subscriptions: subs,
              ),
            ))
              p.text,
    };
    expect(asks.length, greaterThan(5));
    for (final card in cards) {
      final name = '${card.issuer} ${card.name}';
      asks
        ..add("What's due on my $name?")
        ..add('How much groceries cashback is left on my $name?');
    }
    final c = await app(access: AssistantAccess.needsModel);
    // Each answer's own follow-ups are tapped next, so they count too.
    final todo = [...asks];
    final seen = <String>{};
    final failed = <String>[];
    while (todo.isNotEmpty) {
      final q = todo.removeLast();
      if (!seen.add(q)) continue;
      if (await ask(c, q) == rulesOnlyNoAnswer) failed.add(q);
      todo.addAll(
        c.read(assistantChatProvider).lines.last.card?.followUps ?? const [],
      );
    }
    expect(failed, isEmpty);
  });
}
