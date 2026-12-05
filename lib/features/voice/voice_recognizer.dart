import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speech_to_text/speech_to_text.dart';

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

/// The phone's own recogniser (Apple Speech on iPhone, the system one on
/// Android). Free, no account. On-device where the phone supports it, so the
/// words never leave the phone; otherwise the system recogniser is used.
class SystemVoiceRecognizer implements VoiceRecognizer {
  SystemVoiceRecognizer([SpeechToText? stt]) : _stt = stt ?? SpeechToText();
  final SpeechToText _stt;

  void Function(Heard)? _onHeard;
  void Function(VoiceProblem)? _onProblem;
  bool _gotWords = false;
  bool _done = false;
  bool _triedServer = false;
  List<String> _hints = const [];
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
    _hints = hints;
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
    await _start(
      onDevice: !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS,
    );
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
          listenFor: const Duration(seconds: 20),
          // Stops by itself once the person pauses.
          pauseFor: const Duration(milliseconds: 1800),
          contextualPhrases: _hints.isEmpty ? null : _hints,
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

  /// Words still arriving (not final).
  void sayPartial(String text) => _onHeard?.call(Heard(text));

  void fail(VoiceProblem p) => _onProblem?.call(p);

  @override
  Future<void> stop() async {}

  @override
  Future<void> cancel() async {
    cancelled = true;
  }
}

final voiceRecognizerProvider = Provider<VoiceRecognizer>(
  (ref) => SystemVoiceRecognizer(),
);
