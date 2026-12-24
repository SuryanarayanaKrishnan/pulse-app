/// The seam between the words and what they ask for. The voice sheet only
/// knows this interface; tests hand it a fake.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/engine/voice_command.dart';
import '../../core/engine/voice_entry.dart';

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

/// TODO(#717): PLACEHOLDER, for the lead to replace with an implementation
/// over `core/engine/voice_understand.dart` (understandVoice, answerVoiceAsk,
/// bestVoiceReading and the intent model). Until then every sentence is a
/// payment, read exactly as before this seam existed.
class PaymentsOnlyVoiceUnderstanding implements VoiceUnderstanding {
  const PaymentsOnlyVoiceUnderstanding();

  @override
  Future<void> ready() async {}

  @override
  VoiceCommand understandVoice(String text, VoiceContext ctx) => VoiceCommand(
    intent: VoiceIntent.log,
    transcript: text,
    drafts: parseVoiceEntries(
      text,
      knownPeople: ctx.people,
      knownMerchants: ctx.merchants,
      knownCards: ctx.cards,
      spoken: true,
      homeCurrency: ctx.homeCurrency,
      rememberedCategory: ctx.rememberedCategory,
    ),
  );

  /// It never asks, so there is nothing to fill in: the form opens.
  @override
  VoiceCommand answerVoiceAsk(
    VoiceCommand pending,
    String answer,
    VoiceContext ctx,
  ) => pending;

  /// The recogniser may read the sentence more than one way; keeps the
  /// reading that makes the most whole payment (an amount, then what it was
  /// for, then where). Ties keep the first.
  @override
  VoiceCommand bestVoiceReading(List<String> readings, VoiceContext ctx) {
    int score(String t) => voiceDraftScoreFor(
      parseVoiceEntry(
        t,
        knownPeople: ctx.people,
        knownMerchants: ctx.merchants,
        knownCards: ctx.cards,
        spoken: true,
        homeCurrency: ctx.homeCurrency,
        rememberedCategory: ctx.rememberedCategory,
      ),
      ctx.people,
    );
    var best = readings.first;
    var top = score(best);
    for (final r in readings.skip(1)) {
      final s = score(r);
      if (s > top) (best, top) = (r, s);
    }
    return understandVoice(best, ctx);
  }
}

final voiceUnderstandingProvider = Provider<VoiceUnderstanding>(
  // TODO(#717): swap for the real one.
  (ref) => const PaymentsOnlyVoiceUnderstanding(),
);
