/// What this person's words may refer to: their people, shops, cards,
/// accounts and goals, read once when the sheet starts to listen.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/engine/voice_command.dart';
import '../../core/engine/voice_entry.dart';
import '../../core/learning/learning_controller.dart';
import '../../data/home_currency_providers.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart' show cashAccountKey;
import '../../data/splits_util.dart';
import 'voice_actions.dart';
import 'voice_logger.dart' show BookRate;

/// [VoiceContext] with the records behind it.
class VoiceWorld {
  const VoiceWorld({
    this.context = const VoiceContext(),
    this.cards = const [],
    this.accounts = const [],
    this.bookRate,
  });

  /// Today's cached rate between two currencies; the bundled rates when null.
  final BookRate? bookRate;
  final VoiceContext context;
  final List<CreditCard> cards;
  final List<BankAccount> accounts;

  /// What to tell the recogniser to expect.
  List<String> get hints => voiceHints(
    people: context.people,
    merchants: context.merchants,
    cards: [
      for (final c in cards) '${c.issuer} ${c.name}',
      for (final a in accounts) a.label,
    ],
  );
}

/// Each part loads on its own: a failure leaves that part empty and voice
/// still saves payments, as cash and with names as heard.
Future<VoiceWorld> loadVoiceWorld(ProviderContainer container) async {
  Future<T> or<T>(Future<T> Function() f, T fallback) async {
    try {
      return await f();
    } on Object {
      return fallback;
    }
  }

  final repo = container.read(repositoryProvider);
  final groups = await or(repo.splitGroups, const <SplitGroup>[]);
  final cards = await or(repo.myCards, const <CreditCard>[]);
  final accounts = await or(repo.bankAccounts, const <BankAccount>[]);
  final txs = await or(repo.transactions, const <Transaction>[]);
  final categories = await or(repo.categories, const <SpendCategory>[]);
  final goals = await or(
    () async => [
      for (final g in await container.read(goalServiceProvider).store.goals())
        g.name,
    ],
    const <String>[],
  );
  final past = voicePastCategories([
    for (final t in txs) (t.merchant, t.category.id, t.date),
  ]);
  final memory = container.read(merchantMemoryProvider);
  final money = container.read(homeMoneyProvider);
  final home = money.currency.code;
  return VoiceWorld(
    cards: cards,
    accounts: accounts,
    bookRate: money.book.fxTo,
    context: VoiceContext(
      people: [for (final p in splitPeople(groups)) p.name],
      merchants: frequentMerchants([for (final t in txs) t.merchant]),
      cards: [
        for (final c in cards)
          VoiceCardOption(
            id: c.id,
            issuer: c.issuer,
            name: c.name,
            last4: c.last4,
          ),
      ],
      accounts: [
        for (final a in accounts)
          VoiceAccountOption(id: a.id, name: a.label, currency: 'AED'),
        // Cash can be moved to and from before a cash pot exists.
        if (!accounts.any((a) => a.kind == BankAccountKind.cash))
          const VoiceAccountOption(
            id: cashAccountKey,
            name: 'Cash',
            currency: 'AED',
          ),
      ],
      goals: goals,
      categories: {for (final c in categories) c.id: c.label},
      hasLast: container.read(voiceSessionProvider).hasLast(txs),
      // An amount said with no currency is in the home currency (#580).
      homeCurrency: home,
      // What they chose for this place, else what it was filed under last.
      rememberedCategory: (m) =>
          memory.lookup(m)?.category ?? past[voiceMerchantKey(m)],
    ),
  );
}

/// Letters and digits of a merchant name, lower case: "Set Al Sham" and
/// "SET AL-SHAM" share one key.
String voiceMerchantKey(String m) =>
    m.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

/// The category each merchant was last filed under in [history]
/// (merchant, category id, date), leaving out "other" and income.
Map<String, String> voicePastCategories(
  Iterable<(String, String, DateTime)> history,
) {
  final latest = <String, (String, DateTime)>{};
  for (final (merchant, category, date) in history) {
    if (category == 'other' || category == 'salary') continue;
    final k = voiceMerchantKey(merchant);
    if (k.isEmpty) continue;
    final seen = latest[k];
    if (seen == null || date.isAfter(seen.$2)) latest[k] = (category, date);
  }
  return {for (final e in latest.entries) e.key: e.value.$1};
}
