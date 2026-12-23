/// Store product ids for Plus (#649).
///
/// These are placeholders until the owner creates the products in App Store
/// Connect and Play Console. A store id can never be reused once made, so
/// check the names before creating them (`docs/BILLING.md`). Changing them is
/// a change to this file only.
///
/// Both stores carry two auto-renewing subscriptions in one group (iOS
/// subscription group; on Google Play two subscriptions, each with one base
/// plan). The introductory offer (a free trial) is set up in each store on
/// the yearly product; the app shows it only when the store says the person
/// is eligible.
abstract final class PlusProducts {
  static const yearly = 'pulse_plus_yearly';
  static const monthly = 'pulse_plus_monthly';

  /// Display order on the paywall: yearly first.
  static const ordered = [yearly, monthly];
  static const all = {yearly, monthly};

  /// iOS subscription group reference name (not shown to people).
  static const appleGroup = 'Pulse Plus';

  static String period(String productId) =>
      productId == monthly ? 'month' : 'year';

  static String title(String productId) =>
      productId == monthly ? 'Monthly' : 'Yearly';
}
