import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'offline_voice_recognizer.dart';
import 'voice_language_providers.dart';

/// What the microphone heard so far. [isFinal] once the person stopped.
/// [alternatives] are the recogniser's other readings, best first, tried when
/// the best one has no amount.
class Heard {
  const Heard(this.text, {this.isFinal = false, this.alternatives = const []});
  final String text;
  final bool isFinal;
  final List<String> alternatives;
}

/// Why listening stopped without words.
enum VoiceProblem {
  /// Microphone or speech permission refused.
  denied,

  /// The phone has no speech recogniser.
  unavailable,

  /// Nothing was said before the pause.
  silence,

  /// Anything else.
  failed,
}

/// The seam over the phone's speech recogniser, so the voice sheet is tested
/// with [FakeVoiceRecognizer].
abstract class VoiceRecognizer {
  /// Starts listening. [hints] are words likely to be said (names you split
  /// with, merchants you use) so the recogniser spells them right.
  /// [onHeard] gets live words; the last call has [Heard.isFinal].
  Future<void> listen({
    required void Function(Heard) onHeard,
    required void Function(VoiceProblem) onProblem,
    List<String> hints = const [],
  });

  /// Stops and delivers the final words.
  Future<void> stop();

  /// Stops and drops what was heard.
  Future<void> cancel();
}

/// Android's own recogniser, through speech_to_text. Free, no account.
/// (Its "contextual phrases" option is not passed to the phone by the
/// package, so hints cannot help here; the parser's merchant fix-up does.)
class SystemVoiceRecognizer implements VoiceRecognizer {
  SystemVoiceRecognizer([SpeechToText? stt]) : _stt = stt ?? SpeechToText();
  final SpeechToText _stt;

  void Function(Heard)? _onHeard;
  void Function(VoiceProblem)? _onProblem;
  bool _gotWords = false;
  bool _done = false;
  bool _triedServer = false;
  String? _locale;

  @override
  Future<void> listen({
    required void Function(Heard) onHeard,
    required void Function(VoiceProblem) onProblem,
    List<String> hints = const [],
  }) async {
    _onHeard = onHeard;
    _onProblem = onProblem;
    _gotWords = false;
    _done = false;
    _triedServer = false;
    bool ok;
    try {
      ok = await _stt.initialize(onError: _error, onStatus: _status);
    } on Object catch (e) {
      debugPrint('Voice init failed: $e');
      ok = false;
    }
    if (!ok) {
      onProblem(
        _stt.hasError && '${_stt.lastError?.errorMsg}'.contains('ermission')
            ? VoiceProblem.denied
            : (await _stt.hasPermission
                  ? VoiceProblem.unavailable
                  : VoiceProblem.denied),
      );
      return;
    }
    _locale ??= await _pickLocale();
    await _start(onDevice: false);
  }

  /// English, in the phone's own variety when it has one (UAE, India, UK).
  Future<String?> _pickLocale() async {
    try {
      final sys = await _stt.systemLocale();
      if (sys != null && sys.localeId.toLowerCase().startsWith('en')) {
        return sys.localeId;
      }
      final all = await _stt.locales();
      for (final want in [
        'en_AE',
        'en-AE',
        'en_IN',
        'en-IN',
        'en_GB',
        'en-GB',
        'en_US',
        'en-US',
      ]) {
        if (all.any((l) => l.localeId == want)) return want;
      }
    } on Object catch (e) {
      debugPrint('Voice locales failed: $e');
    }
    return null;
  }

  Future<void> _start({required bool onDevice}) async {
    try {
      await _stt.listen(
        onResult: (r) {
          final text = r.recognizedWords.trim();
          if (text.isNotEmpty) _gotWords = true;
          final alts = [
            for (final a in r.alternates.skip(1))
              if (a.recognizedWords.trim().isNotEmpty) a.recognizedWords.trim(),
          ];
          if (r.finalResult) _done = true;
          _onHeard?.call(
            Heard(text, isFinal: r.finalResult, alternatives: alts),
          );
        },
        listenOptions: SpeechListenOptions(
          partialResults: true,
          onDevice: onDevice,
          listenMode: ListenMode.dictation,
          cancelOnError: true,
          autoPunctuation: false,
          localeId: _locale,
          listenFor: const Duration(seconds: 30),
          // Only a safety net: VoiceEndpointer decides when the sentence is
          // finished (a short pause after "50 at Carrefour", a long one after
          // "100 at VOX split with…").
          pauseFor: const Duration(seconds: 6),
        ),
      );
    } on Object catch (e) {
      debugPrint('Voice listen failed: $e');
      if (onDevice && !_triedServer) {
        _triedServer = true;
        return _start(onDevice: false);
      }
      _onProblem?.call(VoiceProblem.failed);
    }
  }

  void _error(dynamic e) {
    final msg = '${(e as dynamic).errorMsg}';
    debugPrint('Voice error: $msg');
    if (_done) return;
    // No on-device model for this language: try the system recogniser once.
    if (!_triedServer &&
        !_gotWords &&
        msg != 'error_no_match' &&
        msg != 'error_speech_timeout') {
      _triedServer = true;
      unawaited(_start(onDevice: false));
      return;
    }
    _done = true;
    _onProblem?.call(switch (msg) {
      'error_no_match' || 'error_speech_timeout' => VoiceProblem.silence,
      'error_permission' ||
      'error_insufficient_permissions' => VoiceProblem.denied,
      _ => VoiceProblem.failed,
    });
  }

  void _status(String status) {
    // Ended with no words and no error (iOS on a silent room).
    if ((status == SpeechToText.doneStatus || status == 'doneNoResult') &&
        !_gotWords &&
        !_done) {
      _done = true;
      _onProblem?.call(VoiceProblem.silence);
    }
  }

  @override
  Future<void> stop() => _stt.stop();

  @override
  Future<void> cancel() async {
    _onHeard = null;
    _onProblem = null;
    await _stt.cancel();
  }
}

/// A scripted recogniser for tests: [say] delivers words as if spoken.
class FakeVoiceRecognizer implements VoiceRecognizer {
  void Function(Heard)? _onHeard;
  void Function(VoiceProblem)? _onProblem;
  List<String> lastHints = const [];
  int listens = 0;
  bool cancelled = false;

  @override
  Future<void> listen({
    required void Function(Heard) onHeard,
    required void Function(VoiceProblem) onProblem,
    List<String> hints = const [],
  }) async {
    listens++;
    _onHeard = onHeard;
    _onProblem = onProblem;
    lastHints = hints;
  }

  void say(String text, {List<String> alternatives = const []}) {
    _onHeard?.call(Heard(text));
    _onHeard?.call(Heard(text, isFinal: true, alternatives: alternatives));
  }

  String _partial = '';
  int stops = 0;

  /// Words still arriving (not final).
  void sayPartial(String text) {
    _partial = text;
    _onHeard?.call(Heard(text));
  }

  void fail(VoiceProblem p) => _onProblem?.call(p);

  /// Like the phone: stopping delivers what was heard so far as final.
  @override
  Future<void> stop() async {
    stops++;
    final h = _onHeard;
    _onHeard = null;
    h?.call(Heard(_partial, isFinal: true));
  }

  @override
  Future<void> cancel() async {
    cancelled = true;
    _onHeard = null;
  }
}

/// Pulse's own on-device model on both phones (offline, hints as
/// hotwords). If a build has no model, the phone's recogniser: Apple Speech
/// through Pulse's bridge on iPhone, the system one on Android.
final voiceRecognizerProvider = Provider<VoiceRecognizer>((ref) {
  final phone = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
      ? AppleVoiceRecognizer()
      : SystemVoiceRecognizer();
  if (kIsWeb) return phone;
  return OfflineVoiceRecognizer(
    fallback: phone,
    languageDir: () => ref.read(voiceLanguageDirProvider)(),
  );
});

/// Apple Speech through `ios/Runner/ShortcutCapture.swift` (SpeechPlugin):
/// merchant and people hints go in as contextual strings, Apple's full model
/// is used when reachable and the on-device one offline. Listens until
/// [stop]; [VoiceEndpointer] decides when.
class AppleVoiceRecognizer implements VoiceRecognizer {
  AppleVoiceRecognizer({MethodChannel? methods, EventChannel? events})
    : _methods = methods ?? const MethodChannel('pulse/speech'),
      _events = events ?? const EventChannel('pulse/speech/events');

  final MethodChannel _methods;
  final EventChannel _events;
  StreamSubscription<Object?>? _sub;

  @override
  Future<void> listen({
    required void Function(Heard) onHeard,
    required void Function(VoiceProblem) onProblem,
    List<String> hints = const [],
  }) async {
    await _sub?.cancel();
    _sub = _events.receiveBroadcastStream().listen(
      (raw) {
        final e = Map<Object?, Object?>.from(raw! as Map);
        final text = '${e['text'] ?? ''}'.trim();
        final alts = [
          for (final a in (e['alternatives'] as List?) ?? const [])
            if ('$a'.trim().isNotEmpty) '$a'.trim(),
        ];
        switch (e['type']) {
          case 'partial':
            onHeard(Heard(text, alternatives: alts));
          case 'final':
            onHeard(Heard(text, isFinal: true, alternatives: alts));
          case 'error':
            final code = '${e['code']}';
            debugPrint('Voice error: $code');
            onProblem(switch (code) {
              'denied' => VoiceProblem.denied,
              'unavailable' => VoiceProblem.unavailable,
              'silence' => VoiceProblem.silence,
              _ => VoiceProblem.failed,
            });
        }
      },
      onError: (Object e) {
        debugPrint('Voice stream failed: $e');
        onProblem(VoiceProblem.failed);
      },
    );
    try {
      await _methods.invokeMethod<void>('start', {'hints': hints});
    } on Object catch (e) {
      debugPrint('Voice start failed: $e');
      onProblem(VoiceProblem.unavailable);
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _methods.invokeMethod<void>('stop');
    } on Object catch (e) {
      debugPrint('Voice stop failed: $e');
    }
  }

  @override
  Future<void> cancel() async {
    try {
      await _methods.invokeMethod<void>('cancel');
    } on Object catch (e) {
      debugPrint('Voice cancel failed: $e');
    }
    await _sub?.cancel();
    _sub = null;
  }
}

/// Decides when the person has finished, from what they said so far: a short
/// pause once the sentence holds an amount and a place ("50 at Carrefour"), a
/// longer one while it is still going ("100 at VOX split with…"), and a long
/// wait before the first word. Wraps any recogniser.
class VoiceEndpointer implements VoiceRecognizer {
  VoiceEndpointer(
    this.inner, {
    required this.isComplete,
    this.completePause = const Duration(milliseconds: 2000),
    this.midSentencePause = const Duration(milliseconds: 4000),
    this.firstWordWait = const Duration(seconds: 8),
    this.maxLength = const Duration(seconds: 30),
  });

  final VoiceRecognizer inner;
  final bool Function(String text) isComplete;
  final Duration completePause, midSentencePause, firstWordWait, maxLength;

  Timer? _pause, _cap;
  String _last = '';
  bool _ended = false;

  /// How long a silence ends [text] (for tests and the timer).
  Duration pauseAfter(String text) => text.trim().isEmpty
      ? firstWordWait
      : (isComplete(text) ? completePause : midSentencePause);

  void _arm() {
    _pause?.cancel();
    _pause = Timer(pauseAfter(_last), _end);
  }

  void _end() {
    if (_ended) return;
    _ended = true;
    _pause?.cancel();
    _cap?.cancel();
    unawaited(inner.stop());
  }

  @override
  Future<void> listen({
    required void Function(Heard) onHeard,
    required void Function(VoiceProblem) onProblem,
    List<String> hints = const [],
  }) async {
    _last = '';
    _ended = false;
    _arm();
    _cap?.cancel();
    _cap = Timer(maxLength, _end);
    await inner.listen(
      hints: hints,
      onHeard: (h) {
        if (h.isFinal) {
          _ended = true;
          _pause?.cancel();
          _cap?.cancel();
        } else if (h.text != _last) {
          _last = h.text;
          if (!_ended) _arm();
        }
        onHeard(h);
      },
      onProblem: (p) {
        _ended = true;
        _pause?.cancel();
        _cap?.cancel();
        onProblem(p);
      },
    );
  }

  @override
  Future<void> stop() async => _end();

  @override
  Future<void> cancel() async {
    _ended = true;
    _pause?.cancel();
    _cap?.cancel();
    await inner.cancel();
  }
}
