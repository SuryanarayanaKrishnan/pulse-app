import '../../core/engine/recurring.dart';

/// What a subscription costs over a year, at its cadence. Yearly plans are
/// their own amount, so callers usually skip the line for them.
int yearlyCostMinor(Series s) => switch (s.cadence) {
  'yearly' => s.typicalAmountMinor,
  'half_yearly' => s.typicalAmountMinor * 2,
  _ => monthlyCostMinor(s) * 12,
};

/// One plain sentence on where a subscription is stopped. Apple and Google
/// bill many apps on their behalf, and those are only stopped in the phone's
/// own settings, which people often miss; everything else is stopped with
/// the company itself.
String stopHint(String merchant) {
  final m = merchant.toLowerCase();
  if (m.contains('apple') || m.contains('icloud') || m.contains('itunes')) {
    return 'Apple bills this. To stop it on your iPhone, open Settings, '
        'tap your name, then Subscriptions.';
  }
  if (m.contains('google') || m.contains('youtube')) {
    return 'Google bills this. To stop it, open the Play Store, tap your '
        'profile, then Payments and subscriptions.';
  }
  return 'To stop it, cancel with $merchant in its app or website. '
      'Pulse marks it stopped once the charges end.';
}
