import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/ai/ask_history.dart';
import 'package:pulse/core/ai/assistant_providers.dart';
import 'package:pulse/core/ai/assistant_quick.dart' show dueSoonCard;
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';

import '../support/quick_actions.dart';

/// Widget proof for the #402 remainder surfaces that only had unit tests:
/// Ask home, grouped/searchable history, the live checklist with Stop,
/// the structured answer card's filters, and the correction chip on a
/// plain answer. Synthetic data only.
class _PresetChat extends AssistantChatController {
  _PresetChat(this.preset);
  final AssistantChat preset;
  @override
  AssistantChat build() => preset;
}

Future<void> _open(
  WidgetTester t, {
  MemoryKvStore? kv,
  AssistantChat? preset,
}) async {
  PulseTheme.useGoogleFonts = false;
  t.view.physicalSize = const Size(1170, 2532);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(
          MockPulseRepository(latency: Duration.zero),
        ),
        kvStoreProvider.overrideWithValue(kv ?? MemoryKvStore()),
        assistantAccessProvider.overrideWithValue(AssistantAccess.ready),
        if (preset != null)
          assistantChatProvider.overrideWith(() => _PresetChat(preset)),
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
}

void main() {
  testWidgets('Ask home: greeting, try-asking prompts, trust copy', (t) async {
    await _open(t);
    expect(find.text('TRY ASKING'), findsOneWidget);
    // First prompt (#427): a personal hero when a bill is due within a
    // week or a cap is nearly hit (the mock household usually has one,
    // depending on the date), otherwise the generic due prompt. Exactly
    // one of the two, never both and never neither.
    final hero = find.byKey(const Key('ask_contextual_prompt'));
    final generic = find.text("What's due in the next 14 days?");
    expect(
      hero.evaluate().length + generic.evaluate().length,
      1,
      reason: 'one first prompt: contextual hero or generic, not both',
    );
    // Dining prompt is personalised with the owned-card count when the
    // person has cards (Ask polish), generic otherwise. Exactly one.
    final diningGeneric = find.text('Which card should I use for dining?');
    final diningPersonal = find.textContaining('best for dining');
    expect(
      diningGeneric.evaluate().length + diningPersonal.evaluate().length,
      1,
      reason: 'one dining prompt: personalised or generic, not both',
    );
    // Header says where it runs (the longer footer copy is below the
    // fold).
    expect(find.text('ON THIS PHONE'), findsOneWidget);
    expect(find.byKey(const Key('assistant_input')), findsOneWidget);
  });

  testWidgets('Ask home picks up the last chat; history groups + searches', (
    t,
  ) async {
    final kv = MemoryKvStore();
    final h = AskHistory(kv);
    await h.add(
      AskChatRecord(
        id: 'synthetic-today',
        at: DateTime.now(),
        lines: const [
          (true, 'What is due this week?'),
          (false, 'AED 399 is due.'),
        ],
      ),
    );
    await h.add(
      AskChatRecord(
        id: 'synthetic-yesterday',
        at: DateTime.now().subtract(const Duration(days: 1)),
        lines: const [(true, 'How much cashback?'), (false, 'AED 50.')],
      ),
    );
    await _open(t, kv: kv);
    expect(find.text('PICK UP WHERE YOU LEFT OFF'), findsOneWidget);
    expect(find.text('What is due this week?'), findsWidgets);

    await t.tap(find.byKey(const Key('assistant_history')));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('ask_chats')), findsOneWidget);
    expect(find.text('Chats'), findsOneWidget);
    expect(find.text('TODAY'), findsOneWidget);
    expect(find.text('YESTERDAY'), findsOneWidget);
    expect(
      find.textContaining('stays for 12 months after you last use it'),
      findsOneWidget,
    );

    await t.enterText(
      find.byKey(const Key('assistant_history_search')),
      'cashback',
    );
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('How much cashback?'), findsOneWidget);
    expect(find.text('What is due this week?'), findsNothing);
  });

  testWidgets('live checklist ticks real steps and Stop cancels', (t) async {
    await _open(
      t,
      preset: const AssistantChat(
        lines: [ChatLine.me('What is due this week?')],
        busy: true,
        step: 'Adding up what is due',
        stepsDone: ['Checking your cards', 'Checking your subscriptions'],
      ),
    );
    expect(find.text('Checking your cards'), findsOneWidget);
    expect(find.text('Checking your subscriptions'), findsOneWidget);
    expect(find.text('Adding up what is due…'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsNWidgets(2));

    await t.tap(find.text('Stop'));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Stopped. Nothing changed.'), findsOneWidget);
  });

  testWidgets('answer card filter narrows rows; correction chip present', (
    t,
  ) async {
    final now = DateTime.now();
    final card = dueSoonCard(
      [
        (what: 'Streamly', amount: 59, on: now.add(const Duration(days: 2))),
        (what: 'Musicly', amount: 25, on: now.add(const Duration(days: 12))),
      ],
      now,
      days: 14,
    )!;
    await _open(
      t,
      preset: AssistantChat(
        lines: [
          const ChatLine.me('What is due in the next 14 days?'),
          ChatLine.bot('AED 84 is due.', const [], card, const [
            'Checking your cards',
            'Adding up what is due',
          ], const Duration(milliseconds: 900)),
        ],
      ),
    );
    expect(find.byKey(const Key('assistant_answer_card')), findsOneWidget);
    expect(find.text('Streamly'), findsOneWidget);
    expect(find.text('Musicly'), findsOneWidget);
    expect(find.text('That’s not right'), findsOneWidget);

    await t.ensureVisible(find.text('Due this week 1'));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Due this week 1'));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Streamly'), findsOneWidget);
    expect(find.text('Musicly'), findsNothing);
  });

  testWidgets('plain answer shows How I worked + correction chip', (t) async {
    await _open(
      t,
      preset: const AssistantChat(
        lines: [
          ChatLine.me('How much cashback did I earn?'),
          ChatLine.bot(
            'You have earned about AED 50 back this month.',
            [],
            null,
            ['Adding up cashback on your cards'],
            Duration(milliseconds: 800),
          ),
        ],
      ),
    );
    expect(find.text('How I worked this out'), findsOneWidget);
    expect(find.text('That’s not right'), findsOneWidget);
    await t.tap(find.text('That’s not right'));
    await t.pump(const Duration(milliseconds: 300));
    final input = t.widget<TextField>(find.byKey(const Key('assistant_input')));
    expect(input.controller!.text, 'That is not right: ');
  });
}
