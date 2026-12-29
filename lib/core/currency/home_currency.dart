/// The person's home currency. This build works in dirhams only; the choice
/// of rupees arrives with the home currency work, which replaces this file.
library;

import '../utils/money.dart';

enum HomeCurrency {
  aed('AED');

  const HomeCurrency(this.code);

  /// ISO code, as stored on payments and holdings.
  final String code;
}

/// Formats money in the home currency.
class HomeMoney {
  const HomeMoney(this.currency);

  final HomeCurrency currency;

  String get code => currency.code;

  String fmt(num value, {bool decimals = true}) =>
      Money.fmt(value, code, decimals: decimals);
}
