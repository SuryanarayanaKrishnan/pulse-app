import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart' show StringUtf8Pointer, Utf8, malloc;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart'
    show AppLifecycleState, WidgetsBinding, WidgetsBindingObserver;
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../../core/engine/voice_entry.dart' show voiceSecondPassHints;
import 'voice_language_model.dart';

/// Pulse's own speech model: a small English recogniser (Zipformer trained
/// on GigaSpeech, int8, about 73 MB) that runs on the phone with no network
/// and no account. Chosen on 6 Dec 2026 over Whisper tiny/base and Moonshine
/// tiny/base: on 800 recorded payment sentences (US, UK and Indian voices,
/// quiet and noisy) it got the most payments right and was the fastest.
///
/// Names people split with and merchants they use go in as "hotwords", so
/// the recogniser leans towards spelling them right. The finished sentence
/// is read three ways (those hints; a wider UAE list leaned on more gently;
/// no hints) and the app keeps the reading that makes a whole payment: on
/// a voice never used for tuning that took payments right from 83% to 88%
/// (9 Dec 2026, test/voice/phrase_audio_eval_test.dart).
class VoiceModel {
  VoiceModel._();

  /// Bump when the files change, so phones copy the new ones.
  static const version = 'gigaspeech-zipformer-int8-v1';

  static const encoder = 'encoder.int8.onnx';
  static const decoder = 'decoder.int8.onnx';
  static const joiner = 'joiner.int8.onnx';
  static const tokens = 'tokens.txt';
  static const bpeVocab = 'bpe.vocab';
  static const files = [encoder, decoder, joiner, tokens, bpeVocab];

  /// Where the app bundles the files (`tool/fetch_voice_model.sh` puts them
  /// there before a build).
  static const assetDir = 'assets/voice';

  static Future<String?>? _dir;

  /// The folder holding the model files on this phone, copied out of the
  /// app bundle the first time (the recogniser reads files, not assets).
  /// Null when this build has no model (a developer build without it): the
  /// phone's own recogniser is used instead.
  static Future<String?> ensureOnDevice() => _dir ??= _copyOut();

  static Future<String?> _copyOut() async {
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory('${base.path}/voice/$version');
      final done = File('${dir.path}/.complete');
      if (done.existsSync()) return dir.path;
      dir.createSync(recursive: true);
      for (final f in files) {
        final data = await rootBundle.load('$assetDir/$f');
        await File('${dir.path}/$f').writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          flush: true,
        );
      }
      done.writeAsStringSync(version);
      return dir.path;
    } on Object catch (e) {
      debugPrint('Voice model not available: $e');
      _dir = null;
      return null;
    }
  }
}

/// The words a hint list gives the recogniser: capitals (the model's
/// alphabet), letters, spaces and apostrophes only, no repeats, at most
/// [max].
List<String> hotwordsFor(List<String> hints, {int max = 100}) {
  final seen = <String>{};
  final out = <String>[];
  for (final h in hints) {
    final w = h
        .toUpperCase()
        .replaceAll('&', ' AND ')
        .replaceAll(RegExp(r"[^A-Z' ]"), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (w.length < 2 || !seen.add(w)) continue;
    out.add(w);
    if (out.length >= max) break;
  }
  return out;
}

/// Runs the model in its own isolate, so listening never stutters the
/// screen. One per app; the model loads once and again only when the hints
/// change.
class OfflineAsrEngine {
  OfflineAsrEngine({this.libDir});

  /// Folder of the native library, for tests on a desktop; null on phones.
  final String? libDir;

  static final shared = OfflineAsrEngine();

  SendPort? _port;
  Future<SendPort>? _starting;
  String? _loadedKey;
  Future<void>? _loading;

  Future<SendPort> _worker() => _starting ??= () async {
    final ready = ReceivePort();
    await Isolate.spawn(_workerMain, ready.sendPort, debugName: 'voice-asr');
    final port = await ready.first as SendPort;
    _port = port;
    return port;
  }();

  Future<Object?> _ask(List<Object?> msg) async {
    final port = _port ?? await _worker();
    final reply = ReceivePort();
    port.send([reply.sendPort, ...msg]);
    final answer = await reply.first;
    reply.close();
    if (answer is List && answer.isNotEmpty && answer.first == 'error') {
      throw StateError('${answer.last}');
    }
    return answer;
  }

  /// Loads the model from [modelDir] with [hints] as hotwords. Cheap when
  /// nothing changed since the last call.
  Future<void> prepare(String modelDir, List<String> hints) {
    final words = hotwordsFor(hints);
    final key = '$modelDir|${words.join('|')}';
    if (key == _loadedKey && _loading != null) return _loading!;
    _loadedKey = key;
    return _loading = _ask(['prepare', modelDir, words.join('\n'), libDir])
        .then<void>((_) {})
        .catchError((Object e) {
          _loadedKey = null;
          _loading = null;
          throw e;
        });
  }

  /// The words in [samples] (16 kHz mono, -1..1), read with the hints.
  Future<String> decode(Float32List samples) async =>
      (await _decode(samples, all: false)).first;

  /// [samples] read three ways: with the hints, with a wider list leaned on
  /// more gently, and with none. The first is what [decode] gives.
  Future<List<String>> decodeAll(Float32List samples) =>
      _decode(samples, all: true);

  Future<List<String>> _decode(Float32List samples, {required bool all}) async {
    if (_loading == null) throw StateError('Voice model not prepared');
    await _loading;
    final texts = await _ask([
      'decode',
      TransferableTypedData.fromList([samples]),
      all,
    ]);
    return [for (final t in texts! as List) '$t'.trim()];
  }

  // ---- the optional Hindi and Hinglish model ---------------------------------

  String? _languageDir;
  Future<bool>? _languageLoading;
  int _languageGeneration = 0;
  Timer? _languageIdle;
  _MemoryWatch? _watch;

  /// True while the downloaded model is in memory.
  bool get languageLoaded => _languageLoaded;
  bool _languageLoaded = false;

  /// Loads the downloaded model from [dir]; false when it cannot be used,
  /// and the bundled one carries on. Never throws. The worker stays free for
  /// the bundled model while it loads (a few seconds).
  Future<bool> prepareLanguage(String dir) {
    _languageIdle?.cancel();
    final loading = _languageLoading;
    if (loading != null && _languageDir == dir) return loading;
    _languageDir = dir;
    final mine = ++_languageGeneration;
    return _languageLoading = () async {
      final guard = VoiceLanguageGuard(dir);
      if (guard.gaveUp) return false;
      guard.starting();
      try {
        _watch ??= _MemoryWatch.start(freeLanguage);
        final ok = await _ask(['lang.load', dir, libDir]) == true;
        if (mine != _languageGeneration) return false;
        return _languageLoaded = ok;
      } on Object catch (e) {
        debugPrint('Hindi voice not loaded: $e');
        // Not tried again until it has been let go of (the sheet closed).
        return false;
      } finally {
        guard.survived();
      }
    }();
  }

  /// Starts a new sentence.
  Future<void> startLanguage() => _ask(['lang.start']).then<void>((_) {});

  /// The next piece of sound; gives all the words so far.
  Future<String> feedLanguage(Float32List samples) async =>
      '${await _ask([
            'lang.feed',
            TransferableTypedData.fromList([samples]),
            false,
          ])}'
          .trim();

  /// The last piece of sound; gives the whole sentence.
  Future<String> finishLanguage(Float32List samples) async =>
      '${await _ask([
            'lang.feed',
            TransferableTypedData.fromList([samples]),
            true,
          ])}'
          .trim();

  /// Gives its 1 GB back if nobody listens again within [after].
  void restLanguage([Duration after = const Duration(seconds: 90)]) {
    if (_languageLoading == null) return;
    _languageIdle?.cancel();
    _languageIdle = Timer(after, freeLanguage);
  }

  /// Gives its memory back now. A sentence being heard goes on with the
  /// bundled model.
  Future<void> freeLanguage() async {
    _languageIdle?.cancel();
    if (_languageLoading == null) return;
    _languageGeneration++;
    _languageLoading = null;
    _languageLoaded = false;
    _languageDir = null;
    _watch?.stop();
    _watch = null;
    try {
      await _ask(['lang.free']);
    } on Object catch (e) {
      debugPrint('Hindi voice not freed: $e');
    }
  }
}

/// Frees the big model when the phone runs short of memory or Pulse goes to
/// the background, where a gigabyte would get it closed.
class _MemoryWatch with WidgetsBindingObserver {
  _MemoryWatch._(this._free);
  final Future<void> Function() _free;

  static _MemoryWatch? start(Future<void> Function() free) {
    try {
      final w = _MemoryWatch._(free);
      WidgetsBinding.instance.addObserver(w);
      return w;
    } on Object {
      return null; // No app around the engine (a plain test).
    }
  }

  void stop() => WidgetsBinding.instance.removeObserver(this);

  @override
  void didHaveMemoryPressure() => unawaited(_free());

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) unawaited(_free());
  }
}

sherpa.OnlineRecognizerConfig _languageConfig(String dir) =>
    sherpa.OnlineRecognizerConfig(
      model: sherpa.OnlineModelConfig(
        transducer: sherpa.OnlineTransducerModelConfig(
          encoder: '$dir/$voiceLanguageEncoder',
          decoder: '$dir/$voiceLanguageDecoder',
          joiner: '$dir/$voiceLanguageJoiner',
        ),
        tokens: '$dir/$voiceLanguageTokens',
        numThreads: 2,
        debug: false,
      ),
      enableEndpoint: false,
    );

/// The downloaded model inside the worker. It loads in a short-lived isolate
/// of its own and hands its address over, so the worker keeps reading with
/// the bundled model meanwhile.
class _LanguageWorker {
  sherpa.OnlineRecognizer? _rec;
  sherpa.OnlineStream? _stream;
  int _generation = 0;

  Future<bool> load(String dir, String? lib) async {
    free();
    final mine = _generation;
    final address = await Isolate.run(() {
      sherpa.initBindings(lib);
      return sherpa.OnlineRecognizer(_languageConfig(dir)).ptr.address;
    });
    final rec = sherpa.OnlineRecognizer.fromPtr(
      ptr: Pointer.fromAddress(address),
      config: _languageConfig(dir),
    );
    if (mine != _generation) {
      rec.free(); // Let go of while it was loading.
      return false;
    }
    _rec = rec;
    return true;
  }

  /// No language is set on the stream: the model hears which one it is.
  void start() {
    _stream?.free();
    _stream = null;
    _stream = _rec!.createStream();
  }

  String feed(Float32List samples, {required bool last}) {
    final rec = _rec, stream = _stream;
    if (rec == null || stream == null) throw StateError('not started');
    if (samples.isNotEmpty) {
      stream.acceptWaveform(samples: samples, sampleRate: 16000);
    }
    if (last) {
      // It reads 1.1 s at a time: silence pushes the last words through.
      stream.acceptWaveform(samples: Float32List(24000), sampleRate: 16000);
      stream.inputFinished();
    }
    while (rec.isReady(stream)) {
      rec.decode(stream);
    }
    final text = rec.getResult(stream).text;
    if (last) {
      stream.free();
      _stream = null;
    }
    return text;
  }

  void free() {
    _generation++;
    _stream?.free();
    _stream = null;
    if (_rec == null) return;
    _rec!.free();
    _rec = null;
    _giveBackMemory();
  }
}

/// The C library keeps freed memory for itself; after letting go of a
/// gigabyte, ask it to hand that to the phone. Best effort.
void _giveBackMemory() {
  try {
    final c = DynamicLibrary.process();
    if (Platform.isAndroid) {
      c.lookupFunction<Int Function(Int, Int), int Function(int, int)>(
        'mallopt',
      )(-101, 0); // M_PURGE, Android 9 and newer; older ones ignore it.
    } else if (Platform.isIOS || Platform.isMacOS) {
      c.lookupFunction<
        Size Function(Pointer<Void>, Size),
        int Function(Pointer<Void>, int)
      >('malloc_zone_pressure_relief')(nullptr, 0);
    } else if (Platform.isLinux) {
      c.lookupFunction<Int Function(Size), int Function(int)>('malloc_trim')(0);
    }
  } on Object catch (e) {
    debugPrint('Memory not handed back: $e');
  }
}

/// `SherpaOnnxCreateOfflineStreamWithHotwords`: a stream with its own
/// hotwords ("A B/C D", optional " :score" each). The Dart package has no
/// wrapper for it yet.
typedef _WithHotwordsC = Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>);

class _Streams {
  _Streams(String? libDir) {
    final DynamicLibrary lib;
    if (Platform.isIOS || Platform.isMacOS) {
      lib = DynamicLibrary.process();
    } else {
      lib = DynamicLibrary.open(
        libDir == null
            ? 'libsherpa-onnx-c-api.so'
            : '$libDir/libsherpa-onnx-c-api.so',
      );
    }
    _create = lib.lookupFunction<_WithHotwordsC, _WithHotwordsC>(
      'SherpaOnnxCreateOfflineStreamWithHotwords',
    );
  }

  late final _WithHotwordsC _create;

  sherpa.OfflineStream make(sherpa.OfflineRecognizer r, String hotwords) {
    if (hotwords.isEmpty) return r.createStream();
    final s = hotwords.toNativeUtf8();
    try {
      final p = _create(r.ptr.cast(), s);
      if (p == nullptr) return r.createStream();
      return sherpa.OfflineStream(ptr: p.cast());
    } finally {
      malloc.free(s);
    }
  }
}

void _workerMain(SendPort ready) {
  final inbox = ReceivePort();
  ready.send(inbox.sendPort);
  sherpa.OfflineRecognizer? rec;
  _Streams? streams;
  String? loadedDir;
  var hotFirst = '', hotSecond = '';
  var bound = false;
  final language = _LanguageWorker();
  void bind(String? lib) {
    if (bound) return;
    sherpa.initBindings(lib);
    streams = _Streams(lib);
    bound = true;
  }

  inbox.listen((raw) {
    final m = raw as List;
    final reply = m[0] as SendPort;
    try {
      switch (m[1]) {
        case 'prepare':
          final dir = m[2] as String;
          final hot = m[3] as String;
          final lib = m[4] as String?;
          bind(lib);
          // Hints change per listen; the model loads once per folder.
          final words = hot.isEmpty ? <String>[] : hot.split('\n');
          hotFirst = words.join('/');
          hotSecond = [
            for (final w in hotwordsFor([
              ...words,
              ...voiceSecondPassHints,
            ], max: 150))
              '$w :2.0',
          ].join('/');
          if (rec == null || loadedDir != dir) {
            rec?.free();
            rec = null;
            rec = sherpa.OfflineRecognizer(
              sherpa.OfflineRecognizerConfig(
                model: sherpa.OfflineModelConfig(
                  transducer: sherpa.OfflineTransducerModelConfig(
                    encoder: '$dir/${VoiceModel.encoder}',
                    decoder: '$dir/${VoiceModel.decoder}',
                    joiner: '$dir/${VoiceModel.joiner}',
                  ),
                  tokens: '$dir/${VoiceModel.tokens}',
                  numThreads: 2,
                  debug: false,
                  modelingUnit: 'bpe',
                  bpeVocab: '$dir/${VoiceModel.bpeVocab}',
                ),
                decodingMethod: 'modified_beam_search',
                // Hotwords go on each stream (see _Streams).
                hotwordsScore: 3.0,
              ),
            );
            loadedDir = dir;
          }
          reply.send(true);
        case 'decode':
          final r = rec;
          if (r == null) {
            reply.send(['error', 'not prepared']);
            return;
          }
          final samples = (m[2] as TransferableTypedData)
              .materialize()
              .asFloat32List();
          final all = m[3] as bool;
          final out = <String>[];
          for (final h in [
            hotFirst,
            if (all) ...[hotSecond, ''],
          ]) {
            final stream = streams!.make(r, h);
            stream.acceptWaveform(samples: samples, sampleRate: 16000);
            r.decode(stream);
            out.add(r.getResult(stream).text);
            stream.free();
          }
          reply.send(out);
        case 'lang.load':
          bind(m[3] as String?);
          unawaited(
            language
                .load(m[2] as String, m[3] as String?)
                .then<void>(
                  reply.send,
                  onError: (Object e) => reply.send(['error', '$e']),
                ),
          );
        case 'lang.start':
          language.start();
          reply.send(true);
        case 'lang.feed':
          reply.send(
            language.feed(
              (m[2] as TransferableTypedData).materialize().asFloat32List(),
              last: m[3] as bool,
            ),
          );
        case 'lang.free':
          language.free();
          reply.send(true);
      }
    } on Object catch (e) {
      reply.send(['error', '$e']);
    }
  });
}
