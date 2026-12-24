// Voice as it was before it understood anything but payments, for tests that
// hand the sheet its commands.
import 'package:pulse/core/engine/voice_command.dart';
import 'package:pulse/core/engine/voice_entry.dart';
import 'package:pulse/features/voice/voice_understanding.dart';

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
