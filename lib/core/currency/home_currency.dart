/// The person's home currency: the one every total, net worth and summary is
/// shown in. Picked at setup (AED or INR); everyone defaults to AED, so people
/// who set the app up before this existed see no change.
///
/// Payments and holdings keep their own currency; totals are converted to the
/// home currency with [PriceBook] cross rates. Card engines (caps, fee
/// waivers, cycles) stay in the card's own billing currency.
library;

import '../engine/prices.dart';
import '../utils/money.dart';

enum HomeCurrency {
  aed('AED'),
  inr('INR');

  const HomeCurrency(this.code);

  /// ISO code, as stored on payments and holdings.
  final String code;

  /// What the app shows before an amount: "AED" or "₹".
  String get symbol => Money.symbolFor(code);

  /// The stored value (its [code]) back as a currency; AED for anything
  /// missing or unknown.
  static HomeCurrency fromCode(String? code) {
    final c = code?.trim().toUpperCase();
    for (final h in values) {
      if (h.code == c) return h;
    }
    return HomeCurrency.aed;
  }
}

/// Formats and converts money for the home currency, so screens need not know
/// which one the person picked. Later steps (#578 to #584) move screens over
/// to this from `Money.aed`.
class HomeMoney {
  const HomeMoney(this.currency, this.book);

  final HomeCurrency currency;
  final PriceBook book;

  String get code => currency.code;
  bool get isAed => currency == HomeCurrency.aed;

  /// [value], already in the home currency (major units), formatted.
  String fmt(
    num value, {
    bool compact = false,
    bool decimals = true,
    bool sign = false,
  }) =>
      Money.fmt(value, code, compact: compact, decimals: decimals, sign: sign);

  /// [minor] (fils or paise), already in the home currency, formatted.
  String fmtMinor(
    int minor, {
    bool compact = false,
    bool decimals = true,
    bool sign = false,
  }) => fmt(minor / 100, compact: compact, decimals: decimals, sign: sign);

  /// [aed] (major units, an AED figure such as a split balance or a bank
  /// balance) converted and formatted in the home currency. Exactly
  /// [Money.fmt] in AED for AED, and for any home currency with no AED rate
  /// (the figure is then shown as it is, in AED, never mislabelled).
  String fmtAed(
    num aed, {
    bool compact = false,
    bool decimals = true,
    bool sign = false,
  }) {
    final rate = isAed ? 1.0 : book.fxTo('AED', code);
    if (rate == null) {
      return Money.fmt(
        aed,
        'AED',
        compact: compact,
        decimals: decimals,
        sign: sign,
      );
    }
    return fmt(
      isAed ? aed : aed * rate,
      compact: compact,
      decimals: decimals,
      sign: sign,
    );
  }

  /// [minor] in [from] as home-currency minor units, or null when there is no
  /// rate for [from]. Exact (unchanged) when [from] is the home currency.
  int? minorFrom(int minor, String from) {
    if (from.toUpperCase() == code) return minor;
    final rate = book.fxTo(from, code);
    return rate == null ? null : (minor * rate).round();
  }

  /// [minor] in [from], converted and formatted in the home currency; null
  /// when there is no rate for [from].
  String? fmtFrom(
    int minor,
    String from, {
    bool compact = false,
    bool decimals = true,
    bool sign = false,
  }) {
    final m = minorFrom(minor, from);
    return m == null
        ? null
        : fmtMinor(m, compact: compact, decimals: decimals, sign: sign);
  }
}
