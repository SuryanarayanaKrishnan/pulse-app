/// What came of a spoken command, for the voice sheet to show.
library;

import '../../core/ai/answer_card.dart';
import '../../core/ai/assistant_tools.dart' show ProposedChange;
import '../../core/engine/voice_command.dart';
import '../../data/models.dart';

typedef VoiceStep = Future<void> Function();

/// What came of a command.
sealed class VoiceOutcome {
  const VoiceOutcome();
}

/// One thing that is different now: "Amount", "AED 50.00", "AED 60.00".
class VoiceChangeRow {
  const VoiceChangeRow(this.label, this.before, this.after);
  final String label, before, after;
}

/// It happened. [undo] takes it all back; null when nothing was changed.
class VoiceDone extends VoiceOutcome {
  const VoiceDone({
    required this.title,
    required this.headline,
    this.lines = const [],
    this.changes = const [],
    this.undo,
    this.redo,
  });

  /// "Moved", "Changed".
  final String title;

  /// "AED 2,000.00 · Mashreq Current to Wio Savings".
  final String headline;
  final List<String> lines;
  final List<VoiceChangeRow> changes;
  final VoiceStep? undo, redo;
}

/// One thing is missing. [command] is the same command with
/// [VoiceCommand.ask] set. For [VoiceAsk.target], [payments] are the choices.
class VoiceNeeds extends VoiceOutcome {
  const VoiceNeeds(this.command, {this.payments = const []});
  final VoiceCommand command;
  final List<Transaction> payments;
}

/// Nothing was changed, and why, in one plain sentence.
class VoiceNotDone extends VoiceOutcome {
  const VoiceNotDone(this.why);
  final String why;
}

/// An answer from the person's records, for the Ask Pulse answer card.
class VoiceAnswer extends VoiceOutcome {
  const VoiceAnswer(
    this.question,
    this.say, {
    this.card,
    this.checks = const [],
    this.connectMail = false,
  });
  final String question, say;
  final AnswerCard? card;
  final List<String> checks;

  /// It needs mail and none is connected: offer to add it (#502).
  final bool connectMail;
}

/// The rules cannot do it: Ask Pulse opens with the words in its box.
class VoiceHandOver extends VoiceOutcome {
  const VoiceHandOver(this.question);
  final String question;
}

/// Goes to a screen, by its name in `assistantScreens`.
class VoiceOpens extends VoiceOutcome {
  const VoiceOpens(this.screen);
  final String screen;
}

/// Changes written from the real records, waiting for a yes.
class VoiceConfirm extends VoiceOutcome {
  const VoiceConfirm(this.changes, {this.undo});
  final List<ProposedChange> changes;

  /// Takes the changes back once made; null when they cannot be.
  final VoiceStep? undo;
}
