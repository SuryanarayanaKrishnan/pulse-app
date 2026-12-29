import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/core/ai/assistant_providers.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/engine/voice_command.dart';
import 'package:pulse/core/engine/voice_entry.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/assistant/assistant_sheet.dart';
import 'package:pulse/features/transactions/tx_detail_sheet.dart';
import 'package:pulse/features/voice/voice_recognizer.dart';
import 'package:pulse/features/voice/voice_sheet.dart';
import 'package:pulse/features/voice/voice_understanding.dart';

import '../flows/flow_harness.dart' show dubai;
import '../qa/harness.dart';

import 'payments_only_understanding.dart';

typedef _Make = VoiceCommand Function(VoiceContext ctx);

/// Understands exactly what a test says it does; anything else is a payment.
class _Fake extends PaymentsOnlyVoiceUnderstanding {
  _Fake(this.commands, this.answers);
  final Map<String, _Make> commands;

  /// Answer words to the command they complete.
  final Map<String, VoiceCommand Function(VoiceCommand pending)> answers;
  VoiceContext? seen;
  final asked = <String>[];

  @override
  VoiceCommand understandVoice(String text, VoiceContext ctx) {
    seen = ctx;
    return commands[text]?.call(ctx) ?? super.understandVoice(text, ctx);
  }

  @override
  VoiceCommand bestVoiceReading(List<String> readings, VoiceContext ctx) {
    for (final r in readings) {
      if (commands.containsKey(r)) return understandVoice(r, ctx);
    }
    return super.bestVoiceReading(readings, ctx);
  }

  @override
  VoiceCommand answerVoiceAsk(
    VoiceCommand pending,
    String answer,
    VoiceContext ctx,
  ) {
    asked.add(answer);
    return answers[answer]?.call(pending) ?? pending;
  }
}

/// The voice sheet with commands other than a payment: the microphone and
/// the understanding are fakes, everything else is the real app on an
/// in-memory ledger.
void main() {
  late FakeVoiceRecognizer mic;
  late _Fake fake;

  Future<QaApp> open(
    WidgetTester tester, {
    Map<String, _Make> commands = const {},
    Map<String, VoiceCommand Function(VoiceCommand)> answers = const {},
    AssistantAccess access = AssistantAccess.needsModel,
    bool small = false,
    bool dark = false,
    HomeCurrency home = HomeCurrency.aed,
    List<Override> overrides = const [],
  }) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 5, 9);
    addTearDown(() => AppClock.source = prev);
    mic = FakeVoiceRecognizer();
    fake = _Fake(commands, answers);
    final kv = MemoryKvStore();
    await kv.write(HomeCurrencyController.storageKey, home.code);
    return launchApp(
      tester,
      data: QaData.empty,
      location: '/home',
      dark: dark,
      size: small ? const Size(320, 568) : const Size(1170, 2532),
      dpr: small ? 1 : 3,
      textScale: small ? 2 : 1,
      overrides: [
        voiceRecognizerProvider.overrideWithValue(mic),
        voiceUnderstandingProvider.overrideWithValue(fake),
        assistantAccessProvider.overrideWithValue(access),
        kvStoreProvider.overrideWithValue(kv),
        ...overrides,
      ],
    );
  }

  Future<void> say(QaApp app, String words) async {
    showVoiceLog();
    await app.settle(6);
    expect(find.byKey(const Key('voice_listening')), findsOneWidget);
    mic.say(words);
    await app.settle(10);
  }

  Future<void> tap(QaApp app, String key) async {
    final f = find.byKey(Key(key));
    await app.tester.ensureVisible(f);
    await app.tester.pump();
    await app.tester.tap(f);
    await app.settle(10);
  }

  Future<List<String>> ledger(QaApp app) async => [
    for (final t in await app.real(
      () => app.container.read(repositoryProvider).transactions(),
    ))
      '${t.merchant}|${t.amount}|${t.category.id}|${t.isIncome}',
  ]..sort();

  Future<Transaction> spend(QaApp app, String shop, double amount) => app.real(
    () => app.container
        .read(repositoryProvider)
        .addManualTransaction(
          merchant: shop,
          amount: amount,
          category: SpendCategory.groceries,
          // Not "just now", so it is not taken as the last one.
          date: dubai(2026, 12, 4),
        ),
  );

  Future<(BankAccount, BankAccount)> accounts(QaApp app) => app.real(() async {
    final repo = app.container.read(repositoryProvider);
    return (
      await repo.addBankAccount(
        bank: 'Mashreq',
        name: 'Current',
        kind: BankAccountKind.current,
        balance: 5000,
      ),
      await repo.addBankAccount(
        bank: 'Wio',
        name: 'Savings',
        kind: BankAccountKind.savings,
      ),
    );
  });

  Finder key(String k) => find.byKey(Key(k));

  _Make cmd(
    VoiceIntent intent, {
    String words = 'what was said',
    VoiceAsk? ask,
    List<VoiceIntent> maybe = const [],
    List<String> options = const [],
    double? amount,
    String? person,
    List<String> people = const [],
    VoiceCorrection correction = const VoiceCorrection(),
    String? screen,
    String? what,
    String? name,
    List<VoiceDraft> drafts = const [],
    String? from,
    String? to,
  }) =>
      (_) => VoiceCommand(
        intent: intent,
        transcript: words,
        ask: ask,
        maybe: maybe,
        options: options,
        amount: amount,
        person: person,
        people: people,
        correction: correction,
        screen: screen,
        changeWhat: what,
        changeName: name,
        drafts: drafts,
        fromAccountId: from,
        toAccountId: to,
      );

  Future<void> scenario(
    WidgetTester tester,
    Future<QaApp> Function() start,
    Future<void> Function(QaApp app) body,
  ) async {
    final app = await start();
    await qaGuard(app, () async {
      await body(app);
      expect(app.errors.drain(), isEmpty);
    });
    await shutDown(tester);
  }

  testWidgets('a move between accounts: moved, not spending, Undo', (t) async {
    late (BankAccount, BankAccount) acc;
    await scenario(
      t,
      () => open(
        t,
        commands: {
          'move it': (c) => cmd(
            VoiceIntent.transfer,
            amount: 2000,
            from: acc.$1.id,
            to: acc.$2.id,
          )(c),
        },
      ),
      (app) async {
        acc = await accounts(app);
        await say(app, 'move it');
        expect(find.text('Moved'), findsOneWidget);
        expect(
          find.text('AED 2,000.00 · Mashreq Current to Wio Savings'),
          findsOneWidget,
        );
        expect(await ledger(app), hasLength(2));
        final spent = await app.real(
          () async =>
              (await app.container.read(repositoryProvider).budgetOverview())
                  .spent,
        );
        expect(spent, 0);
        await tap(app, 'voice_undo');
        expect(await ledger(app), isEmpty);
        expect(key('voice_done_stage'), findsNothing);
      },
    );
  });

  testWidgets('settle, split, fix and undo the last one, each with Undo', (
    t,
  ) async {
    await scenario(
      t,
      () => open(
        t,
        commands: {
          'split that': cmd(VoiceIntent.splitLast, people: ['KP']),
          'kp paid me back': cmd(VoiceIntent.settle, person: 'KP', amount: 50),
          'make it 60': cmd(
            VoiceIntent.correctLast,
            correction: const VoiceCorrection(amount: 60),
          ),
          'undo that': cmd(VoiceIntent.deleteLast, words: 'undo that'),
        },
      ),
      (app) async {
        await say(app, '100 aed at vox');
        expect(key('voice_recorded'), findsOneWidget);
        await t.pump(const Duration(seconds: 4));
        await app.settle(4);
        expect(key('voice_recorded'), findsNothing);

        await say(app, 'split that');
        expect(find.text('Split'), findsOneWidget);
        expect(find.textContaining('KP owes you AED 50.00'), findsOneWidget);
        await tap(app, 'voice_undo');
        expect(
          await app.real(() async {
            final g = await app.container
                .read(repositoryProvider)
                .splitGroups();
            return g.expand((x) => x.expenses).length;
          }),
          0,
        );

        await say(app, 'split that');
        // Say another, straight from the result.
        await tap(app, 'voice_again');
        mic.say('kp paid me back');
        await app.settle(10);
        expect(find.text('You and KP are square'), findsOneWidget);
        await tap(app, 'voice_undo');
        expect(await ledger(app), ['VOX Cinemas|100.0|entertainment|false']);

        await say(app, 'make it 60');
        expect(find.text('Changed'), findsOneWidget);
        expect(
          find.textContaining('AED 100.00', findRichText: true),
          findsOneWidget,
        );
        expect(await ledger(app), ['VOX Cinemas|60.0|entertainment|false']);
        await tap(app, 'voice_undo');
        expect(await ledger(app), ['VOX Cinemas|100.0|entertainment|false']);

        await say(app, 'undo that');
        expect(find.text('Removed'), findsOneWidget);
        expect(await ledger(app), isEmpty);
        await tap(app, 'voice_undo');
        expect(await ledger(app), ['VOX Cinemas|100.0|entertainment|false']);
      },
    );
  });

  testWidgets('a question: the Ask Pulse card, nothing saved', (t) async {
    const q = 'how much did I spend on groceries this month';
    await scenario(
      t,
      () => open(t, commands: {q: cmd(VoiceIntent.ask, words: q)}),
      (app) async {
        await spend(app, 'Carrefour', 50);
        final before = await ledger(app);
        await say(app, q);
        expect(key('voice_answer'), findsOneWidget);
        expect(key('assistant_answer_card'), findsOneWidget);
        expect(find.textContaining('50', findRichText: true), findsWidgets);
        await t.pump(const Duration(seconds: 20));
        expect(
          key('voice_answer'),
          findsOneWidget,
          reason: 'an answer stays until it is read',
        );
        expect(await ledger(app), before);
      },
    );
  });

  testWidgets('a question the rules cannot answer waits in Ask Pulse', (
    t,
  ) async {
    const q = 'write me a poem about pineapples';
    await scenario(
      t,
      () => open(
        t,
        access: AssistantAccess.ready,
        commands: {q: cmd(VoiceIntent.ask, words: q)},
      ),
      (app) async {
        await say(app, q);
        expect(key('voice_listening'), findsNothing);
        expect(find.byType(AssistantSheet), findsOneWidget);
        final box = t.widget<TextField>(key('assistant_input'));
        expect(box.controller!.text, q);
        expect(app.container.read(assistantChatProvider).lines, isEmpty);
      },
    );
  });

  testWidgets('without Pro a question opens what Ask Pulse says about it', (
    t,
  ) async {
    const q = 'how much did I spend';
    await scenario(
      t,
      () => open(
        t,
        access: AssistantAccess.needsPlus,
        commands: {q: cmd(VoiceIntent.ask, words: q)},
      ),
      (app) async {
        await say(app, q);
        // Free questions first, the paid page after (#730).
        expect(key('assistant_needs_plus'), findsNothing);
        expect(find.textContaining('free question'), findsWidgets);
      },
    );
  });

  testWidgets('open closes the sheet and goes there', (t) async {
    await scenario(
      t,
      () => open(
        t,
        commands: {'open budget': cmd(VoiceIntent.open, screen: 'budget')},
      ),
      (app) async {
        await say(app, 'open budget');
        expect(key('voice_listening'), findsNothing);
        final router = GoRouter.of(t.element(find.byType(Navigator).last));
        expect(router.state.uri.path, '/budget');
      },
    );
  });

  testWidgets('a budget waits for the yes, then can be undone', (t) async {
    await scenario(
      t,
      () => open(
        t,
        commands: {
          'groceries 1500': cmd(
            VoiceIntent.appChange,
            what: 'budget',
            name: 'groceries',
            amount: 1500,
          ),
        },
      ),
      (app) async {
        Future<double> planned() => app.real(
          () async =>
              (await app.container.read(repositoryProvider).budgetOverview())
                  .lines
                  .where((l) => l.category.id == 'groceries')
                  .fold<double>(0, (a, l) => a + l.planned),
        );
        final was = await planned();
        await say(app, 'groceries 1500');
        expect(key('voice_confirm_stage'), findsOneWidget);
        expect(await planned(), was);
        await tap(app, 'voice_not_now');
        expect(await planned(), was);
        await say(app, 'groceries 1500');
        await tap(app, 'voice_confirm');
        expect(find.text('Done'), findsOneWidget);
        expect(await planned(), 1500);
        await tap(app, 'voice_undo');
        expect(await planned(), was);
      },
    );
  });

  testWidgets('never mind closes; chatter shows examples; nothing saved', (
    t,
  ) async {
    await scenario(
      t,
      () => open(
        t,
        commands: {
          'never mind': cmd(VoiceIntent.cancel),
          'the match was great': cmd(VoiceIntent.none),
        },
      ),
      (app) async {
        await say(app, 'never mind');
        expect(find.byType(VoiceLogSheet), findsNothing);
        await say(app, 'the match was great');
        expect(find.text('I didn’t catch something to do'), findsOneWidget);
        expect(find.text('“Undo that”'), findsOneWidget);
        expect(await ledger(app), isEmpty);
        await tap(app, 'voice_retry');
        expect(key('voice_listening'), findsOneWidget);
        expect(mic.listens, 3);
      },
    );
  });

  group('one question', () {
    testWidgets('a missing amount is asked, and answered by voice', (t) async {
      final draft = parseVoiceEntry('at carrefour', spoken: true);
      await scenario(
        t,
        () => open(
          t,
          commands: {
            'at carrefour': cmd(
              VoiceIntent.log,
              words: 'at carrefour',
              ask: VoiceAsk.amount,
              drafts: [draft],
            ),
          },
          answers: {
            'fifty eight': (p) => VoiceCommand(
              intent: VoiceIntent.log,
              transcript: p.transcript,
              drafts: [parseVoiceEntry('58 at carrefour', spoken: true)],
            ),
          },
        ),
        (app) async {
          await say(app, 'at carrefour');
          expect(key('voice_clarify'), findsOneWidget);
          expect(find.text('How much?'), findsOneWidget);
          expect(mic.listens, 2, reason: 'it listens for the answer itself');
          expect(await ledger(app), isEmpty);
          mic.say('fifty eight');
          await app.settle(10);
          expect(fake.asked, ['fifty eight']);
          expect(key('voice_recorded'), findsOneWidget);
          expect(await ledger(app), ['Carrefour|58.0|groceries|false']);
        },
      );
    });

    testWidgets('no second question: the form opens filled in', (t) async {
      await scenario(
        t,
        () => open(
          t,
          commands: {
            'at carrefour': cmd(
              VoiceIntent.log,
              words: 'at carrefour',
              ask: VoiceAsk.amount,
              drafts: [parseVoiceEntry('at carrefour', spoken: true)],
            ),
          },
        ),
        (app) async {
          await say(app, 'at carrefour');
          mic.say('mumble');
          await app.settle(10);
          expect(key('voice_clarify'), findsNothing);
          expect(find.byType(AddManualTxSheet), findsOneWidget);
          expect(
            t.widget<TextField>(key('manual_merchant')).controller!.text,
            'Carrefour',
          );
          expect(await ledger(app), isEmpty);
        },
      );
    });

    testWidgets('which meaning: a tap decides, silence is fine', (t) async {
      await scenario(
        t,
        () => open(
          t,
          commands: {
            'costa 18 or so': cmd(
              VoiceIntent.none,
              words: 'costa 18 or so',
              ask: VoiceAsk.intent,
              maybe: [VoiceIntent.log, VoiceIntent.ask],
            ),
          },
          answers: {
            voiceIntentAnswers[VoiceIntent.log]!: (p) => VoiceCommand(
              intent: VoiceIntent.log,
              transcript: p.transcript,
              drafts: [parseVoiceEntry('18 at costa', spoken: true)],
            ),
          },
        ),
        (app) async {
          await say(app, 'costa 18 or so');
          expect(find.text('What should I do with that?'), findsOneWidget);
          mic.fail(VoiceProblem.silence);
          await app.settle(2);
          expect(key('voice_clarify'), findsOneWidget);
          expect(key('voice_answer_mic'), findsOneWidget);
          expect(await ledger(app), isEmpty);
          await tap(app, 'voice_choice_log');
          expect(key('voice_recorded'), findsOneWidget);
          expect(await ledger(app), hasLength(1));
        },
      );
    });

    testWidgets('which account: tapped, by its id', (t) async {
      late (BankAccount, BankAccount) acc;
      await scenario(
        t,
        () => open(
          t,
          commands: {
            'to savings': (c) =>
                cmd(VoiceIntent.transfer, amount: 300, to: acc.$2.id)(c),
          },
        ),
        (app) async {
          acc = await accounts(app);
          await say(app, 'to savings');
          expect(find.text('From which account?'), findsOneWidget);
          expect(key('voice_choice_${acc.$2.id}'), findsNothing);
          expect(await ledger(app), isEmpty);
          await tap(app, 'voice_choice_${acc.$1.id}');
          expect(find.text('Moved'), findsOneWidget);
          expect(await ledger(app), hasLength(2));
        },
      );
    });

    testWidgets('a move finished by hand is still not spending', (t) async {
      late (BankAccount, BankAccount) acc;
      await scenario(
        t,
        () => open(
          t,
          commands: {
            'to savings': (c) =>
                cmd(VoiceIntent.transfer, amount: 300, to: acc.$2.id)(c),
          },
        ),
        (app) async {
          acc = await accounts(app);
          await say(app, 'to savings');
          await tap(app, 'voice_type');
          expect(find.byType(AddManualTxSheet), findsOneWidget);
          await t.tap(find.text('Save'));
          await app.settle(10);
          expect(await ledger(app), hasLength(1));
          final spent = await app.real(
            () async =>
                (await app.container.read(repositoryProvider).budgetOverview())
                    .spent,
          );
          expect(spent, 0);
        },
      );
    });

    testWidgets('"undo that" with nothing recent asks which, by voice', (
      t,
    ) async {
      await scenario(
        t,
        () => open(
          t,
          commands: {
            'undo that': cmd(VoiceIntent.deleteLast, words: 'undo that'),
          },
        ),
        (app) async {
          await spend(app, 'Carrefour', 50);
          await spend(app, 'Costa', 18);
          await say(app, 'undo that');
          expect(fake.seen!.hasLast, isFalse);
          expect(find.text('Which payment?'), findsOneWidget);
          expect(await ledger(app), hasLength(2));
          mic.say('the costa one');
          await app.settle(10);
          expect(find.text('Removed'), findsOneWidget);
          expect(await ledger(app), ['Carrefour|50.0|groceries|false']);
        },
      );
    });
  });

  testWidgets('INR at home: amounts read in rupees', (t) async {
    await scenario(
      t,
      () => open(
        t,
        home: HomeCurrency.inr,
        commands: {
          'split that': cmd(VoiceIntent.splitLast, people: ['KP']),
          'kp paid me': cmd(VoiceIntent.settle, person: 'KP'),
        },
      ),
      (app) async {
        await say(app, 'spent 500 on lunch');
        expect(find.textContaining('₹500.00'), findsWidgets);
        await tap(app, 'voice_again');
        mic.say('split that');
        await app.settle(10);
        expect(find.textContaining('KP owes you ₹250.00'), findsOneWidget);
        await tap(app, 'voice_again');
        mic.say('kp paid me');
        await app.settle(10);
        expect(find.text('₹250.00 from KP'), findsOneWidget);
        expect(find.text('You and KP are square'), findsOneWidget);
      },
    );
  });

  testWidgets('examples take turns; with reduced motion they stand still', (
    t,
  ) async {
    await scenario(t, () => open(t), (app) async {
      String? words() => t.widget<Text>(key('voice_words')).data;
      showVoiceLog();
      await app.settle(4);
      final first = words();
      await t.pump(const Duration(seconds: 3));
      await t.pump(const Duration(milliseconds: 400));
      expect(words(), isNot(first));
      mic.sayPartial('50 at');
      await t.pump();
      expect(words(), '50 at');
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      mic.sayPartial('');
      await app.settle(2);
      final all = words()!;
      expect(all, contains('undo that'));
      expect(all, contains('paid me back'));
      await t.pump(const Duration(seconds: 4));
      expect(words(), all);
    });
  });

  // 320 pt wide at 2x text, the tightest a phone gets.
  for (final dark in [false, true]) {
    testWidgets('every stage fits 320 pt at 2x text, '
        '${dark ? 'dark' : 'light'}', (t) async {
      late (BankAccount, BankAccount) acc;
      const q = 'how much did I spend on groceries this month';
      await scenario(
        t,
        () => open(
          t,
          small: true,
          dark: dark,
          commands: {
            'move it': (c) => cmd(
              VoiceIntent.transfer,
              amount: 12345.67,
              from: acc.$1.id,
              to: acc.$2.id,
            )(c),
            'move some': (c) =>
                cmd(VoiceIntent.transfer, amount: 300, to: acc.$2.id)(c),
            'which': cmd(
              VoiceIntent.none,
              ask: VoiceAsk.intent,
              maybe: [VoiceIntent.log, VoiceIntent.payCardBill],
            ),
            'fix it': cmd(
              VoiceIntent.correctLast,
              correction: const VoiceCorrection(
                amount: 1260,
                merchant: 'Lulu Hypermarket Al Barsha',
                categoryId: 'shopping',
                daysAgo: 2,
              ),
            ),
            'chatter': cmd(VoiceIntent.none),
            'budget': cmd(
              VoiceIntent.appChange,
              what: 'budget',
              name: 'groceries',
              amount: 1500,
            ),
            q: cmd(VoiceIntent.ask, words: q),
          },
        ),
        (app) async {
          acc = await accounts(app);
          // Home itself is not under test here.
          app.errors.drain();
          for (final (words, stage) in [
            ('100 at vox split with kp', 'voice_recorded'),
            ('fix it', 'voice_done_stage'),
            ('move it', 'voice_done_stage'),
            ('move some', 'voice_clarify'),
            ('which', 'voice_clarify'),
            ('budget', 'voice_confirm_stage'),
            ('chatter', 'voice_note_stage'),
            (q, 'voice_answer'),
          ]) {
            await say(app, words);
            expect(key(stage), findsOneWidget, reason: words);
            expect(app.errors.drain(), isEmpty, reason: words);
            await _shot(t, '${words.split(' ').take(2).join('_')}_$dark');
            Navigator.of(t.element(find.byType(VoiceLogSheet))).pop();
            await app.settle(4);
          }
        },
      );
    });
  }
}

/// With VOICE_SHOTS set to a folder, keeps a picture of the screen there.
Future<void> _shot(WidgetTester t, String name) async {
  final dir = Platform.environment['VOICE_SHOTS'];
  if (dir == null) return;
  final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
  await t.runAsync(() async {
    final size = t.view.physicalSize;
    final img = await layer.toImage(Offset.zero & size);
    final b = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(b!.buffer.asUint8List());
  });
}
