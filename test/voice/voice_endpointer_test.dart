import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/voice_entry.dart';
import 'package:pulse/features/voice/voice_recognizer.dart';

/// When listening ends. surya, 6 Dec: "it cuts out before I finish my
/// sentence". The old build stopped after 1.8 s of quiet whatever was said.
void main() {
  group('VoiceEndpointer', () {
    late FakeVoiceRecognizer mic;
    late VoiceEndpointer ep;
    late List<Heard> heard;

    void start() {
      mic = FakeVoiceRecognizer();
      ep = VoiceEndpointer(mic, isComplete: voiceSentenceComplete);
      heard = [];
      ep.listen(onHeard: heard.add, onProblem: (_) {});
    }

    test('a thinking pause mid-sentence does not end it', () {
      fakeAsync((fa) {
        start();
        mic.sayPartial('100 aed at vox split');
        fa.elapse(const Duration(seconds: 3));
        expect(mic.stops, 0, reason: '3 s after "split" is still talking');
        mic.sayPartial('100 aed at vox split with kp equally');
        fa.elapse(const Duration(milliseconds: 1900));
        expect(mic.stops, 0);
        fa.elapse(const Duration(milliseconds: 200));
        expect(mic.stops, 1, reason: 'whole sentence + 2 s quiet ends it');
        expect(heard.last.isFinal, isTrue);
        expect(heard.last.text, '100 aed at vox split with kp equally');
      });
    });

    test('an unfinished sentence gets 4 s, then ends', () {
      fakeAsync((fa) {
        start();
        mic.sayPartial('50 aed at');
        fa.elapse(const Duration(milliseconds: 3900));
        expect(mic.stops, 0);
        fa.elapse(const Duration(milliseconds: 200));
        expect(mic.stops, 1);
      });
    });

    test('waits 8 s for the first word', () {
      fakeAsync((fa) {
        start();
        fa.elapse(const Duration(seconds: 7));
        expect(mic.stops, 0);
        fa.elapse(const Duration(seconds: 2));
        expect(mic.stops, 1);
      });
    });

    test('never listens past 30 s', () {
      fakeAsync((fa) {
        start();
        for (var i = 0; i < 20; i++) {
          mic.sayPartial('50 aed at ${'x' * i}');
          fa.elapse(const Duration(seconds: 2));
        }
        expect(mic.stops, 1);
      });
    });
  });

  group('AppleVoiceRecognizer', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const methods = MethodChannel('pulse/speech');
    const codec = StandardMethodCodec();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    Future<void> event(Map<String, Object?> e) =>
        messenger.handlePlatformMessage(
          'pulse/speech/events',
          codec.encodeSuccessEnvelope(e),
          (_) {},
        );

    test('sends the hints and maps what Apple heard', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(methods, (c) async {
        calls.add(c);
        return null;
      });
      messenger.setMockMessageHandler('pulse/speech/events', (_) async => null);
      addTearDown(() {
        messenger.setMockMethodCallHandler(methods, null);
        messenger.setMockMessageHandler('pulse/speech/events', null);
      });
      final r = AppleVoiceRecognizer();
      final heard = <Heard>[];
      final problems = <VoiceProblem>[];
      await r.listen(
        onHeard: heard.add,
        onProblem: problems.add,
        hints: const ['Carrefour', 'KP'],
      );
      expect(calls.single.method, 'start');
      expect((calls.single.arguments as Map)['hints'], ['Carrefour', 'KP']);

      await event({
        'type': 'partial',
        'text': '50 aed in',
        'alternatives': <String>[],
      });
      await event({
        'type': 'final',
        'text': '50 AED in Carrefour',
        'alternatives': ['50 AED in K4'],
      });
      expect(heard.map((h) => h.text), ['50 aed in', '50 AED in Carrefour']);
      expect(heard.last.isFinal, isTrue);
      expect(heard.last.alternatives, ['50 AED in K4']);

      await event({'type': 'error', 'code': 'denied'});
      expect(problems, [VoiceProblem.denied]);
      await r.stop();
      expect(calls.last.method, 'stop');
      await r.cancel();
    });
  });
}
