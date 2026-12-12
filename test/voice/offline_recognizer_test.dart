// The listening pipeline with Pulse's own model: microphone audio arrives in
// small chunks while the person talks, words show up as they speak, and the
// endpointer ends listening on the pause after a whole payment. A recorded
// clip stands in for the microphone.
@TestOn('linux')
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/voice_entry.dart';
import 'package:pulse/features/voice/offline_asr.dart';
import 'package:pulse/features/voice/offline_voice_recognizer.dart';
import 'package:pulse/features/voice/voice_recognizer.dart';

import 'voice_clip_helpers.dart';

/// Plays [samples] in real time, 100 ms at a time, then silence.
class ClipMic implements PcmSource {
  ClipMic(this.samples, {this.allowed = true});
  final Float32List samples;
  final bool allowed;
  Timer? _t;
  bool stopped = false;

  @override
  Future<bool> start(void Function(Float32List chunk) onChunk) async {
    if (!allowed) return false;
    var at = 0;
    _t = Timer.periodic(const Duration(milliseconds: 100), (_) {
      const n = 1600;
      if (at < samples.length) {
        final end = at + n < samples.length ? at + n : samples.length;
        onChunk(Float32List.sublistView(samples, at, end));
        at = end;
      } else {
        onChunk(Float32List(n)); // the person has stopped talking
      }
    });
    return true;
  }

  @override
  Future<void> stop() async {
    stopped = true;
    _t?.cancel();
  }
}

void main() {
  final have = File('assets/voice/${VoiceModel.encoder}').existsSync();
  final modelDir = Directory('assets/voice').absolute.path;

  test(
    'words come while talking; the pause after a whole payment ends it',
    () async {
      final engine = OfflineAsrEngine(libDir: await sherpaLibDir());
      final mic = ClipMic(readWav(File('test/voice/clips/s02_gb_m_noisy.wav')));
      final fallback = FakeVoiceRecognizer();
      final rec = VoiceEndpointer(
        OfflineVoiceRecognizer(
          mic: mic,
          engine: engine,
          modelDir: () async => modelDir,
          fallback: fallback,
          refresh: const Duration(milliseconds: 400),
        ),
        isComplete: (t) => voiceSentenceComplete(t, knownPeople: const ['KP']),
      );
      final partials = <String>[];
      final done = Completer<String>();
      await rec.listen(
        hints: voiceHints(people: const ['KP']),
        onHeard: (h) {
          if (h.isFinal) {
            done.complete(h.text);
          } else {
            partials.add(h.text);
          }
        },
        onProblem: (p) => done.completeError(p),
      );
      final text = await done.future.timeout(const Duration(seconds: 25));
      expect(partials, isNotEmpty, reason: 'words while talking');
      expect(mic.stopped, isTrue);
      expect(fallback.listens, 0, reason: 'own model used, not the backup');
      final d = parseVoiceEntry(text, knownPeople: const ['KP'], spoken: true);
      expect(d.amount, 100);
      expect(d.splitWith, ['KP']);
      expect(d.myShare, 50);
    },
    skip: have ? false : 'voice model not fetched',
  );

  test('no microphone permission says so', () async {
    final problems = <VoiceProblem>[];
    final rec = OfflineVoiceRecognizer(
      mic: ClipMic(Float32List(0), allowed: false),
      engine: OfflineAsrEngine(libDir: await sherpaLibDir()),
      modelDir: () async => modelDir,
      fallback: FakeVoiceRecognizer(),
    );
    await rec.listen(onHeard: (_) {}, onProblem: problems.add);
    expect(problems, [VoiceProblem.denied]);
  }, skip: have ? false : 'voice model not fetched');

  test('silence only: nothing heard', () async {
    final problems = <VoiceProblem>[];
    final rec = OfflineVoiceRecognizer(
      mic: ClipMic(Float32List(16000)),
      engine: OfflineAsrEngine(libDir: await sherpaLibDir()),
      modelDir: () async => modelDir,
      fallback: FakeVoiceRecognizer(),
    );
    final heard = <String>[];
    await rec.listen(
      onHeard: (h) => heard.add(h.text),
      onProblem: problems.add,
    );
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    await rec.stop();
    expect(heard, isEmpty, reason: 'silence is not words');
    expect(problems, [VoiceProblem.silence]);
  }, skip: have ? false : 'voice model not fetched');

  test('a build without the model uses the phone recogniser', () async {
    final fallback = FakeVoiceRecognizer();
    final rec = OfflineVoiceRecognizer(
      mic: ClipMic(Float32List(0)),
      modelDir: () async => null,
      fallback: fallback,
    );
    final heard = <String>[];
    await rec.listen(onHeard: (h) => heard.add(h.text), onProblem: (_) {});
    fallback.say('50 at Carrefour');
    expect(fallback.listens, 1);
    expect(heard, everyElement('50 at Carrefour'));
    expect(heard, isNotEmpty);
  });
}
