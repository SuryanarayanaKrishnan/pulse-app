/// Reminders worded again after a home currency switch (#639).
///
/// A subscription renewal reminder says the price in the home currency
/// ("Netflix renews in 3 days, ₹649"), so one scheduled before a switch
/// would keep the old currency until the next app open. Switching
/// schedules them again at once, with deposit, bond, policy and jewellery
/// and document reminders, so every reminder already set reads in the new
/// currency. Each kind is best effort: one failing never stops the others.
library;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../data/providers.dart' show wealthServiceProvider;
import '../../data/recurring_providers.dart'
    show rescheduleSubscriptionRemindersProvider;
import '../insurance/insurance_providers.dart' show insuranceServiceProvider;
import '../wealth/bond_providers.dart' show bondServiceProvider;
import '../wealth/deposit_providers.dart' show depositServiceProvider;

/// Schedules every currency-worded reminder again, reading providers with
/// [read] (a [WidgetRef]'s or a [ProviderContainer]'s `read`). The services
/// are read before the first await, so a screen that closes meanwhile does
/// not stop the rest.
Future<void> rescheduleRemindersForHomeCurrency(
  T Function<T>(ProviderListenable<T> provider) read,
) async {
  final steps = <String, Future<void> Function()>{};
  void add(String name, Future<void> Function() Function() make) {
    try {
      steps[name] = make();
    } on Object catch (e) {
      debugPrint('$name reminders skipped: $e');
    }
  }

  add('Subscription', () => read(rescheduleSubscriptionRemindersProvider));
  add('Deposit', () => read(depositServiceProvider).rescheduleAll);
  add('Bond', () => read(bondServiceProvider).rescheduleReminders);
  add('Policy', () => read(insuranceServiceProvider).rescheduleAll);
  add('Jewellery and document', () {
    final svc = read(wealthServiceProvider);
    return svc.rescheduleReminders;
  });
  for (final MapEntry(key: name, value: run) in steps.entries) {
    try {
      await run();
    } on Object catch (e) {
      debugPrint('$name reminders skipped: $e');
    }
  }
}
