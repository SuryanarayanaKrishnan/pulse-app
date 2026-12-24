/// The seam between the words and what they ask for. The voice sheet only
/// knows this interface; tests hand it a fake.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/engine/voice_command.dart';
import '../../core/engine/voice_intent_model.dart';
import '../../core/engine/voice_understand.dart' as engine;

abstract class VoiceUnderstanding {
  /// Loads whatever it needs. Cheap to call again; never throws.
  Future<void> ready();

  /// One sentence, one command.
  VoiceCommand understandVoice(String text, VoiceContext ctx);

  /// Fills the gap [pending] asks about with [answer] ("fifty eight", "the
  /// Wio one"). Nothing said before is lost. When [VoiceCommand.ask] is still
  /// set on the result, the answer did not settle it.
  ///
  /// For [VoiceAsk.intent] a tapped choice arrives as one of
  /// [voiceIntentAnswers].
  VoiceCommand answerVoiceAsk(
    VoiceCommand pending,
    String answer,
    VoiceContext ctx,
  );

  /// The best command among the recogniser's readings, best guess first.
  VoiceCommand bestVoiceReading(List<String> readings, VoiceContext ctx);
}

/// What a tap on "What should I do with that?" says to
/// [VoiceUnderstanding.answerVoiceAsk], in words a person could also say.
const voiceIntentAnswers = <VoiceIntent, String>{
  VoiceIntent.log: 'record a payment',
  VoiceIntent.settle: 'someone paid me back',
  VoiceIntent.transfer: 'move money between my accounts',
  VoiceIntent.payCardBill: 'I paid a card bill',
  VoiceIntent.splitLast: 'split the last one',
  VoiceIntent.correctLast: 'change the last one',
  VoiceIntent.deleteLast: 'undo the last one',
  VoiceIntent.ask: 'it is a question',
  VoiceIntent.open: 'open a screen',
  VoiceIntent.appChange: 'change a budget or a goal',
  VoiceIntent.cancel: 'never mind',
  VoiceIntent.none: 'never mind',
};

/// Pulse's own understanding step (`core/engine/voice_understand.dart`): on
/// the phone, with no download and no plan. Without its small model file (a
/// broken install) the rules alone run, and they ask rather than guess.
class PulseVoiceUnderstanding implements VoiceUnderstanding {
  PulseVoiceUnderstanding({AssetBundle? bundle})
    : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;
  VoiceIntentModel? _model;
  Future<void>? _loading;

  @override
  Future<void> ready() => _loading ??= () async {
    try {
      final d = await _bundle.load(VoiceIntentModel.asset);
      _model = VoiceIntentModel.fromBytes(
        d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes),
      );
    } on Object catch (e) {
      debugPrint('Voice intent model not available: $e');
      _loading = null;
    }
  }();

  @override
  VoiceCommand understandVoice(String text, VoiceContext ctx) =>
      engine.understandVoice(text, ctx, model: _model);

  @override
  VoiceCommand answerVoiceAsk(
    VoiceCommand pending,
    String answer,
    VoiceContext ctx,
  ) => engine.answerVoiceAsk(pending, answer, ctx, model: _model);

  @override
  VoiceCommand bestVoiceReading(List<String> readings, VoiceContext ctx) =>
      engine.bestVoiceReading(readings, ctx, model: _model);
}

final voiceUnderstandingProvider = Provider<VoiceUnderstanding>(
  (ref) => PulseVoiceUnderstanding(),
);
