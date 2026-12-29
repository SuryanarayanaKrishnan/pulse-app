import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:record/record.dart';

import 'offline_asr.dart';
import 'voice_recognizer.dart';

/// Raw microphone audio, 16 kHz mono, as -1..1 samples.
abstract class PcmSource {
  /// Starts the microphone. False when permission was refused.
  Future<bool> start(void Function(Float32List chunk) onChunk);
  Future<void> stop();
}

/// The phone's microphone through the `record` package.
class MicPcmSource implements PcmSource {
  AudioRecorder? _rec;
  StreamSubscription<Uint8List>? _sub;

  @override
  Future<bool> start(void Function(Float32List chunk) onChunk) async {
    final rec = _rec ??= AudioRecorder();
    if (!await rec.hasPermission()) return false;
    final stream = await rec.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
        // Let the phone take out steady background noise.
        noiseSuppress: true,
        autoGain: true,
      ),
    );
    _sub = stream.listen((bytes) => onChunk(pcm16ToFloat(bytes)));
    return true;
  }

  @override
  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    try {
      await _rec?.stop();
    } on Object catch (e) {
      debugPrint('Mic stop failed: $e');
    }
  }
}

/// Little-endian 16-bit PCM to -1..1 floats.
Float32List pcm16ToFloat(Uint8List bytes) {
  final n = bytes.lengthInBytes ~/ 2;
  final data = ByteData.sublistView(bytes);
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    out[i] = data.getInt16(i * 2, Endian.little) / 32768.0;
  }
  return out;
}

/// Listens with Pulse's own on-device model ([OfflineAsrEngine]): works
/// with no network, never sends audio anywhere, and takes the names people
/// split with and the merchants they use as hints. Shows words as they are
/// spoken by reading the whole recording again every [refresh] while there
/// is sound. When this build has no model it hands over to [fallback] (the
/// phone's own recogniser).
class OfflineVoiceRecognizer implements VoiceRecognizer {
  OfflineVoiceRecognizer({
    PcmSource? mic,
    OfflineAsrEngine? engine,
    Future<String?> Function()? modelDir,
    Future<String?> Function()? languageDir,
    required this.fallback,
    this.refresh = const Duration(milliseconds: 700),
  }) : _mic = mic ?? debugMic ?? MicPcmSource(),
       _engine = engine ?? OfflineAsrEngine.shared,
       _modelDir = modelDir ?? VoiceModel.ensureOnDevice,
       _languageDir = languageDir ?? _noLanguage;

  static Future<String?> _noLanguage() async => null;

  /// Set only by the simulator journey test (integration_test/
  /// voice_e2e_test.dart) before the app starts: recorded sentences stream in
  /// where the microphone's would. Never set in the app.
  @visibleForTesting
  static PcmSource? debugMic;

  final PcmSource _mic;
  final OfflineAsrEngine _engine;
  final Future<String?> Function() _modelDir;

  /// The folder of the downloaded Hindi and Hinglish model, or null when
  /// there is none or this phone should not run it.
  final Future<String?> Function() _languageDir;
  final VoiceRecognizer fallback;
  final Duration refresh;

  /// Which recogniser the last listen used: 'own' (Pulse's model),
  /// 'own_hindi' (the downloaded one read it first),
  /// 'backup' (the phone's), or 'backup_after_load_failed'. Logged with
  /// each saved payment so a report shows which one heard it.
  static String lastEngine = 'none';

  /// Below this loudness a chunk counts as silence.
  static const _speechLevel = 0.008;

  final _chunks = <Float32List>[];
  var _length = 0;
  var _soundSinceRead = false;
  var _anySound = false;
  Timer? _tick;
  Future<void>? _reading;
  String _last = '';
  bool _active = false;
  bool _usingFallback = false;

  /// The downloaded model is reading this sentence, and how much of the
  /// recording it has been given.
  bool _language = false;
  int _fed = 0;
  int _listenId = 0;
  Future<void>? _languageStarting;

  /// A short sentence can be over before the downloaded model has loaded
  /// (a few seconds, the first time). Worth this much waiting: it is what
  /// the person downloaded it for.
  static const _languageWait = Duration(seconds: 5);
  void Function(Heard)? _onHeard;
  void Function(VoiceProblem)? _onProblem;

  @override
  Future<void> listen({
    required void Function(Heard) onHeard,
    required void Function(VoiceProblem) onProblem,
    List<String> hints = const [],
  }) async {
    _reset();
    _onHeard = onHeard;
    _onProblem = onProblem;
    final dir = await _modelDir();
    if (dir == null) {
      lastEngine = 'backup';
      return _handOver(hints);
    }
    lastEngine = 'own';
    // Load (or keep) the model while the microphone already records, so
    // the first words are never lost.
    final loading = _engine.prepare(dir, hints);
    _active = true;
    final ok = await _mic.start(_onChunk);
    if (!ok) {
      _active = false;
      onProblem(VoiceProblem.denied);
      return;
    }
    try {
      await loading;
    } on Object catch (e) {
      debugPrint('Voice model failed to load: $e');
      lastEngine = 'backup_after_load_failed';
      await _mic.stop();
      _reset();
      return _handOver(hints);
    }
    if (!_active) return;
    _languageStarting = _startLanguage();
    _tick = Timer.periodic(refresh, (_) => _readSoFar());
  }

  Future<void> _handOver(List<String> hints) {
    _usingFallback = true;
    return fallback.listen(
      onHeard: _onHeard!,
      onProblem: _onProblem!,
      hints: hints,
    );
  }

  void _onChunk(Float32List c) {
    if (!_active || c.isEmpty) return;
    _chunks.add(c);
    _length += c.length;
    var sum = 0.0;
    for (final v in c) {
      sum += v * v;
    }
    if (math.sqrt(sum / c.length) > _speechLevel) {
      _soundSinceRead = true;
      _anySound = true;
    }
  }

  Float32List _all() {
    final out = Float32List(_length);
    var o = 0;
    for (final c in _chunks) {
      out.setAll(o, c);
      o += c.length;
    }
    return out;
  }

  /// Brings the downloaded model in when it is there. It takes over as soon
  /// as it has loaded, from the start of the recording.
  Future<void> _startLanguage() async {
    final mine = _listenId;
    try {
      final dir = await _languageDir();
      if (dir == null || !await _engine.prepareLanguage(dir)) return;
      if (mine != _listenId) return;
      await _engine.startLanguage();
      if (mine != _listenId) return;
      _fed = 0;
      _language = true;
    } on Object catch (e) {
      debugPrint('Hindi voice not used: $e');
    }
  }

  /// What it has not been given yet.
  Float32List _unfed() {
    final piece = Float32List.sublistView(_all(), _fed);
    _fed += piece.length;
    return piece;
  }

  /// Off for the rest of this sentence; the bundled model reads all of it.
  void _dropLanguage(Object why) {
    debugPrint('Hindi voice dropped: $why');
    _language = false;
    _soundSinceRead = true;
  }

  void _feedLanguage() {
    if (_reading != null || !_anySound || _fed == _length) return;
    _reading = () async {
      try {
        final piece = _unfed();
        final clock = Stopwatch()..start();
        final text = await _engine.feedLanguage(piece);
        if (_active && text.isNotEmpty && text != _last) {
          _last = text;
          _onHeard?.call(Heard(text));
        }
        // Slower than speech: it would never catch up, and the person would
        // be left waiting at the end.
        final said = piece.length / 16;
        if (said > 2000 && clock.elapsedMilliseconds > said) {
          _dropLanguage('too slow');
        }
      } on Object catch (e) {
        _dropLanguage(e);
      } finally {
        _reading = null;
      }
    }();
  }

  void _readSoFar() {
    if (!_active) return;
    if (_language) return _feedLanguage();
    if (_reading != null || !_soundSinceRead) return;
    _soundSinceRead = false;
    _reading = () async {
      try {
        final text = await _engine.decode(_all());
        if (_active && text.isNotEmpty && text != _last) {
          _last = text;
          _onHeard?.call(Heard(text));
        }
      } on Object catch (e) {
        debugPrint('Voice read failed: $e');
      } finally {
        _reading = null;
      }
    }();
  }

  @override
  Future<void> stop() async {
    if (_usingFallback) return fallback.stop();
    if (!_active) return;
    _active = false;
    _tick?.cancel();
    await _mic.stop();
    await _reading;
    String text;
    var others = <String>[];
    try {
      var first = '';
      if (!_language && _anySound) {
        await _languageStarting?.timeout(_languageWait, onTimeout: () {});
      }
      if (_language && _anySound) {
        try {
          first = await _engine.finishLanguage(_unfed());
        } on Object catch (e) {
          _dropLanguage(e);
        }
      }
      if (first.isNotEmpty) lastEngine = 'own_hindi';
      // Never a word out of pure silence (the model can dream one up).
      final read = !_anySound ? [''] : await _engine.decodeAll(_all());
      // The downloaded model's reading goes first, the bundled one's after.
      final all = [if (first.isNotEmpty) first, ...read];
      text = all.first;
      others = <String>{
        for (final t in all.skip(1))
          if (t.isNotEmpty && t != text) t,
      }.toList();
      // The last live read is one more reading of nearly the same sound.
      // A trailing breath can tip the final read ("KP paid" heard live,
      // "gay b paid" at the end), so it goes in last: it only wins when it
      // makes a better payment.
      if (_last.isNotEmpty && _last != text && !others.contains(_last)) {
        others.add(_last);
      }
    } on Object catch (e) {
      debugPrint('Voice final read failed: $e');
      _onProblem?.call(VoiceProblem.failed);
      return;
    } finally {
      _engine.restLanguage();
    }
    // Profile and release builds log only the shape of the result. The words
    // are printed in debug builds alone, for tuning on a developer's phone.
    debugPrint(voiceReadSummary(_length / 16000, _anySound, text, others));
    if (kDebugMode) {
      debugPrint(
        'Voice (debug build only): heard "$text"'
        '${others.isEmpty ? '' : ', also read ${others.map((o) => '"$o"').join(', ')}'}',
      );
    }
    if (text.isEmpty && others.isEmpty) {
      _onProblem?.call(VoiceProblem.silence);
    } else if (text.isEmpty) {
      _onHeard?.call(
        Heard(
          others.first,
          isFinal: true,
          alternatives: others.skip(1).toList(),
        ),
      );
    } else {
      _onHeard?.call(Heard(text, isFinal: true, alternatives: others));
    }
  }

  @override
  Future<void> cancel() async {
    if (_usingFallback) {
      _usingFallback = false;
      return fallback.cancel();
    }
    _active = false;
    _tick?.cancel();
    await _mic.stop();
    _reset();
    _engine.restLanguage();
  }

  void _reset() {
    _tick?.cancel();
    _chunks.clear();
    _length = 0;
    _soundSinceRead = false;
    _anySound = false;
    _last = '';
    _usingFallback = false;
    _language = false;
    _fed = 0;
    _listenId++;
    _languageStarting = null;
  }
}

/// One log line about a finished read: how long, whether there was sound,
/// and how many readings came back. Never the words that were said.
@visibleForTesting
String voiceReadSummary(
  double seconds,
  bool anySound,
  String text,
  List<String> others,
) =>
    'Voice: own model, ${seconds.toStringAsFixed(1)} s of audio, '
    'sound=$anySound, ${text.isEmpty ? 'no main reading' : 'main reading'}, '
    '${others.length} other reading${others.length == 1 ? '' : 's'}';
