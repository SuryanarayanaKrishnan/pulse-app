/// What a spoken sentence asks Pulse to do. Speech becomes words in
/// `features/voice`; the words become one of these; the voice sheet carries it
/// out. Nothing here touches the ledger.
library;

import 'voice_entry.dart';

enum VoiceIntent {
  /// Record payments or money in. [VoiceCommand.drafts] holds them.
  log,

  /// A person paid me back, or I paid a person back.
  settle,

  /// Between the person's own accounts.
  transfer,
  payCardBill,

  /// About the payment recorded last.
  splitLast,
  correctLast,
  deleteLast,

  /// A question for Ask Pulse; [VoiceCommand.transcript] is the question.
  ask,
  open,

  /// Set a budget, add a goal, make a category: goes through a confirmation.
  appChange,
  cancel,

  /// Chatter, noise, or words that are not for Pulse.
  none,
}

/// The one thing to ask before doing anything.
enum VoiceAsk { intent, amount, person, account, card, target, merchant }

class VoiceAccountOption {
  const VoiceAccountOption({
    required this.id,
    required this.name,
    required this.currency,
  });
  final String id, name, currency;
}

/// What the words may refer to.
class VoiceContext {
  const VoiceContext({
    this.people = const [],
    this.merchants = const [],
    this.cards = const [],
    this.accounts = const [],
    this.goals = const [],
    this.categories = const {},
    this.hasLast = false,
    this.homeCurrency = 'AED',
    this.rememberedCategory,
  });
  final List<String> people, merchants, goals;
  final List<VoiceCardOption> cards;
  final List<VoiceAccountOption> accounts;

  /// The person's own categories, id to label.
  final Map<String, String> categories;

  /// Whether there is a recorded payment "undo that" can mean.
  final bool hasLast;
  final String homeCurrency;
  final String? Function(String merchant)? rememberedCategory;
}

/// A new value for part of the last payment; null leaves it as it is.
class VoiceCorrection {
  const VoiceCorrection({
    this.amount,
    this.currency,
    this.merchant,
    this.categoryId,
    this.daysAgo,
    this.cardId,
  });
  final double? amount;
  final String? currency, merchant, categoryId, cardId;
  final int? daysAgo;

  bool get isEmpty =>
      amount == null &&
      currency == null &&
      merchant == null &&
      categoryId == null &&
      daysAgo == null &&
      cardId == null;
}

class VoiceCommand {
  const VoiceCommand({
    required this.intent,
    required this.transcript,
    this.confidence = 1,
    this.ask,
    this.maybe = const [],
    this.options = const [],
    this.drafts = const [],
    this.amount,
    this.currency,
    this.person,
    this.incoming = true,
    this.fromAccountId,
    this.toAccountId,
    this.cardId,
    this.fullBill = false,
    this.people = const [],
    this.shares = const {},
    this.correction = const VoiceCorrection(),
    this.screen,
    this.topic,
    this.changeWhat,
    this.changeName,
    this.merchant,
    this.categoryId,
    this.period,
  });

  final VoiceIntent intent;
  final String transcript;

  /// 0..1.
  final double confidence;

  /// Set when acting now could be wrong: ask this first, then act.
  final VoiceAsk? ask;

  /// With [ask] == [VoiceAsk.intent]: the likeliest meanings, best first.
  final List<VoiceIntent> maybe;

  /// With any other [ask]: the ids or names it could be.
  final List<String> options;

  final List<VoiceDraft> drafts;
  final double? amount;
  final String? currency;
  final String? person;

  /// Settle: true when they paid me.
  final bool incoming;
  final String? fromAccountId, toAccountId, cardId;
  final bool fullBill;
  final List<String> people;
  final Map<String, double> shares;
  final VoiceCorrection correction;

  /// A name in `assistantScreens`.
  final String? screen;

  /// Ask: spend, budget, bill_due, best_card, ... (docs/VOICE_INTENT.md).
  final String? topic;

  /// App change: budget, goal, category, rule, subscription, other.
  final String? changeWhat;
  final String? changeName;

  /// What a question is about, when it says so: a shop, a category id, and
  /// this_month, last_week, today, ... or a month name in lower case. Also
  /// the category of a "always put Kibsons in groceries" rule.
  final String? merchant, categoryId, period;
}
