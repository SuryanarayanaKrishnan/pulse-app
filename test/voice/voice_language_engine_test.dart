// Which model reads: the downloaded Hindi and Hinglish one first when it is
// there, the bundled one whenever it is not or fails. The last group runs the
// real files and is skipped without them:
//   PULSE_NEMOTRON_DIR=<folder with encoder.int8.onnx ...>
//   PULSE_HINGLISH_CLIPS=<folder with dev-*.wav and manifest.jsonl>
//   PULSE_NEMOTRON_ARCHIVE=<the .tar.bz2>  (the real unpacking, 2 minutes)
@TestOn('linux')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/features/voice/offline_asr.dart';
import 'package:pulse/features/voice/offline_voice_recognizer.dart';
import 'package:pulse/features/voice/voice_language_model.dart';
import 'package:pulse/features/voice/voice_recognizer.dart';

import 'voice_clip_helpers.dart';

class _FakeEngine extends OfflineAsrEngine {
  bool loads = true;
  bool feedFails = false, finishFails = false;
  Completer<bool>? loading;
  int fedSamples = 0, starts = 0, rests = 0;

  @override
  Future<void> prepare(String modelDir, List<String> hints) async {}
  @override
  Future<String> decode(Float32List samples) async => 'english live';
  @override
  Future<List<String>> decodeAll(Float32List samples) async => [
    'english one',
    'english two',
  ];
  @override
  Future<bool> prepareLanguage(String dir) =>
      loading?.future ?? Future.value(loads);
  @override
  Future<void> startLanguage() async => starts++;
  @override
  Future<String> feedLanguage(Float32List samples) async {
    if (feedFails) throw StateError('gone');
    fedSamples += samples.length;
    return 'chai pe';
  }

  @override
  Future<String> finishLanguage(Float32List samples) async {
    if (finishFails) throw StateError('gone');
    fedSamples += samples.length;
    return 'chai pe paanch dirham';
  }

  @override
  void restLanguage([Duration after = const Duration(seconds: 90)]) => rests++;
}

class _Mic implements PcmSource {
  late void Function(Float32List) send;
  @override
  Future<bool> start(void Function(Float32List chunk) onChunk) async {
    send = onChunk;
    return true;
  }

  @override
  Future<void> stop() async {}
}

final _loud = Float32List.fromList(List.filled(1600, 0.2));

void main() {
  Future<(List<Heard>, _FakeEngine)> say({
    String? dir = '/model',
    void Function(_FakeEngine)? setUp,
    void Function(_FakeEngine)? beforeStop,
    bool sound = true,
  }) async {
    final engine = _FakeEngine();
    setUp?.call(engine);
    final mic = _Mic();
    final heard = <Heard>[];
    final rec = OfflineVoiceRecognizer(
      mic: mic,
      engine: engine,
      modelDir: () async => '/bundled',
      languageDir: () async => dir,
      fallback: FakeVoiceRecognizer(),
      refresh: const Duration(milliseconds: 5),
    );
    await rec.listen(onHeard: heard.add, onProblem: (_) {});
    for (var i = 0; i < 4; i++) {
      mic.send(sound ? _loud : Float32List(1600));
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    beforeStop?.call(engine);
    await rec.stop();
    return (heard, engine);
  }

  test('without the download nothing changes', () async {
    final (heard, engine) = await say(dir: null);
    expect(engine.starts, 0);
    expect(heard.first.text, 'english live');
    expect(heard.last.text, 'english one');
    expect(heard.last.alternatives, ['english two', 'english live']);
    expect(OfflineVoiceRecognizer.lastEngine, 'own');
  });

  test('its reading goes first, the bundled ones after', () async {
    final (heard, engine) = await say();
    expect(heard.first.text, 'chai pe');
    expect(heard.last.text, 'chai pe paanch dirham');
    expect(heard.last.alternatives, ['english one', 'english two', 'chai pe']);
    expect(engine.fedSamples, 6400, reason: 'every sound, once');
    expect(engine.rests, 1, reason: 'its memory is given back later');
    expect(OfflineVoiceRecognizer.lastEngine, 'own_hindi');
  });

  test('still loading when the sentence ends: it is waited for', () async {
    final (heard, engine) = await say(
      setUp: (e) => e.loading = Completer<bool>(),
      beforeStop: (e) => Timer(
        const Duration(milliseconds: 20),
        () => e.loading!.complete(true),
      ),
    );
    expect(heard.first.text, 'english live');
    expect(heard.last.text, 'chai pe paanch dirham');
    expect(engine.fedSamples, 6400);
  });

  test('it fails to load, midway or at the end: the bundled one', () async {
    for (final broken in <void Function(_FakeEngine)>[
      (e) => e.loads = false,
      (e) => e.feedFails = true,
      (e) => e.finishFails = true,
    ]) {
      final (heard, _) = await say(setUp: broken);
      expect(heard.last.isFinal, isTrue);
      expect(heard.last.text, 'english one');
      expect(OfflineVoiceRecognizer.lastEngine, 'own');
    }
  });

  test('silence never reaches it', () async {
    final (heard, engine) = await say(sound: false);
    expect(heard, isEmpty);
    expect(engine.fedSamples, 0);
  });

  test(
    'a folder with no model in it: false, and the engine lives on',
    () async {
      final dir = Directory.systemTemp.createTempSync('no_model');
      addTearDown(() => dir.deleteSync(recursive: true));
      final guard = VoiceLanguageGuard(dir.path)
        ..starting()
        ..starting();
      final engine = OfflineAsrEngine();
      expect(await engine.prepareLanguage(dir.path), isFalse);
      expect(guard.gaveUp, isTrue);
      await engine.freeLanguage();
      expect(engine.languageLoaded, isFalse);
    },
  );

  group('the real model', () {
    final dir = Platform.environment['PULSE_NEMOTRON_DIR'];
    final clips = Platform.environment['PULSE_HINGLISH_CLIPS'];
    final archive = Platform.environment['PULSE_NEMOTRON_ARCHIVE'];

    test(
      'reads Hinglish in pieces, and gives its memory back',
      () async {
        final engine = OfflineAsrEngine(libDir: await sherpaLibDir());
        final bundled = Directory('assets/voice').absolute.path;
        final have = File('$bundled/${VoiceModel.encoder}').existsSync();
        if (have) await engine.prepare(bundled, const ['Lulu']);
        final before = ProcessInfo.currentRss >> 20;
        final clock = Stopwatch()..start();
        expect(await engine.prepareLanguage(dir!), isTrue);
        final loaded = ProcessInfo.currentRss >> 20;
        // ignore: avoid_print
        print(
          'loaded in ${clock.elapsedMilliseconds} ms, $before MB -> $loaded MB',
        );
        final wanted = {
          for (final l in File('$clips/manifest.jsonl').readAsLinesSync())
            if (jsonDecode(l) case {
              'lang': 'hinglish',
              'file': final String f,
              'text': final String t,
            })
              f: t,
        };
        for (final e in wanted.entries.take(6)) {
          final audio = readWav(File('$clips/${e.key}'));
          clock.reset();
          await engine.startLanguage();
          for (var at = 0; at + 11200 < audio.length; at += 11200) {
            await engine.feedLanguage(
              Float32List.sublistView(audio, at, at + 11200),
            );
          }
          final text = await engine.finishLanguage(
            Float32List.sublistView(audio, audio.length ~/ 11200 * 11200),
          );
          // ignore: avoid_print
          print(
            '${clock.elapsedMilliseconds} ms for '
            '${audio.length ~/ 16} ms | ${e.value} | $text'
            '${have ? ' | bundled: ${await engine.decode(audio)}' : ''}',
          );
          expect(text, isNotEmpty);
          expect(text, isNot(contains('<')));
          if (e.key == 'dev-151.wav') {
            expect(text.toLowerCase(), matches('45|पैंतालीस|paintalis'));
          }
        }
        await engine.freeLanguage();
        // ignore: avoid_print
        print('freed: ${ProcessInfo.currentRss >> 20} MB');
        expect(engine.languageLoaded, isFalse);
        expect(ProcessInfo.currentRss >> 20, lessThan(loaded - 400));
        if (have) {
          expect(await engine.decode(_loud), isA<String>());
        }
      },
      skip: dir == null || clips == null ? 'no model folder given' : false,
      timeout: const Timeout(Duration(minutes: 5)),
    );

    test(
      'the published archive unpacks to the pinned files',
      () {
        final out = Directory.systemTemp.createTempSync('nemotron');
        addTearDown(() => out.deleteSync(recursive: true));
        unpackVoiceLanguage(File(archive!), out, nemotronVoice, (_) {});
        expect(out.listSync(), hasLength(nemotronVoice.files.length));
      },
      skip: archive == null ? 'no archive given' : false,
      timeout: const Timeout(Duration(minutes: 15)),
    );
  });
}
