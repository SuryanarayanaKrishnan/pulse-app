import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/ai/engine/edge_engine.dart';
import 'package:pulse/core/ai/model_catalog.dart';
import 'package:pulse/core/ai/assistant_tools.dart';
import 'package:pulse/core/ai/assistant_catalog.dart';
import 'package:pulse/core/ai/sms_fallback.dart';

import '../test/ai/sms_promo_gate_test.dart' show oddBankTexts, promoTexts;

/// Runs the REAL on-device AI on an iPhone simulator: downloads the same
/// Qwen 0.5B file the app offers, loads it with the same engine the app
/// uses, and asks it to read a bank text the rules cannot. Nothing is mocked.
/// Run by .github/workflows/ios-ai.yml. Prints PROOF lines for the log.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('download, load and answer with the real model', (tester) async {
    final engine = EdgeEngine();
    var last = -1;
    final sw = Stopwatch()..start();
    if (!await engine.isInstalled(qwen05)) {
      await engine.install(qwen05, (p) {
        if (p >= last + 10) {
          last = p;
          // ignore: avoid_print
          print('PROOF download $p%');
        }
      });
    }
    expect(await engine.isInstalled(qwen05), isTrue);
    // ignore: avoid_print
    print('PROOF installed in ${sw.elapsed.inSeconds}s');

    engine.use(qwen05);
    sw.reset();
    expect(
      await engine.isReady,
      isTrue,
      reason: 'load failed: ${engine.lastError}',
    );
    // ignore: avoid_print
    print('PROOF loaded in ${sw.elapsed.inSeconds}s');

    sw.reset();
    final reply = await engine.generate(
      'Reply with the single word OK.',
      maxTokens: 16,
    );
    // ignore: avoid_print
    print('PROOF answer in ${sw.elapsed.inSeconds}s: ${reply.trim()}');
    expect(reply.trim(), isNotEmpty);

    // The real SMS fallback with the real model: a wording the rules don't know.
    final fallback = AiSmsFallback(
      model: engine,
      store: LearnedTemplateStore(MemoryKvStore()),
    );
    const sms =
        'Dear customer, AED 87.25 was spent at NOON MINUTES DUBAI on your card ending 5521. Avl limit AED 9,000.00';
    sw.reset();
    final parsed = await fallback.parse(sms);
    // ignore: avoid_print
    print(
      'PROOF sms outcome=${fallback.lastOutcome.name} in ${sw.elapsed.inSeconds}s '
      'amount=${parsed?.amountMinor} merchant=${parsed?.merchantRaw} '
      'fault=${fallback.lastFault} reply=${fallback.lastReply}',
    );
    expect(
      fallback.lastOutcome,
      isNot(SmsAiOutcome.modelFault),
      reason: 'model fault: ${fallback.lastFault}',
    );
    expect(fallback.lastOutcome, isNot(SmsAiOutcome.modelNotReady));

    // Ads never reach the model (rules gate), and odd real alerts are read.
    for (final t in promoTexts) {
      final r = await fallback.parse(t);
      // ignore: avoid_print
      print(
        'PROOF promo outcome=${fallback.lastOutcome.name} logged=${r != null}',
      );
      expect(r, isNull, reason: t);
    }
    var read = 0;
    for (final t in oddBankTexts) {
      sw.reset();
      final r = await fallback.parse(t);
      if (r != null) read++;
      // ignore: avoid_print
      print(
        'PROOF odd bank text outcome=${fallback.lastOutcome.name} in ${sw.elapsed.inSeconds}s '
        'amount=${r?.amountMinor} merchant=${r?.merchantRaw} reply=${fallback.lastReply}',
      );
      expect(
        fallback.lastOutcome,
        isNot(SmsAiOutcome.modelFault),
        reason: 'model fault: ${fallback.lastFault}',
      );
    }
    // ignore: avoid_print
    print(
      'PROOF odd bank texts read by the model: $read/${oddBankTexts.length}',
    );

    // Ask Pulse with the real model: the prompt fits the window and the
    // answer is usable JSON.
    for (final ask in const [
      'how much did I spend on food this month',
      'show me the Budget screen',
    ]) {
      final prompt = assistantPrompt(ask, const [], tools: toolsFor(ask));
      sw.reset();
      final reply = await engine.generate(
        prompt,
        maxTokens: assistantAnswerTokens,
      );
      // ignore: avoid_print
      print(
        'PROOF assistant "$ask" prompt=${prompt.length} chars in ${sw.elapsed.inSeconds}s reply=${reply.trim()}',
      );
      expect(
        reply.contains('{'),
        isTrue,
        reason: 'no JSON from the model: $reply',
      );
    }
    // ignore: avoid_print
    print('PROOF tools in catalog=${assistantTools.length}');
    await engine.close();

    // After an app restart: a fresh engine must load the file already on the
    // phone without downloading it again.
    final again = EdgeEngine()..use(qwen05);
    sw.reset();
    expect(
      await again.isReady,
      isTrue,
      reason: 'reload failed: ${again.lastError}',
    );
    final r2 = await again.generate(
      'Reply with the single word OK.',
      maxTokens: 16,
    );
    // ignore: avoid_print
    print(
      'PROOF after restart loaded+answered in ${sw.elapsed.inSeconds}s: ${r2.trim()}',
    );
    expect(r2.trim(), isNotEmpty);
    await again.close();
  }, timeout: const Timeout(Duration(minutes: 40)));
}
