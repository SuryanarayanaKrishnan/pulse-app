import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/ai/assistant_providers.dart';
import 'package:pulse/core/ai/engine/edge_engine.dart';
import 'package:pulse/core/ai/model_catalog.dart';
import 'package:pulse/features/assistant/assistant_sheet.dart';
import 'package:pulse/features/demo/make_it_yours_screen.dart';
import 'package:pulse/main.dart' as app;
import 'package:shared_preferences/shared_preferences.dart';

/// Ask Pulse in the REAL app on an iPhone simulator, with the REAL Qwen 0.5B
/// model: real main(), the demo household a new install opens on, the floating
/// Ask button, typing into the sheet, the confirm bar. Nothing is mocked.
///
/// Before the app starts, this does what a person does once in Settings >
/// On-device AI (download the model) and on the mock Plus page (turn Plus on).
/// Run by .github/workflows/ios-ask-pulse.yml, which records the screen.
/// Prints PROOF lines (question, steps shown, answer, seconds).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Ask Pulse answers everyday questions in the real app', (
    tester,
  ) async {
    // 1. The model, downloaded like Settings > On-device AI does.
    final engine = EdgeEngine();
    if (!await engine.isInstalled(qwen05)) {
      await engine.install(qwen05, (_) {});
    }
    await SharedPrefsKvStore().write('ai.model.id.v1', qwen05.id);
    // 2. Plus, like the beta's mock checkout does.
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('entitlement_plan', 'plus');

    // 3. The real app.
    app.main();
    await _waitFor(tester, find.byKey(const Key('quick_add')));
    await _pause(tester, 2);

    Future<void> openSheet() async {
      await _clearTips(tester);
      // Ask Pulse waits behind the floating "+".
      if (find.byKey(const Key('assistant_button')).evaluate().isEmpty) {
        await tester.tap(find.byKey(const Key('quick_add')));
        await _pause(tester, 1);
      }
      await tester.tap(find.byKey(const Key('assistant_button')));
      await _waitFor(tester, find.byType(AssistantSheet));
      // The model check settles a moment after the sheet opens.
      await _waitFor(tester, find.byKey(const Key('assistant_input')));
      final c = ProviderScope.containerOf(
        tester.element(find.byType(AssistantSheet)),
      );
      for (
        var i = 0;
        i < 60 && c.read(assistantAccessProvider) != AssistantAccess.ready;
        i++
      ) {
        await _pause(tester, 1);
      }
    }

    await openSheet();
    expect(
      find.byKey(const Key('assistant_needs_model')),
      findsNothing,
      reason: 'the sheet says the model is missing',
    );
    expect(find.byKey(const Key('assistant_needs_plus')), findsNothing);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(AssistantSheet)),
    );
    AssistantChat chat() => container.read(assistantChatProvider);

    final failures = <String>[];

    /// Types [q], waits for the answer, and records the steps shown on the way.
    Future<String> ask(String q, {bool confirm = false}) async {
      final before = chat().lines.length;
      await tester.tap(find.byKey(const Key('assistant_input')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(find.byKey(const Key('assistant_input')), q);
      await _pause(tester, 1);
      await tester.ensureVisible(find.byKey(const Key('assistant_send')));
      await tester.tap(find.byKey(const Key('assistant_send')));
      final steps = <String>[];
      await tester.pump(const Duration(milliseconds: 500));
      if (chat().lines.length == before) {
        failures.add('"$q" was typed but never sent');
      }
      final sw = Stopwatch()..start();
      while (sw.elapsed.inSeconds < 120) {
        await tester.pump(const Duration(milliseconds: 250));
        final c = chat();
        final s = c.step;
        if (s != null && (steps.isEmpty || steps.last != s)) steps.add(s);
        if (!c.busy && c.lines.length >= before + 2) break;
      }
      var answer = chat().lines.length >= before + 2
          ? chat().lines.last.text
          : '(no answer after ${sw.elapsed.inSeconds}s)';
      if (confirm) {
        final n = chat().pending.length;
        if (n == 0) {
          failures.add('"$q" proposed nothing to confirm: $answer');
        } else {
          await _pause(tester, 2);
          await tester.tap(find.byKey(const Key('assistant_confirm')));
          await _pause(tester, 2);
          // Sample money is never changed: the demo offers to start your own
          // instead. Saving for real is proved by the ask journey in
          // journeys_test.dart, which has its own ledger.
          final offer = find.byType(MakeItYoursScreen);
          if (offer.evaluate().isEmpty) {
            failures.add('"$q" then Do it did not offer your own Pulse');
          } else {
            answer = '$answer || Do it offers your own Pulse';
            await tester.tap(find.byKey(const Key('make_it_yours_close')));
            await _pause(tester, 2);
            await openSheet();
            if (chat().pending.isNotEmpty) {
              await tester.tap(find.byKey(const Key('assistant_cancel')));
              await _pause(tester, 1);
            }
          }
        }
      }
      if (!confirm && chat().pending.isNotEmpty) {
        // A question must never come back as a change to confirm.
        failures.add('"$q" proposed a change: $answer');
        await tester.tap(find.byKey(const Key('assistant_cancel')));
        await _pause(tester, 1);
      }
      // ignore: avoid_print
      print(
        'PROOF Q: $q\nPROOF   steps: ${steps.isEmpty ? '(answered at once)' : steps.join(' > ')}'
        '\nPROOF   A (${sw.elapsed.inMilliseconds} ms): ${answer.replaceAll('\n', ' / ')}',
      );
      final low = answer.toLowerCase();
      if (answer.trim().isEmpty ||
          low.contains('could not finish') ||
          low.contains("couldn't finish") ||
          low.contains('did not understand') ||
          low.startsWith('(no answer')) {
        failures.add('"$q" -> $answer');
      }
      await _pause(tester, 3); // so the recording is readable
      return answer;
    }

    // Everyday questions, answered from the household's real numbers.
    await ask('hi');
    await ask('How much did I spend on food this month?');
    await ask('How much did I spend this week?');
    await ask('What did I spend today?');
    await ask('How much is safe to spend?');
    await ask("How's my budget looking?");
    await ask('Which card should I use at Carrefour?');
    await ask('Best card for travel');
    await ask('When are my cards due?');
    await ask('Show my last payments');
    await ask("What's my net worth?");
    await ask('What subscriptions do I have?');
    // Actions: proposed first, then "Do it".
    await ask('Add 25 at Starbucks', confirm: true);
    await ask('Set groceries budget to 1500', confirm: true);
    // A question rules answer, then one only the real model can take, with steps.
    await ask('Why is my spending so high this month?');
    await ask('Should I lower my dining budget?');
    await ask('Is groceries my biggest category?');
    // Navigation: the sheet closes and the screen opens.
    await ask('Open budget');
    await _pause(tester, 3);
    expect(
      find.byType(AssistantSheet),
      findsNothing,
      reason: '"Open budget" did not leave the sheet',
    );

    expect(failures, isEmpty, reason: failures.join('\n'));
    // ignore: avoid_print
    print('PROOF all 18 asks answered');
  });
}

/// Real time passes in the real app; it never settles, so pump by the clock.
Future<void> _pause(WidgetTester t, int seconds) async {
  for (var i = 0; i < seconds * 4; i++) {
    await t.pump(const Duration(milliseconds: 250));
  }
}

Future<void> _waitFor(WidgetTester t, Finder f, {int seconds = 60}) async {
  for (var i = 0; i < seconds * 4; i++) {
    await t.pump(const Duration(milliseconds: 250));
    if (f.evaluate().isNotEmpty) return;
    if (i % 8 == 7) await _clearTips(t);
  }
  final texts = [
    for (final w in t.widgetList<Text>(find.byType(Text)))
      if (w.data != null) w.data!,
  ];
  fail('never found $f. On screen: ${texts.take(40).join(' | ')}');
}

/// First-visit tips and tours sit over the floating buttons: dismiss them.
/// A new install opens on the welcome page first: go on into the demo.
Future<void> _clearTips(WidgetTester t) async {
  // The welcome page's demo choice, by key: its label changed to "Look
  // around the demo first" (#436) and a text finder silently stopped
  // entering the demo, so the app never reached Home.
  final demo = find.byKey(const Key('welcome_demo'));
  if (demo.evaluate().isNotEmpty) {
    await t.ensureVisible(demo.first);
    await t.tap(demo.first, warnIfMissed: false);
    await t.pump(const Duration(milliseconds: 400));
  }
  for (final label in const ['Got it', 'Skip', 'Not now', 'Maybe later']) {
    final f = find.text(label);
    if (f.evaluate().isNotEmpty) {
      await t.tap(f.first, warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 400));
    }
  }
}
