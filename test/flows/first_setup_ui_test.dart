import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/capture_source.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/capture/capture_guide_screen.dart'
    show guideDoneKey;
import 'package:pulse/features/onboarding/setup_steps.dart';
import 'package:pulse/features/voice/voice_recognizer.dart';

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;
import '../support/quick_actions.dart';

/// The first thing a new person does: one setup list, history first (#426:
/// past months, cards, salary and payday, budget and categories, Apple Pay
/// taps, bank texts, voice), each
/// skippable, resumable from Home until done. Driven through the real screens
/// on the real on-device repository; only the microphone is a fake.
void main() {
  late FakeVoiceRecognizer mic;

  Future<(QaApp, SessionController)> open(
    WidgetTester tester, {
    bool iphone = true,
  }) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 7, 19);
    addTearDown(() => AppClock.source = prev);
    mic = FakeVoiceRecognizer();
    // A new person who just finished the intro: setup is next.
    final session = SessionController(
      onboarded: true,
      requireSignIn: false,
      store: MemoryKvStore(),
    );
    final app = await launchApp(
      tester,
      data: QaData.empty,
      session: session,
      location: '/connect',
      overrides: [
        voiceRecognizerProvider.overrideWithValue(mic),
        iosCaptureProvider.overrideWithValue(iphone),
      ],
    );
    return (app, session);
  }

  Future<void> tapKey(QaApp app, String key, {int settle = 8}) async {
    final f = find.byKey(Key(key));
    await app.tester.ensureVisible(f);
    await app.settle(2);
    await app.tester.tap(f);
    await app.settle(settle);
  }

  String count() =>
      (find.byKey(const Key('setup-count')).evaluate().single.widget as Text)
          .data!;

  testWidgets(
    'iPhone: the whole setup, in order, ends on Home with no card left',
    (tester) async {
      final (app, session) = await open(tester);
      await qaGuard(app, () async {
        expect(find.text('Set up Pulse'), findsOneWidget);
        expect(count(), '0 of 7 done');
        // 1. Past months first (#426/#430): instant result before
        // form-filling. Here: start fresh, so it is skipped and cards
        // are next.
        expect(find.text('Start: See your last month'), findsOneWidget);
        await tapKey(app, 'setup-next');
        expect(find.byKey(const Key('setup-statement')), findsOneWidget);
        expect(find.byKey(const Key('setup-gmail')), findsOneWidget);
        await tapKey(app, 'setup-start-fresh');
        expect(count(), '0 of 7 done');

        // 2. Cards: tap two, add them in one go.
        expect(find.text('Start: Your cards'), findsOneWidget);
        await tapKey(app, 'setup-next');
        expect(find.text('Which cards do you hold?'), findsOneWidget);
        final tile = find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('setup-card-') &&
              w.key != const Key('setup-card-search'),
        );
        await tester.tap(tile.first);
        await tester.pump();
        await tester.tap(tile.at(1));
        await tester.pump();
        expect(find.text('Add 2 cards'), findsOneWidget);
        await tapKey(app, 'setup-cards-next', settle: 10);
        // The due day of each is asked once, and can be skipped (#727).
        expect(find.text('When are the bills due?'), findsOneWidget);
        await tapKey(app, 'due_days_skip', settle: 8);
        // Cards have due dates: a plain question first, never a bare OS prompt.
        expect(
          find.text('Remind you before card bills are due?'),
          findsOneWidget,
        );
        await tapKey(app, 'reminders-no', settle: 8);
        expect(count(), '1 of 7 done');
        final cards = await app.container.read(myCardsProvider.future);
        expect(cards, hasLength(2));

        // 3. Salary, the day it last came in (25 Nov), money in the bank now.
        expect(find.text('Start: Your salary and payday'), findsOneWidget);
        await tapKey(app, 'setup-next');
        await tester.enterText(
          find.byKey(const Key('setup-money-salary')),
          '15000',
        );
        await tester.enterText(
          find.byKey(const Key('setup-money-balance')),
          '6000',
        );
        await app.settle(2);
        final day25 = find.descendant(
          of: find.byKey(const Key('setup-money-calendar')),
          matching: find.text('25'),
        );
        // The calendar opens on December; last month is one tap back.
        await tester.tap(find.byTooltip('Previous month'));
        await app.settle(4);
        await tester.tap(day25.hitTestable().first);
        await app.settle(2);
        expect(
          find.textContaining('Your month runs 25 Nov to 24 Dec'),
          findsOneWidget,
        );
        await tapKey(app, 'setup-money-save', settle: 10);

        // 4. Straight into Build my budget, already filled with the salary.
        final income = tester.widget<TextField>(
          find.byKey(const Key('setup_income')),
        );
        expect(
          income.controller!.text,
          '15000',
          reason: 'the salary is never typed twice',
        );
        await tapKey(app, 'setup_apply', settle: 10);
        expect(count(), '3 of 7 done');
        final cycle = await app.container.read(payCycleProvider.future);
        expect(cycle.payday, 25, reason: 'the month starts on the last payday');
        final plan = await app.container.read(currentFlexPlanProvider.future);
        expect(plan.plannedMinor, greaterThan(0));
        final safe = await app.container.read(safeToSpendProvider.future);
        expect(
          safe.available,
          greaterThan(0),
          reason: 'day one has money to spend, not AED 0',
        );
        expect(safe.cash, 6000, reason: 'the bank balance typed in');

        // 5. Apple Pay taps: the existing step-by-step guide opens.
        expect(find.text('Start: Apple Pay taps'), findsOneWidget);
        await tapKey(app, 'setup-next');
        expect(
          find.byKey(const Key('guide_step_count')),
          findsOneWidget,
          reason: 'the capture guide is on screen',
        );
        await tapKey(app, 'guide_close', settle: 6);
        // Not finished there, so it is still next; skip it for now.
        expect(find.text('Start: Apple Pay taps'), findsOneWidget);
        await tapKey(app, 'setup-skip');
        expect(find.text('Start: Bank texts'), findsOneWidget);

        // 6. Bank texts: the guide's last step records it as finished.
        await app.real(
          () => app.container
              .read(kvStoreProvider)
              .write(
                guideDoneKey(CaptureSource.bankSms),
                '2026-12-07T15:00:00Z',
              ),
        );
        app.container.invalidate(setupProgressProvider);
        await app.settle(6);
        // Set up is not the same as a text read (#725): it waits, it is not
        // counted as done, and it is not asked for again.
        expect(count(), '3 of 7 done');
        expect(find.textContaining('No bank text read yet'), findsOneWidget);

        // 7. Voice, last: try it for real, it is saved, the step is done.
        expect(find.text('Start: Log a payment by voice'), findsOneWidget);
        await tapKey(app, 'setup-next');
        expect(
          find.byKey(const Key('setup-voice-action-button')),
          findsNothing,
          reason: 'the test host is not an iPhone, so no iPhone-only doors',
        );
        await tapKey(app, 'setup-voice-try', settle: 6);
        expect(find.byKey(const Key('voice_listening')), findsOneWidget);
        mic.say('50 at carrefour');
        await app.settle(8);
        // Cards were added earlier in setup, so voice asks which one
        // paid; the best card is first and one tap finishes, never
        // re-speak.
        expect(find.byKey(const Key('voice_ask_card')), findsOneWidget);
        expect(find.text('Best for this'), findsOneWidget);
        final chip = find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('voice_card_') &&
              w.key != const Key('voice_card_cash') &&
              w.key != const Key('voice_card_chip'),
        );
        await tester.ensureVisible(chip.first);
        await app.settle(2);
        await tester.tap(chip.first);
        await app.settle(8);
        expect(find.byKey(const Key('voice_recorded')), findsOneWidget);
        await tester.pump(const Duration(seconds: 4));
        await app.settle(6);
        expect(find.text('Voice logging works'), findsOneWidget);
        final txs = await app.real(
          () => app.container.read(repositoryProvider).transactions(),
        );
        expect(
          [
            for (final t in txs)
              if (t.merchant == 'Carrefour') '${t.merchant}|${t.amount}',
          ],
          ['Carrefour|50.0'],
        );
        await tapKey(app, 'setup-voice-done');
        expect(count(), '4 of 7 done');

        expect(find.byKey(const Key('setup-next')), findsNothing);
        expect(
          session.connected,
          isFalse,
          reason: 'setup stays on screen until the person finishes it',
        );

        await tapKey(app, 'setup-finish', settle: 10);
        expect(session.connected, isTrue);
        expect(
          find.byKey(const Key('home-setup-card')),
          findsNothing,
          reason: 'every step is done, skipped or only waiting',
        );
        expect(find.text('Safe pace per day'), findsOneWidget);
        expect(
          find.byKey(const Key('quick_add')),
          findsOneWidget,
          reason: 'Add, Ask and the mic are on the first Home after setup',
        );
        await openQuickActions(tester);
        expect(find.byKey(const Key('quick_voice')), findsOneWidget);
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    },
  );

  testWidgets(
    'Later: Home keeps "Finish setting up" and resumes at the next step',
    (tester) async {
      final (app, session) = await open(tester);
      await qaGuard(app, () async {
        await tapKey(app, 'setup-skip'); // past months
        await tapKey(app, 'setup-later', settle: 10);
        expect(session.connected, isTrue);
        expect(find.byKey(const Key('home-setup-card')), findsOneWidget);
        expect(find.text('Next: Your cards'), findsOneWidget);
        expect(find.text('Finish setting up · 0 of 7 done'), findsOneWidget);
        expect(
          find.text('Let us set up your money'),
          findsNothing,
          reason: 'one setup prompt on Home, not two',
        );

        // The card opens the list where it was left.
        await tapKey(app, 'home-setup-card');
        expect(find.text('Set up Pulse'), findsOneWidget);
        expect(find.text('Start: Your cards'), findsOneWidget);
        expect(find.text('Skipped. Tap to do it now.'), findsOneWidget);
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    },
  );

  testWidgets('Android: one bank-alerts step, six in all', (tester) async {
    final (app, _) = await open(tester, iphone: false);
    await qaGuard(app, () async {
      expect(count(), '0 of 6 done');
      expect(find.text('Apple Pay taps'), findsNothing);
      expect(find.text('Bank texts'), findsOneWidget);
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  });

  test('a step is done by what exists, else skipped, else to do', () {
    expect(
      setupStateOf(
        SetupStep.salary,
        done: {SetupStep.salary},
        skipped: {'salary'},
      ),
      SetupState.done,
    );
    expect(
      setupStateOf(SetupStep.cards, done: {}, skipped: {'cards'}),
      SetupState.skipped,
    );
    expect(
      setupStateOf(SetupStep.cards, done: {}, skipped: {}),
      SetupState.todo,
    );
    // History first (#426), voice last; every step still present, skippable.
    expect(setupStepsFor(iphone: true), [
      SetupStep.history,
      SetupStep.cards,
      SetupStep.salary,
      SetupStep.budget,
      SetupStep.walletTaps,
      SetupStep.bankTexts,
      SetupStep.voice,
    ]);
    expect(setupStepsFor(iphone: false).first, SetupStep.history);
    expect(setupStepsFor(iphone: false), isNot(contains(SetupStep.walletTaps)));
  });
}
