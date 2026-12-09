import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart' show StringUtf8Pointer, Utf8, malloc;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../../core/engine/voice_entry.dart' show voiceSecondPassHints;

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
  inbox.listen((raw) {
    final m = raw as List;
    final reply = m[0] as SendPort;
    try {
      switch (m[1]) {
        case 'prepare':
          final dir = m[2] as String;
          final hot = m[3] as String;
          final lib = m[4] as String?;
          if (!bound) {
            sherpa.initBindings(lib);
            streams = _Streams(lib);
            bound = true;
          }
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
      }
    } on Object catch (e) {
      reply.send(['error', '$e']);
    }
  });
}
