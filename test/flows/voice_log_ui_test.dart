import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/voice/voice_launch.dart';
import 'package:pulse/features/voice/voice_recognizer.dart';
import 'package:pulse/features/voice/voice_sheet.dart';

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;
import '../support/quick_actions.dart';

/// Log by voice through the real screens: one tap on the mic beside Add,
/// speak, "Recorded", and the payment is on the ledger. The microphone is a
/// fake that "hears" the words; everything after it is the real app.
void main() {
  setUp(VoiceLaunch.debugReset);

  Future<(QaApp, FakeVoiceRecognizer)> open(WidgetTester tester) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 5, 9);
    addTearDown(() => AppClock.source = prev);
    final mic = FakeVoiceRecognizer();
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/home',
      overrides: [voiceRecognizerProvider.overrideWithValue(mic)],
    );
    return (app, mic);
  }

  Future<List<String>> ledger(QaApp app) async => [
    for (final t in await app.real(
      () => app.container.read(repositoryProvider).transactions(),
    ))
      '${t.merchant}|${t.amount}|${t.category.id}',
  ];

  testWidgets('one tap, say it, Recorded, closes by itself', (tester) async {
    final (app, mic) = await open(tester);
    await qaGuard(app, () async {
      await openQuickActions(tester);
      expect(
        find.byKey(const Key('quick_voice')),
        findsOneWidget,
        reason: 'Say it is one of the choices behind the "+"',
      );
      await tapQuickAction(tester, 'quick_voice');
      await app.settle(6);
      expect(find.byKey(const Key('voice_listening')), findsOneWidget);
      expect(mic.listens, 1, reason: 'listening starts with no second tap');

      mic.say('50 aed in carrefour');
      await app.settle(8);
      expect(find.byKey(const Key('voice_recorded')), findsOneWidget);
      expect(find.text('Recorded'), findsOneWidget);
      expect(find.textContaining('Carrefour'), findsWidgets);
      // Scoped to the recorded sheet: the row behind it now also reads
      // just "Groceries" (manual rows no longer repeat "· Manual").
      expect(
        find.descendant(
          of: find.byKey(const Key('voice_recorded')),
          matching: find.text('Groceries'),
        ),
        findsOneWidget,
      );
      expect(await ledger(app), ['Carrefour|50.0|groceries']);

      // Nothing else to do: it goes away on its own.
      await tester.pump(const Duration(seconds: 4));
      await app.settle(4);
      expect(find.byKey(const Key('voice_recorded')), findsNothing);
    });
    await shutDown(tester);
  });

  testWidgets('split with KP shows what KP owes; Undo takes it all back', (
    tester,
  ) async {
    final (app, mic) = await open(tester);
    await qaGuard(app, () async {
      await tapQuickAction(tester, 'quick_voice');
      await app.settle(6);
      mic.say('100 aed at vox split with kp equally');
      await app.settle(8);
      expect(find.byKey(const Key('voice_split')), findsOneWidget);
      expect(find.textContaining('KP owes you AED 50.00'), findsOneWidget);
      expect(await ledger(app), ['VOX Cinemas|100.0|entertainment']);

      await tester.tap(find.byKey(const Key('voice_undo')));
      await app.settle(8);
      expect(await ledger(app), isEmpty);
      expect(find.byKey(const Key('voice_recorded')), findsNothing);
    });
    await shutDown(tester);
  });

  testWidgets('#218: "50 at din tai fung with kp idc" shows the split, '
      'the new person and the note, and Edit opens the payment', (
    tester,
  ) async {
    final (app, mic) = await open(tester);
    await qaGuard(app, () async {
      await tapQuickAction(tester, 'quick_voice');
      await app.settle(6);
      mic.say('50 at din tai fung with kp idc');
      await app.settle(8);
      expect(find.byKey(const Key('voice_recorded')), findsOneWidget);
      expect(find.textContaining('KP owes you AED 25.00'), findsOneWidget);
      expect(
        find.text('KP is new · added to Splits'),
        findsOneWidget,
        reason: 'a person not in Splits yet is named, not added silently',
      );
      expect(find.text('Note: idc'), findsOneWidget);
      expect(await ledger(app), ['Din Tai Fung|50.0|dining']);

      await tester.tap(find.byKey(const Key('voice_edit')));
      await app.settle(8);
      expect(find.byKey(const Key('voice_recorded')), findsNothing);
      expect(
        find.byKey(const Key('tx_edit')),
        findsOneWidget,
        reason: 'the payment opens to fix its name, amount, day or note',
      );
    });
    await shutDown(tester);
  });

  testWidgets('two payments in one sentence: both saved, Undo takes both', (
    tester,
  ) async {
    final (app, mic) = await open(tester);
    await qaGuard(app, () async {
      await tapQuickAction(tester, 'quick_voice');
      await app.settle(6);
      mic.say('50 at carrefour and 30 at vox');
      await app.settle(10);
      expect(find.byKey(const Key('voice_recorded')), findsOneWidget);
      expect(find.text('Recorded 2 payments'), findsOneWidget);
      expect(find.byKey(const Key('voice_also_0')), findsOneWidget);
      expect((await ledger(app))..sort(), [
        'Carrefour|50.0|groceries',
        'VOX Cinemas|30.0|entertainment',
      ]);

      await tester.tap(find.byKey(const Key('voice_undo')));
      await app.settle(8);
      expect(await ledger(app), isEmpty);
    });
    await shutDown(tester);
  });

  testWidgets(
    'no amount heard: nothing saved, Type it opens the form filled in',
    (tester) async {
      final (app, mic) = await open(tester);
      await qaGuard(app, () async {
        await tapQuickAction(tester, 'quick_voice');
        await app.settle(6);
        mic.say('at carrefour');
        await app.settle(8);
        expect(find.byKey(const Key('voice_clarify')), findsOneWidget);
        expect(await ledger(app), isEmpty);
        await tester.tap(find.text('Type it'));
        await app.settle(10);
        expect(find.text('Add a payment'), findsOneWidget);
        expect(find.widgetWithText(TextField, 'Carrefour'), findsOneWidget);
      });
      await shutDown(tester);
    },
  );

  // `pulse://voice` is an iPhone link (Android's manifest does not list it).
  final iPhone = TargetPlatformVariant.only(TargetPlatform.iOS);

  testWidgets(
    'pulse://voice opens the same sheet ready; the microphone waits for a tap',
    (tester) async {
      final (app, mic) = await open(tester);
      await qaGuard(app, () async {
        await app.go('pulse://voice');
        await app.settle(8);
        expect(find.byKey(const Key('voice_ready')), findsOneWidget);
        expect(find.byKey(const Key('voice_listening')), findsNothing);
        expect(mic.listens, 0, reason: 'a link never starts the microphone');

        await tester.tap(find.byKey(const Key('voice_start')));
        await app.settle(6);
        expect(find.byKey(const Key('voice_listening')), findsOneWidget);
        expect(mic.listens, 1);

        mic.say('50 aed in carrefour');
        await app.settle(8);
        expect(find.byKey(const Key('voice_recorded')), findsOneWidget);
        expect(await ledger(app), ['Carrefour|50.0|groceries']);
      });
      await shutDown(tester);
    },
    variant: iPhone,
  );

  testWidgets(
    'the app icon menu or the iPhone action starts listening, also on a '
    'sheet a link opened',
    (tester) async {
      final (app, mic) = await open(tester);
      await qaGuard(app, () async {
        await app.go('pulse://voice');
        await app.settle(8);
        expect(find.byKey(const Key('voice_ready')), findsOneWidget);
        expect(mic.listens, 0);

        // The quick action or "Log by voice" arriving for the same tap.
        VoiceLaunch.request();
        await app.settle(8);
        expect(find.byKey(const Key('voice_listening')), findsOneWidget);
        expect(find.byKey(const Key('voice_ready')), findsNothing);
        expect(mic.listens, 1);
        expect(find.byType(VoiceLogSheet), findsOneWidget, reason: 'one sheet');
      });
      await shutDown(tester);
    },
    variant: iPhone,
  );

  testWidgets('a ready sheet reads well to a screen reader and at 2x text', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 5, 9);
    addTearDown(() => AppClock.source = prev);
    final mic = FakeVoiceRecognizer();
    final app = await launchApp(
      tester,
      data: QaData.empty,
      textScale: 2,
      dark: true,
      overrides: [voiceRecognizerProvider.overrideWithValue(mic)],
    );
    await qaGuard(app, () async {
      await app.go('pulse://voice');
      await app.settle(8);
      expect(find.bySemanticsLabel('Start listening'), findsOneWidget);
      final size = tester.getSize(find.byKey(const Key('voice_start')));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
      expect(mic.listens, 0);
    });
    await shutDown(tester);
    semantics.dispose();
  }, variant: iPhone);

  testWidgets(
    'a place goes where it was filed before; "advance" is Vox (QA, 9 Dec)',
    (tester) async {
      final (app, mic) = await open(tester);
      await qaGuard(app, () async {
        final repo = app.container.read(repositoryProvider);
        await app.real(
          () => repo.addManualTransaction(
            merchant: 'Zxq Trading',
            amount: 20,
            category: SpendCategory.shopping,
            date: dubai(2026, 12, 1, 12),
          ),
        );
        await tapQuickAction(tester, 'quick_voice');
        await app.settle(6);
        mic.say('40 at zxq trading');
        await app.settle(8);
        // The clock stands still in tests, so order by time is not fixed.
        expect(
          await ledger(app),
          contains('Zxq Trading|40.0|shopping'),
          reason: 'filed where it went last time',
        );
        await tester.pump(const Duration(seconds: 4));
        await app.settle(4);

        await tapQuickAction(tester, 'quick_voice');
        await app.settle(6);
        mic.say('ONE HUNDRED AED ADVANCE SPLIT WITH KP EQUALLY');
        await app.settle(8);
        expect(await ledger(app), contains('VOX Cinemas|100.0|entertainment'));
        expect(find.textContaining('KP owes you AED 50.00'), findsOneWidget);
        await tester.pump(const Duration(seconds: 4));
        await app.settle(4);

        // Read two ways: the reading that makes a whole payment wins.
        await tapQuickAction(tester, 'quick_voice');
        await app.settle(6);
        mic.say(
          'ONE HUNDRED AD SET AL SHAM AND',
          alternatives: const ['ONE HUNDRED AND SAD AL'],
        );
        await app.settle(8);
        expect(await ledger(app), contains('Set Al Sham|100.0|dining'));
        expect(await ledger(app), hasLength(4));
      });
      await shutDown(tester);
    },
  );

  testWidgets('say the card lands on it; unsaid asks with one tap', (
    tester,
  ) async {
    final (app, mic) = await open(tester);
    await qaGuard(app, () async {
      final repo = app.container.read(repositoryProvider);
      final card = await app.real(
        () => repo.addCard(catalogId: 'adcb-365-cashback', last4: '4321'),
      );
      app.container.invalidate(myCardsProvider);
      await app.settle();

      Future<List<Transaction>> txs() => app.real(() => repo.transactions());

      // Said: no question, saved on that card.
      await tapQuickAction(tester, 'quick_voice');
      await app.settle(6);
      mic.say('45 at costa on my adcb card');
      await app.settle(8);
      expect(find.byKey(const Key('voice_ask_card')), findsNothing);
      expect(find.byKey(const Key('voice_recorded')), findsOneWidget);
      expect((await txs()).single.cardId, card.id);
      await tester.pump(const Duration(seconds: 4));
      await app.settle(4);

      // Not said: big tap chips, best card first, one tap finishes.
      await tapQuickAction(tester, 'quick_voice');
      await app.settle(6);
      mic.say('30 on coffee');
      await app.settle(8);
      expect(find.byKey(const Key('voice_ask_card')), findsOneWidget);
      expect(find.text('Which card?'), findsOneWidget);
      expect(find.text('Best for this'), findsOneWidget);
      await tester.tap(find.byKey(Key('voice_card_${card.id}')));
      await app.settle(8);
      expect(find.byKey(const Key('voice_recorded')), findsOneWidget);
      expect((await txs()).where((t) => t.cardId == card.id), hasLength(2));
    });
    await shutDown(tester);
  });
}
