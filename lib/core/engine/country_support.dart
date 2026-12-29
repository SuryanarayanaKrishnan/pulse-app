/// What Pulse can read for one country today, worked out from its own lists:
/// the banks it knows (their text senders, emails and statements) and the
/// cards in its catalog. Setup says this in plain words (#725), so the words
/// change by themselves when a bank or a card is added.
///
/// Pure Dart, no Flutter imports.
library;

import 'institutions.dart';

/// The two countries setup asks about, by ISO code.
const uaeCode = 'AE';
const indiaCode = 'IN';

class CountrySupport {
  const CountrySupport({required this.textBanks, required this.cards});

  /// Names of the banks whose texts are read, in the list's own order.
  final List<String> textBanks;

  /// Cards from that country in the catalog; null while it is not loaded.
  final int? cards;

  bool get readsTexts => textBanks.isNotEmpty;
  bool get knowsCards => (cards ?? 0) > 0;
}

/// [cardCurrencies] is the billing currency of every card in the catalog
/// (null while it is not loaded). A card counts for the country that bills in
/// its currency.
CountrySupport countrySupport(
  String country, {
  InstitutionRegistry? registry,
  Iterable<String>? cardCurrencies,
}) {
  final banks = (registry ?? institutions).all.where(
    (i) => i.country == country && i.smsSenders.isNotEmpty,
  );
  final currency = country == indiaCode ? 'INR' : 'AED';
  return CountrySupport(
    textBanks: [for (final b in banks) b.name],
    cards: cardCurrencies?.where((c) => c.toUpperCase() == currency).length,
  );
}
