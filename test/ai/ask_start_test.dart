import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/ai/ai_providers.dart';
import 'package:pulse/core/ai/ask_history.dart';
import 'package:pulse/core/ai/ask_trial.dart';
import 'package:pulse/core/ai/assistant_providers.dart';
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/assistant/ask_start.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/plus/plus_screens.dart' show PlusPaywallScreen;

import 'assistant_test.dart' show FakeServices;
import '../support/quick_actions.dart';

/// The Ask Pulse start screen (#500, #499): personal line, headline, the
/// last chat to pick up, questions from the person's own data, the chats
/// list, and the Plus gate left as it was. Synthetic data only.
Future<ProviderContainer> _open(
  WidgetTester t, {
  AssistantAccess access = AssistantAccess.ready,
  MemoryKvStore? kv,
}) async {
  PulseTheme.useGoogleFonts = false;
  // Wide enough that the plain test font does not overflow an answer.
  t.view.physicalSize = const Size(2400, 2556);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(
          MockPulseRepository(latency: Duration.zero),
        ),
        kvStoreProvider.overrideWithValue(kv ?? MemoryKvStore()),
        assistantAccessProvider.overrideWithValue(access),
        aiLocalModelProvider.overrideWithValue(FakeLocalModel(const [])),
        assistantServicesProvider.overrideWithValue(FakeServices()),
        sessionProvider.overrideWith(
          (ref) => SessionController(
            onboarded: true,
            signedIn: true,
            connected: true,
          ),
        ),
      ],
      child: const PulseApp(initialLocation: '/home'),
    ),
  );
  await t.pump(const Duration(milliseconds: 100));
  await t.pump(const Duration(seconds: 2));
  await tapQuickAction(t, 'assistant_button');
  await t.pump(const Duration(milliseconds: 600));
  await t.pump(const Duration(seconds: 1));
  return ProviderScope.containerOf(t.element(find.byType(PulseApp)));
}

Future<void> _settle(WidgetTester t, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 300));
  }
}

AskChatRecord _chat(String id, DateTime at, String q, String a) =>
    AskChatRecord(id: id, at: at, lines: [(true, q), (false, a)]);

CreditCard _card({required DateTime due, double owed = 500}) => CreditCard(
  id: 'synthetic-card',
  issuer: 'Example Bank',
  name: 'Example Cashback',
  last4: '1234',
  network: CardNetwork.visa,
  gradient: const [Color(0xFF123456), Color(0xFF654321)],
  limit: 10000,
  balance: owed,
  dueDate: due,
  minDue: 0,
  rewardsLabel: '',
  rewardPoints: 0,
  rewardValueAed: 0,
  categoryRates: const {},
);

Transaction _tx(String merchant, double amount, DateTime date) => Transaction(
  id: '$merchant-${date.millisecondsSinceEpoch}',
  merchant: merchant,
  amount: amount,
  category: SpendCategory.groceries,
  date: date,
  source: TxSource.values.first,
  cardId: 'c1',
  accountLabel: 'Card',
);

void main() {
  group('start screen states', () {
    testWidgets('no chats: headline, personal line, questions, no resume', (
      t,
    ) async {
      final c = await _open(t);
      expect(find.byKey(const Key('ask_start')), findsOneWidget);
      expect(find.byKey(const Key('ask_headline')), findsOneWidget);
      expect(
        find.bySemanticsLabel('Your money, in plain words.'),
        findsOneWidget,
      );
      final hello = t.widget<Text>(find.byKey(const Key('ask_context_strip')));
      expect(hello.data, startsWith('Hi'));
      expect(find.text('PICK UP WHERE YOU LEFT OFF'), findsNothing);
      expect(find.byKey(const Key('ask_all_chats')), findsNothing);
      expect(find.text('TRY ASKING'), findsOneWidget);
      // The input says it takes a spend too.
      final input = t.widget<TextField>(
        find.byKey(const Key('assistant_input')),
      );
      expect(input.decoration?.hintText, 'Ask, or add a spend');
      // The chats way in is labelled, not a bare icon (#499).
      expect(find.byKey(const Key('assistant_history')), findsOneWidget);
      expect(find.text('Chats'), findsOneWidget);

      // A tap on a question sends it.
      final first = find
          .descendant(
            of: find.byKey(const Key('ask_try_asking')),
            matching: find.byType(InkWell),
          )
          .first;
      await t.tap(first);
      await _settle(t);
      final lines = c.read(assistantChatProvider).lines;
      expect(lines.where((l) => l.mine), hasLength(1));
      expect(find.byKey(const Key('ask_start')), findsNothing);
    });

    testWidgets('one chat: pick up where you left off, all chats list', (
      t,
    ) async {
      final kv = MemoryKvStore();
      await t.runAsync(
        () => AskHistory(kv).add(
          _chat(
            'synthetic-1',
            DateTime.now(),
            "What's due in the next 14 days?",
            '2 payments, both on 17 Dec.',
          ),
        ),
      );
      await _open(t, kv: kv);
      expect(find.text('PICK UP WHERE YOU LEFT OFF'), findsOneWidget);
      expect(find.byKey(const Key('ask_resume_title')), findsOneWidget);
      expect(find.text('2 payments, both on 17 Dec.'), findsOneWidget);
      // The pill counts saved chats.
      expect(
        find.descendant(
          of: find.byKey(const Key('assistant_history')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );

      await t.tap(find.byKey(const Key('ask_all_chats')));
      await _settle(t, 3);
      expect(find.byKey(const Key('ask_chats')), findsOneWidget);
      expect(find.text('TODAY'), findsOneWidget);
      final retention = t.widget<Text>(
        find.byKey(const Key('ask_chats_retention')),
      );
      expect(retention.data, startsWith('1 chat, kept only on this phone'));
      expect(retention.data, contains('12 months'));

      // Swiping asks first; keeping it keeps it.
      await t.drag(
        find.byKey(const Key('assistant_history_synthetic-1')),
        const Offset(-500, 0),
      );
      await _settle(t, 2);
      expect(find.text('Delete this chat?'), findsOneWidget);
      await t.tap(find.byKey(const Key('assistant_history_delete_confirm')));
      await _settle(t, 3);
      expect(
        find.text('No chats yet. Ask something and it is kept here.'),
        findsOneWidget,
      );
      expect(await t.runAsync(() => AskHistory(kv).all()), isEmpty);

      // Back goes to the start screen, now with nothing to pick up.
      await t.tap(find.byKey(const Key('ask_chats_back')));
      await _settle(t, 3);
      expect(find.byKey(const Key('ask_start')), findsOneWidget);
      expect(find.text('PICK UP WHERE YOU LEFT OFF'), findsNothing);
    });

    testWidgets('resume card reopens the chat', (t) async {
      final kv = MemoryKvStore();
      await t.runAsync(
        () => AskHistory(kv)
            .add(_chat('s', DateTime.now(), 'How much cashback?', 'AED 50.')),
      );
      final c = await _open(t, kv: kv);
      await t.tap(find.byKey(const Key('ask_resume_title')));
      await _settle(t, 3);
      expect(c.read(assistantChatProvider).lines.map((l) => l.text), [
        'How much cashback?',
        'AED 50.',
      ]);
      expect(find.byKey(const Key('ask_start')), findsNothing);
    });

    testWidgets('free questions used: Plus gate, no start screen', (t) async {
      await _open(
        t,
        access: AssistantAccess.needsPlus,
        kv: MemoryKvStore()..data[AskTrialController.storageKey] = '3',
      );
      expect(find.byKey(const Key('assistant_needs_plus')), findsOneWidget);
      expect(find.byKey(const Key('ask_start')), findsNothing);
      expect(find.byKey(const Key('assistant_input')), findsNothing);
      expect(find.byKey(const Key('assistant_history')), findsNothing);
      await t.tap(find.text('See Plus'));
      await _settle(t, 4);
      expect(find.byType(PlusPaywallScreen), findsOneWidget);
    });
  });

  testWidgets('an answered chat is saved on this phone straight away', (
    t,
  ) async {
    final kv = MemoryKvStore();
    await _open(t, kv: kv);
    await t.enterText(
      find.byKey(const Key('assistant_input')),
      "What's due in the next 14 days?",
    );
    await t.tap(find.byKey(const Key('assistant_send')));
    await _settle(t);
    final saved = await t.runAsync(() => AskHistory(kv).all());
    expect(saved, hasLength(1));
    expect(saved!.first.title, "What's due in the next 14 days?");
    // A second answer updates the same chat, not a new one.
    await t.enterText(
      find.byKey(const Key('assistant_input')),
      'How much cashback did I earn this month?',
    );
    await t.tap(find.byKey(const Key('assistant_send')));
    await _settle(t);
    final again = await t.runAsync(() => AskHistory(kv).all());
    expect(again, hasLength(1));
    expect(again!.first.lines.where((l) => l.$1), hasLength(2));
  });

  group('built from their own data', () {
    final now = DateTime(2026, 12, 16, 10);

    test('hello line names only the sources Pulse has', () {
      expect(
        askHelloLine(AskStartFacts(now: now)),
        "Hi. Add a card or a spend and I'll answer from your own numbers.",
      );
      expect(
        askHelloLine(
          AskStartFacts(
            now: now,
            firstName: 'Sam',
            cards: [_card(due: now.add(const Duration(days: 20)))],
            transactions: [_tx('Example Mart', 40, now)],
            goals: 1,
            hasPay: true,
          ),
        ),
        "Hi Sam. I've read your pay, cards, spends, bills and goals.",
      );
      expect(
        askHelloLine(
          AskStartFacts(now: now, transactions: [_tx('Example Mart', 40, now)]),
        ),
        "Hi. I've read your spends.",
      );
    });

    test('a fresh install still gets 4 to 6 answerable questions', () {
      final p = askTryPrompts(AskStartFacts(now: now));
      expect(p.length, inInclusiveRange(4, 6));
      expect(p.first.text, "What's due in the next 14 days?");
      expect(p.map((x) => x.text).toSet(), hasLength(p.length));
    });

    test('bills due soon, subscriptions, a big spend, month vs month', () {
      final p = askTryPrompts(
        AskStartFacts(
          now: now,
          cards: [_card(due: now.add(const Duration(days: 2)))],
          subscriptions: 3,
          transactions: [
            _tx('Example Mart', 40, now.subtract(const Duration(days: 1))),
            _tx('Example Electronics', 1240, DateTime(2026, 12, 3)),
            _tx('Example Cafe', 30, DateTime(2026, 11, 12)),
          ],
        ),
      );
      expect(p.length, 6);
      expect(p.first.eyebrow, 'Due in 2 days');
      expect(p[1].text, 'List all my subscriptions');
      expect(p[1].hint, '3 found so far');
      final big = p.firstWhere(
        (x) => x.text == 'Where did my money go this month?',
      );
      expect(big.hint, contains('Example Electronics'));
      expect(big.hint, contains('1,240'));
      expect(
        p.map((x) => x.text),
        contains('How does this month compare to last month?'),
      );
      expect(
        p.map((x) => x.text),
        contains('Is my card best for dining, or should I use another?'),
      );
    });
  });
}
